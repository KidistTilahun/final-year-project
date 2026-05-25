import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'payment_screen.dart';
import '../service/debt_service.dart';
import 'notifications_screen.dart';
import '../services/student_statement_service.dart';
import '../services/offline_cache_service.dart';
import '../services/notification_service.dart';
import '../utils/cost_statement_pdf.dart';
import '../utils/clearance_certificate_pdf.dart';
import 'account_screen.dart';
import 'more_screen.dart';
import 'profile_screen.dart';
import '../widgets/offline_status_widget.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? _debtData;
  Map<String, dynamic>? _costBreakdown;
  List<dynamic> _paymentHistory = [];

  bool _isLoadingDebt = true;
  bool _isLoadingStatement = true;
  bool _isOffline = false;

  String? _debtError;
  String? _statementError;
  String? _withdrawalStatus;

  int _selectedIndex = 0;
  int _unreadNotifications = 0;
  Timer? _pollTimer;
  final GlobalKey<NotificationsScreenState> _notificationsKey =
      GlobalKey<NotificationsScreenState>();

  @override
  void initState() {
    super.initState();
    _checkConnectivity();
    _loadAllStudentData();
    // Poll every 20s — catches new payment status, notifications, withdrawal updates
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) {
        _loadDebtBalance(silent: true);
        _refreshNotificationCount();
      }
    });
  }

  Future<void> _refreshNotificationCount() async {
    try {
      final count = await NotificationService.getUnreadCount();
      if (mounted) setState(() => _unreadNotifications = count);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkConnectivity() async {
    final isConnected = await OfflineCacheService.isConnected();
    setState(() => _isOffline = !isConnected);
    
    // If offline, load cached data
    if (_isOffline) {
      await _loadCachedData();
    }
  }

  Future<void> _loadCachedData() async {
    try {
      final cachedDebtData = await OfflineCacheService.getCachedDebtData();
      final cachedCostBreakdown = await OfflineCacheService.getCachedCostBreakdown();
      final cachedPaymentHistory = await OfflineCacheService.getCachedPaymentHistory();
      
      if (mounted) {
        setState(() {
          if (cachedDebtData != null) {
            _debtData = cachedDebtData;
            _withdrawalStatus = cachedDebtData['withdrawalStatus'];
            _debtError = null;
            _isLoadingDebt = false;
          }
          if (cachedCostBreakdown != null) {
            _costBreakdown = cachedCostBreakdown;
            _statementError = null;
            _isLoadingStatement = false;
          }
          if (cachedPaymentHistory != null) {
            _paymentHistory = cachedPaymentHistory;
          }
        });
      }
    } catch (e) {
      debugPrint('Error loading cached data: $e');
    }
  }

  Future<void> _openPaymentScreen() async {
    final balance = (_debtData?['currentBalance'] as num?)?.toDouble();
    final paid = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentScreen(
          outstandingBalance: balance,
          costBreakdown: _costBreakdown,
        ),
      ),
    );
    if (paid == true && mounted) {
      await Future.wait([_loadDebtBalance(), _loadStudentStatement()]);
    }
  }

  Future<void> _loadAllStudentData() async {
    // Check connectivity first
    await _checkConnectivity();
    
    // If online, load from API
    if (!_isOffline) {
      await Future.wait([_loadDebtBalance(), _loadStudentStatement(), _refreshNotificationCount()]);
    }
  }

  Future<void> _loadDebtBalance({bool silent = false}) async {
    if (!silent) setState(() => _isLoadingDebt = true);
    try {
      final data = await DebtService().getDebtBalance();
      if (mounted) {
        setState(() {
          _debtData = data['data'];
          _withdrawalStatus = (_debtData?['withdrawalStatus'] as String?);
          _debtError = null;
        });
        
        // Cache the debt data for offline use
        if (_debtData != null) {
          await OfflineCacheService.cacheDebtData(_debtData!);
        }
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          _debtError = 'Network error: $e';
        });
      }
      debugPrint('Debt load error: $e');
    } finally {
      if (mounted && !silent) {
        setState(() => _isLoadingDebt = false);
      }
    }
  }

  Future<void> _loadStudentStatement() async {
    setState(() => _isLoadingStatement = true);
    try {
      final service = StudentStatementService();
      final costResponse = await service.getCostBreakdown();
      final payments = await service.getPayments();

      setState(() {
        _costBreakdown = costResponse['costBreakdown'] as Map<String, dynamic>?;
        _paymentHistory = payments;
        _statementError = null;
      });
      
      // Cache the statement data for offline use
      if (_costBreakdown != null) {
        await OfflineCacheService.cacheCostBreakdown(_costBreakdown!);
      }
      if (_paymentHistory.isNotEmpty) {
        await OfflineCacheService.cachePaymentHistory(_paymentHistory);
      }
    } catch (e) {
      setState(() {
        _statementError = 'Failed to load statement: $e';
      });
      debugPrint('Statement load error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingStatement = false);
      }
    }
  }

  bool get _isWithdrawalCompleted {
    final withdrawalStatus = (_withdrawalStatus ?? '').toLowerCase();
    final enrollmentStatus = ((_debtData?['enrollmentStatus'] as String?) ?? '')
        .toUpperCase();
    final isCleared = _debtData?['isCleared'] == true;

    return withdrawalStatus == 'completed' ||
        (enrollmentStatus == 'WITHDRAWN' && isCleared);
  }

  Widget _buildWithdrawalCompletedDashboard(NumberFormat formatter) {
    return RefreshIndicator(
      onRefresh: _loadDebtBalance,
      child: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Card(
            color: Colors.red[50],
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.red.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: Colors.red[700],
                    size: 30,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dashboard Locked',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.red[800],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Your withdrawal is completed. The dashboard is disabled because your enrollment has ended.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.red[700],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.blueGrey.shade100),
            ),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reapply guidance',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'If you want to reapply, please contact the Registrar and the Admin office. They will guide you through the next steps.',
                    style: TextStyle(fontSize: 13, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: Colors.green[50],
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.green.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.green[700]),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Final balance: ${formatter.format((_debtData?['currentBalance'] as num?)?.toDouble() ?? 0)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.green[900],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // ── Download Documents Section ──
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.download, color: Colors.indigo[700]),
                      const SizedBox(width: 10),
                      const Text(
                        'Download Documents',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Download all your clearance and financial documents. No need to visit the office.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 14),
                  // Cost-Sharing Statement Download
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _downloadCostStatement(formatter),
                      icon: const Icon(Icons.picture_as_pdf),
                      label: const Text('Cost-Sharing Statement'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Clearance Certificate Download
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _downloadClearanceCertificate(formatter),
                      icon: const Icon(Icons.verified_user),
                      label: const Text('Clearance Certificate'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green[700],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => setState(() => _selectedIndex = 4),
            icon: const Icon(Icons.more_horiz),
            label: const Text('Open More'),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(BuildContext context, NumberFormat formatter) {
    if (_isLoadingDebt) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_debtError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 60, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                'Error: $_debtError',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadDebtBalance,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_debtData == null) {
      return const Center(child: Text('No debt data available'));
    }

    if (_isWithdrawalCompleted) {
      return _buildWithdrawalCompletedDashboard(formatter);
    }

    final isStatementAccepted =
        _debtData!['costSharingStatementAccepted'] == true;

    if (!isStatementAccepted) {
      return _buildStatementAcceptanceLock(formatter);
    }

    final dashboardHistory =
        (_debtData!['paymentHistory'] as List<dynamic>? ?? []);
    final currentBalance = ((_debtData!['currentBalance'] as num?) ?? 0)
        .toDouble();
    final totalPaid = ((_debtData!['totalPaid'] as num?) ?? 0).toDouble();
    final totalPortfolio = currentBalance + totalPaid;
    final paidRatio = totalPortfolio <= 0
        ? 0.0
        : (totalPaid / totalPortfolio).clamp(0.0, 1.0);
    final hasPending = dashboardHistory.any(
      (item) =>
          ((item as Map<String, dynamic>)['status'] ?? '')
              .toString()
              .toUpperCase() ==
          'PENDING',
    );
    final enrollmentStatus = ((_debtData!['enrollmentStatus'] as String?) ?? '')
        .toUpperCase();
    final isWithdrawn = enrollmentStatus == 'WITHDRAWN';
    final isCleared = _debtData!['isCleared'] == true;

    return RefreshIndicator(
      onRefresh: _loadDebtBalance,
      child: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // ── Withdrawn status banner ──────────────────────────────
          if (isWithdrawn)
            Card(
              color: isCleared ? Colors.green[50] : Colors.red[50],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isCleared
                      ? Colors.green.shade300
                      : Colors.red.shade300,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      isCleared ? Icons.check_circle : Icons.exit_to_app,
                      color: isCleared ? Colors.green[700] : Colors.red[700],
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isCleared ? 'Withdrawn & Cleared' : 'Withdrawn',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isCleared
                                  ? Colors.green[800]
                                  : Colors.red[800],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isCleared
                                ? 'Your withdrawal has been fully processed and clearance has been granted.'
                                : currentBalance > 0
                                ? 'Your enrollment has been withdrawn. Please settle your remaining balance of ${formatter.format(currentBalance)} to complete the process.'
                                : 'Your enrollment has been withdrawn. Awaiting final clearance from the registrar.',
                            style: TextStyle(
                              fontSize: 12,
                              color: isCleared
                                  ? Colors.green[700]
                                  : Colors.red[700],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (isWithdrawn) const SizedBox(height: 12),
          Card(
            elevation: 4,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.indigo[700]!,
                    Colors.blue[900]!,
                    Colors.teal[700]!,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  children: [
                    Text(
                      'CURRENT BALANCE',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatter.format(_debtData!['currentBalance']),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.attach_money, color: Colors.green[300]),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Total Paid: ${formatter.format(_debtData!['totalPaid'])}',
                            style: TextStyle(
                              color: Colors.green[100],
                              fontSize: 16,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: paidRatio,
                        minHeight: 9,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.lightGreenAccent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Repayment progress ${(paidRatio * 100).toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Card(
                  elevation: 0,
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: Colors.blueGrey.shade50),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.insights_outlined, color: Colors.indigo),
                        SizedBox(height: 6),
                        Text(
                          'Health',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Debt portfolio tracked live',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Card(
                  elevation: 0,
                  color: hasPending ? Colors.amber[50] : Colors.green[50],
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: hasPending
                          ? Colors.amber.shade200
                          : Colors.green.shade200,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          hasPending ? Icons.hourglass_bottom : Icons.verified,
                          color: hasPending
                              ? Colors.amber[900]
                              : Colors.green[800],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          hasPending ? 'Pending Review' : 'Up-to-date',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          hasPending
                              ? 'A payment is waiting for finance confirmation'
                              : 'No payments waiting for review',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              leading: const Icon(Icons.request_quote, color: Colors.indigo),
              title: const Text('Cost-Sharing Statement'),
              subtitle: const Text(
                'See full tuition, boarding, food, and payment breakdown',
              ),
              trailing: FilledButton(
                onPressed: () => setState(() => _selectedIndex = 1),
                child: const Text('Open'),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: Icon(Icons.lock_reset, color: Colors.blue[800]),
              title: const Text('Change Password'),
              subtitle: const Text('Update your account password securely'),
              trailing: FilledButton(
                onPressed: () => setState(() => _selectedIndex = 3),
                child: const Text('Open'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (hasPending)
            Card(
              color: Colors.amber[50],
              child: const Padding(
                padding: EdgeInsets.all(12.0),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.amber),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Your payment is pending finance review. Please wait before submitting another payment.',
                        style: TextStyle(color: Colors.brown),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hasPending) const SizedBox(height: 8),
          // Withdrawal payment reminder banner
          if (_withdrawalStatus == 'academic_approved' && currentBalance > 0)
            Card(
              color: Colors.orange[50],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Colors.orange.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.payment, color: Colors.orange[800]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Payment Required for Withdrawal',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.orange[900],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Your withdrawal has been approved by your department. '
                            'Please pay your outstanding balance of '
                            '${formatter.format(currentBalance)} to proceed.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.orange[900],
                            ),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _openPaymentScreen,
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Make Payment'),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.orange[700],
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_withdrawalStatus == 'academic_approved' && currentBalance > 0)
            const SizedBox(height: 8),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Recent Activity',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          const SizedBox(height: 8),
          if (dashboardHistory.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No recent payment activity yet.'),
              ),
            )
          else
            ...dashboardHistory.take(3).map((item) {
              final payment = item as Map<String, dynamic>;
              final status = (payment['status'] ?? 'UNKNOWN')
                  .toString()
                  .toUpperCase();
              final amount = ((payment['amount'] as num?) ?? 0).toDouble();
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: status == 'PENDING'
                        ? Colors.amber[100]
                        : Colors.blue[100],
                    child: Icon(
                      status == 'PENDING'
                          ? Icons.pending_actions
                          : Icons.check_circle_outline,
                      color: status == 'PENDING'
                          ? Colors.amber[800]
                          : Colors.blue[800],
                    ),
                  ),
                  title: Text(
                    formatter.format(amount),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('Status: $status'),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildCostRow(
    String label,
    String value, {
    bool isHighlighted = false,
    bool isTotal = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
              fontSize: isTotal ? 16 : 14,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: isHighlighted || isTotal
                  ? FontWeight.bold
                  : FontWeight.normal,
              color: isTotal ? Colors.blue[800] : null,
              fontSize: isTotal ? 16 : 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownBar(
    String label,
    double amount,
    double total,
    Color color,
    NumberFormat formatter,
  ) {
    final ratio = total <= 0
        ? 0.0
        : (amount / total).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(formatter.format(amount)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 10,
              backgroundColor: color.withValues(alpha: 0.15),
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentItem(
    Map<String, dynamic> payment,
    NumberFormat formatter,
  ) {
    final method =
        payment['paymentMethod'] ?? payment['payment_method'] ?? 'UNKNOWN';
    final transactionRef =
        payment['transactionRef'] ?? payment['transaction_ref'] ?? 'N/A';
    final paymentDateValue = payment['paymentDate'] ?? payment['payment_date'];
    final paymentDate = paymentDateValue != null
        ? DateTime.tryParse(paymentDateValue.toString())
        : null;
    final amountValue = payment['amount'];
    final amount = amountValue is num
        ? amountValue
        : num.tryParse(amountValue?.toString() ?? '0') ?? 0;
    final status = (payment['status'] ?? 'UNKNOWN').toString().toUpperCase();
    final isPending = status == 'PENDING';
    final isApproved = status == 'SUCCESS' || status == 'APPROVED';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: method == 'CHAPA'
            ? Colors.blue[100]
            : Colors.orange[100],
        child: Icon(
          method == 'CHAPA' ? Icons.payments : Icons.receipt,
          color: method == 'CHAPA' ? Colors.blue[800] : Colors.orange[800],
        ),
      ),
      title: Text('${formatter.format(amount)} via $method'),
      subtitle: Text(
        'Ref: $transactionRef • ${paymentDate != null ? paymentDate.toString().split(' ')[0] : 'N/A'}',
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isPending
              ? Colors.amber[50]
              : isApproved
              ? Colors.green[50]
              : Colors.red[50],
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          status,
          style: TextStyle(
            color: isPending
                ? Colors.amber[900]
                : isApproved
                ? Colors.green[800]
                : Colors.red[800],
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildStatement(BuildContext context, NumberFormat formatter) {
    if (_isLoadingStatement) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_statementError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 56),
              const SizedBox(height: 12),
              Text(_statementError!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadStudentStatement,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_costBreakdown == null) {
      return const Center(child: Text('No cost statement available'));
    }

    final tuitionFull =
        (_costBreakdown!['tuitionFullCost'] as num?)?.toDouble() ?? 0;
    final tuitionShare =
        (_costBreakdown!['tuitionStudentShare'] as num?)?.toDouble() ?? 0;
    final boarding =
        (_costBreakdown!['boardingCost'] as num?)?.toDouble() ?? 0;
    final foodMonthly =
        (_costBreakdown!['foodCostMonthly'] as num?)?.toDouble() ?? 0;
    final foodAnnual =
        (_costBreakdown!['foodCostAnnual'] as num?)?.toDouble() ?? 0;
    final totalDebt = (_costBreakdown!['totalDebt'] as num?)?.toDouble() ?? 0;

    return RefreshIndicator(
      onRefresh: _loadStudentStatement,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Cost-Sharing Statement',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Academic Year: ${_costBreakdown!['academicYear'] ?? 'N/A'}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.indigo,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () async {
              final pdf = generateCostStatementPdf(
                fullName: '${_costBreakdown!['fullName'] ?? 'Student'}',
                program: '${_costBreakdown!['program'] ?? 'N/A'}',
                campus: '${_costBreakdown!['campus'] ?? 'Main Campus'}',
                academicYear: '${_costBreakdown!['academicYear'] ?? 'N/A'}',
                tuitionFullCost: tuitionFull,
                tuitionStudentShare: tuitionShare,
                boardingCost: boarding,
                foodCostMonthly: foodMonthly,
                foodCostAnnual: foodAnnual,
                totalDebt: totalDebt,
              );

              try {
                await Printing.sharePdf(
                  bytes: await pdf.save(),
                  filename:
                      'Hawassa_University_Cost_Statement_${DateTime.now().year}.pdf',
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Failed to generate PDF: $e')),
                );
              }
            },
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Download Statement'),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildCostRow(
                    'Program',
                    '${_costBreakdown!['program'] ?? 'N/A'}',
                  ),
                  _buildCostRow(
                    'Campus',
                    '${_costBreakdown!['campus'] ?? 'Main Campus'}',
                  ),
                  const Divider(),
                  _buildCostRow(
                    'Full Tuition Cost',
                    formatter.format(tuitionFull),
                  ),
                  _buildCostRow(
                    'Your tuition share (${_costBreakdown!['tuitionSharePercent'] ?? 15}%)',
                    formatter.format(tuitionShare),
                    isHighlighted: true,
                  ),
                  const Divider(),
                  _buildCostRow(
                    'Boarding (Full)',
                    formatter.format(boarding),
                    isHighlighted: true,
                  ),
                  _buildCostRow(
                    'Food (Monthly)',
                    formatter.format(foodMonthly),
                  ),
                  _buildCostRow(
                    'Food (Annual - 10 months)',
                    formatter.format(foodAnnual),
                    isHighlighted: true,
                  ),
                  const Divider(),
                  _buildCostRow(
                    'TOTAL DEBT',
                    formatter.format(totalDebt),
                    isTotal: true,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Visual Cost Breakdown',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  _buildBreakdownBar(
                    'Tuition Share',
                    tuitionShare,
                    totalDebt,
                    Colors.blue,
                    formatter,
                  ),
                  _buildBreakdownBar(
                    'Boarding',
                    boarding,
                    totalDebt,
                    Colors.deepOrange,
                    formatter,
                  ),
                  _buildBreakdownBar(
                    'Food (Annual)',
                    foodAnnual,
                    totalDebt,
                    Colors.green,
                    formatter,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Payment History',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (_paymentHistory.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No payment history yet'),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _paymentHistory.length,
              itemBuilder: (context, index) {
                final payment = _paymentHistory[index] as Map<String, dynamic>;
                return _buildPaymentItem(payment, formatter);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _downloadCostStatement(NumberFormat formatter) async {
    if (_costBreakdown == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Loading cost statement...')),
      );
      return;
    }

    try {
      final tuitionFull =
          (_costBreakdown!['tuitionFullCost'] as num?)?.toDouble() ?? 0;
      final tuitionShare =
          (_costBreakdown!['tuitionStudentShare'] as num?)?.toDouble() ?? 0;
      final boarding =
          (_costBreakdown!['boardingCost'] as num?)?.toDouble() ?? 0;
      final foodMonthly =
          (_costBreakdown!['foodCostMonthly'] as num?)?.toDouble() ?? 0;
      final foodAnnual =
          (_costBreakdown!['foodCostAnnual'] as num?)?.toDouble() ?? 0;
      final totalDebt = (_costBreakdown!['totalDebt'] as num?)?.toDouble() ?? 0;

      final pdf = generateCostStatementPdf(
        fullName: '${_costBreakdown!['fullName'] ?? 'Student'}',
        program: '${_costBreakdown!['program'] ?? 'N/A'}',
        campus: '${_costBreakdown!['campus'] ?? 'Main Campus'}',
        academicYear: '${_costBreakdown!['academicYear'] ?? 'N/A'}',
        tuitionFullCost: tuitionFull,
        tuitionStudentShare: tuitionShare,
        boardingCost: boarding,
        foodCostMonthly: foodMonthly,
        foodCostAnnual: foodAnnual,
        totalDebt: totalDebt,
      );

      if (!mounted) return;
      await Printing.sharePdf(
        bytes: await pdf.save(),
        filename:
            'Hawassa_University_Cost_Statement_${DateTime.now().year}.pdf',
      );

      // Log download for compliance
      try {
        await StudentStatementService().logStatementDownload();
      } catch (e) {
        debugPrint('Failed to log download: $e');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to generate statement: $e')),
      );
    }
  }

  Future<void> _downloadClearanceCertificate(NumberFormat formatter) async {
    if (_debtData == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Loading clearance data...')),
      );
      return;
    }

    try {
      final fullName = _debtData!['fullName'] ?? 'Student';
      final studentId = _debtData!['studentId'] ?? 'N/A';
      final program = _debtData!['program'] ?? 'N/A';
      final campus = _debtData!['campus'] ?? 'Main Campus';
      final academicYear =
          _debtData!['academicYear'] ?? DateTime.now().year.toString();
      final finalBalance =
          (_debtData!['currentBalance'] as num?)?.toDouble() ?? 0;

      final clearanceDate = DateTime.now().toString().split(' ')[0];

      final pdf = generateClearanceCertificatePdf(
        fullName: fullName,
        studentId: studentId,
        program: program,
        campus: campus,
        academicYear: academicYear,
        clearanceDate: clearanceDate,
        finalBalance: finalBalance,
      );

      if (!mounted) return;
      await Printing.sharePdf(
        bytes: await pdf.save(),
        filename: 'Hawassa_University_Clearance_Certificate_$studentId.pdf',
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Clearance certificate downloaded successfully'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to generate clearance certificate: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat.currency(locale: 'en_ET', symbol: 'ETB ');
    final title = _selectedIndex == 0
        ? (_isWithdrawalCompleted
              ? 'Dashboard Locked'
              : (_debtData != null &&
                        ((_debtData!['enrollmentStatus'] as String?) ?? '')
                                .toUpperCase() ==
                            'WITHDRAWN'
                    ? 'HU Student — Withdrawn'
                    : 'HU Student Debt System'))
        : _selectedIndex == 1
        ? 'Cost Statement'
        : _selectedIndex == 2
        ? 'My Activity'
        : _selectedIndex == 3
        ? 'Account'
        : 'More';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_selectedIndex == 0 || _selectedIndex == 1)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: _selectedIndex == 0
                  ? _loadDebtBalance
                  : _loadStudentStatement,
            ),
          if (_selectedIndex == 2) ...[
            IconButton(
              tooltip: 'Mark all read',
              icon: const Icon(Icons.done_all),
              onPressed: () => _notificationsKey.currentState?.markAllRead(),
            ),
            IconButton(
              tooltip: 'Clear all',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => _notificationsKey.currentState?.clearAll(),
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: () =>
                  _notificationsKey.currentState?.reload(),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Profile',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const ProfileScreen(),
                  ),
                );
              },
              icon: CircleAvatar(
                radius: 18,
                backgroundColor: Colors.white.withValues(alpha: 0.25),
                child: const Icon(Icons.person, size: 22),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: _selectedIndex == 0 && !_isWithdrawalCompleted
          ? FloatingActionButton(
              onPressed: _openPaymentScreen,
              backgroundColor: Colors.green[700],
              child: const Icon(Icons.add),
            )
          : null,
      body: OfflineStatusWidget(
        child: IndexedStack(
          index: _selectedIndex,
          children: [
            _buildDashboard(context, formatter),
            _buildStatement(context, formatter),
            NotificationsScreen(key: _notificationsKey, embedded: true),
            const AccountScreen(),
            MoreScreen(
              withdrawalStatus: _withdrawalStatus,
              onWithdrawalStatusChanged: _loadDebtBalance,
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
          if (index == 2) _refreshNotificationCount();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          const NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Statement',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _unreadNotifications > 0,
              label: Text('$_unreadNotifications'),
              child: const Icon(Icons.notifications_none),
            ),
            selectedIcon: Badge(
              isLabelVisible: _unreadNotifications > 0,
              label: Text('$_unreadNotifications'),
              child: const Icon(Icons.notifications),
            ),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.lock_outline),
            selectedIcon: Icon(Icons.lock),
            label: 'Account',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz_outlined),
            selectedIcon: Icon(Icons.more_horiz),
            label: 'More',
          ),
        ],
      ),
    );
  }

  Future<void> _handleAcceptStatement() async {
    setState(() => _isLoadingDebt = true);
    try {
      await StudentStatementService().acceptStatement();
      await _loadDebtBalance(); // Refresh to clear the lock
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Statement accepted successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to accept statement: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingDebt = false);
    }
  }

  Widget _buildStatementAcceptanceLock(NumberFormat formatter) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.assignment_late, size: 80, color: Colors.indigo),
            const SizedBox(height: 24),
            const Text(
              'Cost-Sharing Statement Pending',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            const Text(
              'To access your dashboard, you must first review and accept your official Cost-Sharing Statement. This document outlines your financial obligations to Hawassa University.',
              style: TextStyle(fontSize: 15, color: Colors.black87),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Card(
              color: Colors.blue[50],
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Text(
                      'I hereby acknowledge and accept the cost-sharing obligation calculated for my enrollment period at Hawassa University.',
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: Colors.indigo,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _downloadCostStatement(formatter),
                            icon: const Icon(Icons.picture_as_pdf),
                            label: const Text('Review PDF'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _handleAcceptStatement,
                            child: const Text('Accept & Enter'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
