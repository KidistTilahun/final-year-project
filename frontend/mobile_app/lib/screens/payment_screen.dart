import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/student_statement_service.dart';

const _ethiopianBanks = [
  'Commercial Bank of Ethiopia (CBE)',
  'Dashen Bank',
  'Bank of Abyssinia',
  'Awash Bank',
  'Cooperative Bank of Oromia',
  'Hibret Bank',
  'Zemen Bank',
  'Nib International Bank',
  'Wegagen Bank',
  'Other',
];

class PaymentLineItem {
  PaymentLineItem({
    required this.id,
    required this.label,
    required this.amount,
    this.selected = true,
  });

  final String id;
  final String label;
  final double amount;
  bool selected;
}

class PaymentScreen extends StatefulWidget {
  const PaymentScreen({
    super.key,
    this.outstandingBalance,
    this.costBreakdown,
  });

  final double? outstandingBalance;
  final Map<String, dynamic>? costBreakdown;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _transactionRefController = TextEditingController();
  final _notesController = TextEditingController();
  final _currencyFmt = NumberFormat.currency(locale: 'en_ET', symbol: 'ETB ');

  String _selectedMethod = 'CHAPA';
  String? _selectedBank;
  bool _isLoading = false;
  bool _loadingBreakdown = true;
  String? _pendingTxRef;
  String? _proofImageBase64;
  String? _proofFileName;

  List<PaymentLineItem> _lineItems = [];
  double? _outstandingBalance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _outstandingBalance = widget.outstandingBalance;
    _initLineItems(widget.costBreakdown);
    if (widget.costBreakdown == null) {
      _loadCostBreakdown();
    } else {
      _loadingBreakdown = false;
    }
    _syncAmountFromSelection();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amountController.dispose();
    _transactionRefController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingTxRef != null) {
      _verifyChapa(_pendingTxRef!);
    }
  }

  void _initLineItems(Map<String, dynamic>? breakdown) {
    if (breakdown == null) return;

    final rawItems = breakdown['payableLineItems'];
    if (rawItems is List && rawItems.isNotEmpty) {
      _lineItems = rawItems.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return PaymentLineItem(
          id: '${map['id']}',
          label: '${map['label']}',
          amount: (map['amount'] as num?)?.toDouble() ?? 0,
        );
      }).where((i) => i.amount > 0).toList();
      return;
    }

    final tuition = (breakdown['tuitionStudentShare'] as num?)?.toDouble() ?? 0;
    final boarding = (breakdown['boardingCost'] as num?)?.toDouble() ?? 0;
    final food = (breakdown['foodCostAnnual'] as num?)?.toDouble() ?? 0;
    final health = (breakdown['healthInsuranceFee'] as num?)?.toDouble() ?? 0;
    final other = (breakdown['otherFees'] as num?)?.toDouble() ?? 0;
    final sharePct = breakdown['tuitionSharePercent'] ?? 15;

    _lineItems = [
      if (tuition > 0)
        PaymentLineItem(
          id: 'tuition_share',
          label: 'Tuition share ($sharePct%)',
          amount: tuition,
        ),
      if (boarding > 0)
        PaymentLineItem(id: 'boarding', label: 'Boarding', amount: boarding),
      if (food > 0)
        PaymentLineItem(id: 'food', label: 'Food (10 months)', amount: food),
      if (health > 0)
        PaymentLineItem(id: 'health_insurance', label: 'Health insurance', amount: health),
      if (other > 0)
        PaymentLineItem(id: 'other_fees', label: 'Other fees', amount: other),
    ];
  }

  Future<void> _loadCostBreakdown() async {
    setState(() => _loadingBreakdown = true);
    try {
      final data = await StudentStatementService().getCostBreakdown();
      final breakdown = data['costBreakdown'] as Map<String, dynamic>?;
      if (breakdown != null) {
        _initLineItems(breakdown);
      }
    } catch (_) {
      // Cost lines are optional; user can still enter amount manually.
    } finally {
      if (mounted) {
        setState(() => _loadingBreakdown = false);
        _syncAmountFromSelection();
      }
    }
  }

  double get _selectedTotal {
    return _lineItems
        .where((item) => item.selected)
        .fold(0.0, (sum, item) => sum + item.amount);
  }

  bool get _allSelected =>
      _lineItems.isNotEmpty && _lineItems.every((item) => item.selected);

  void _syncAmountFromSelection() {
    if (_lineItems.isEmpty) {
      if (_outstandingBalance != null && _outstandingBalance! > 0) {
        _amountController.text = _outstandingBalance!.toStringAsFixed(2);
      }
      return;
    }
    final total = _selectedTotal;
    if (total > 0) {
      var capped = total;
      if (_outstandingBalance != null && _outstandingBalance! > 0) {
        capped = total > _outstandingBalance! ? _outstandingBalance! : total;
      }
      _amountController.text = capped.toStringAsFixed(2);
    }
  }

  void _toggleSelectAll(bool? value) {
    final select = value ?? false;
    setState(() {
      for (final item in _lineItems) {
        item.selected = select;
      }
      _syncAmountFromSelection();
    });
  }

  Future<Map<String, String>> _authHeaders({bool json = true}) async {
    final headers = await ApiClient.authHeaders(forceRefresh: true);
    if (json) headers['Content-Type'] = 'application/json';
    return headers;
  }

  Future<void> _pickProofImage() async {
    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

    if (source == null) return;

    final file = await picker.pickImage(
      source: source,
      imageQuality: 60,
      maxWidth: 1280,
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    if (bytes.length > 400 * 1024) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image is too large. Please use a photo under 400KB.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final mime = file.path.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
    setState(() {
      _proofImageBase64 = 'data:image/$mime;base64,${base64Encode(bytes)}';
      _proofFileName = file.name;
    });
  }

  void _clearProofImage() {
    setState(() {
      _proofImageBase64 = null;
      _proofFileName = null;
    });
  }

  Future<void> _payWithChapa() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    try {
      final headers = await _authHeaders();
      final amount = double.parse(_amountController.text);

      for (final baseUrl in ApiConfig.candidateBaseUrls()) {
        try {
          final res = await http
              .post(
                Uri.parse('$baseUrl/api/payment/chapa/initialize'),
                headers: headers,
                body: jsonEncode({'amount': amount}),
              )
              .timeout(const Duration(seconds: 10));

          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final checkoutUrl = data['checkoutUrl'] as String?;
            final txRef = data['txRef'] as String?;

            if (checkoutUrl == null || txRef == null) {
              throw Exception('Invalid response from server');
            }

            _pendingTxRef = txRef;
            final uri = Uri.parse(checkoutUrl);
            if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
              throw Exception('Could not open Chapa checkout');
            }
            return;
          }

          final err = jsonDecode(res.body)['error'] ?? 'Unknown error';
          throw Exception(err);
        } catch (e) {
          if (e is Exception && !e.toString().contains('Request failed')) rethrow;
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyChapa(String txRef) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _pendingTxRef = null;
    });

    try {
      final headers = await _authHeaders();

      for (final baseUrl in ApiConfig.candidateBaseUrls()) {
        try {
          final res = await http
              .post(
                Uri.parse('$baseUrl/api/payment/chapa/verify'),
                headers: headers,
                body: jsonEncode({'txRef': txRef}),
              )
              .timeout(const Duration(seconds: 10));

          if (res.statusCode == 200) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Payment received! Pending finance verification.'),
                backgroundColor: Colors.green,
              ),
            );
            Navigator.pop(context, true);
            return;
          }

          final err = jsonDecode(res.body)['error'] ?? 'Verification failed';
          throw Exception(err);
        } catch (e) {
          if (e is Exception && !e.toString().contains('Request failed')) rethrow;
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payment verification failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _recordManualPayment() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedMethod == 'BANK_TRANSFER' &&
        (_selectedBank == null || _selectedBank!.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select your bank'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if ((_selectedMethod == 'RECEIPT' || _selectedMethod == 'BANK_TRANSFER') &&
        _proofImageBase64 == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload a photo of your payment receipt'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final headers = await _authHeaders();
      final body = <String, dynamic>{
        'amount': double.parse(_amountController.text),
        'paymentMethod': _selectedMethod,
        'transactionRef': _transactionRefController.text.isNotEmpty
            ? _transactionRefController.text
            : null,
        'notes': _notesController.text.isNotEmpty ? _notesController.text : null,
        'bankName': _selectedBank,
        'proofUrl': _proofImageBase64,
      };

      for (final baseUrl in ApiConfig.candidateBaseUrls()) {
        try {
          final res = await http
              .post(
                Uri.parse('$baseUrl/api/payment/record'),
                headers: headers,
                body: jsonEncode(body),
              )
              .timeout(const Duration(seconds: 20));

          if (res.statusCode == 201) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Payment submitted with proof. Finance will review and confirm.',
                ),
                backgroundColor: Colors.blue,
              ),
            );
            Navigator.pop(context, true);
            return;
          }

          final decoded = jsonDecode(res.body);
          final err = decoded['error'] ?? decoded['detail'] ?? 'Unknown error';
          throw Exception('$err');
        } catch (e) {
          if (e is Exception && !e.toString().contains('Request failed')) rethrow;
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onSubmit() {
    if (_selectedMethod == 'CHAPA') {
      _payWithChapa();
    } else {
      _recordManualPayment();
    }
  }

  Widget _buildCostSelectionCard() {
    if (_loadingBreakdown) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (_lineItems.isEmpty) {
      return Card(
        color: Colors.blueGrey[50],
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            _outstandingBalance != null
                ? 'Outstanding balance: ${_currencyFmt.format(_outstandingBalance)}'
                : 'Enter the amount you are paying below.',
            style: const TextStyle(fontSize: 14),
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Cost-sharing items',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                Checkbox(
                  value: _allSelected,
                  tristate: true,
                  onChanged: _toggleSelectAll,
                ),
                const Text('Select all'),
              ],
            ),
            const SizedBox(height: 4),
            ..._lineItems.map(
              (item) => CheckboxListTile(
                value: item.selected,
                onChanged: (v) {
                  setState(() {
                    item.selected = v ?? false;
                    _syncAmountFromSelection();
                  });
                },
                title: Text(item.label),
                subtitle: Text(_currencyFmt.format(item.amount)),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Selected total',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  _currencyFmt.format(_selectedTotal),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Colors.green[800],
                  ),
                ),
              ],
            ),
            if (_outstandingBalance != null && _outstandingBalance! > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Outstanding balance: ${_currencyFmt.format(_outstandingBalance)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isChapaSelected = _selectedMethod == 'CHAPA';
    final isManual = !isChapaSelected;

    return Scaffold(
      appBar: AppBar(title: const Text('Make Payment')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              _buildCostSelectionCard(),
              const SizedBox(height: 16),
              const Text(
                'Payment Method',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _MethodCard(
                    label: 'Chapa',
                    icon: Icons.credit_card,
                    color: Colors.green,
                    selected: _selectedMethod == 'CHAPA',
                    onTap: () => setState(() => _selectedMethod = 'CHAPA'),
                  ),
                  const SizedBox(width: 10),
                  _MethodCard(
                    label: 'Bank Transfer',
                    icon: Icons.account_balance,
                    color: Colors.blue,
                    selected: _selectedMethod == 'BANK_TRANSFER',
                    onTap: () => setState(() => _selectedMethod = 'BANK_TRANSFER'),
                  ),
                  const SizedBox(width: 10),
                  _MethodCard(
                    label: 'Receipt',
                    icon: Icons.receipt_long,
                    color: Colors.orange,
                    selected: _selectedMethod == 'RECEIPT',
                    onTap: () => setState(() => _selectedMethod = 'RECEIPT'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (isChapaSelected)
                Card(
                  color: Colors.green[50],
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.green.shade200),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.green),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'You will be redirected to Chapa to pay securely. '
                            'Return to the app after payment to confirm.',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_selectedMethod == 'BANK_TRANSFER') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _selectedBank,
                  decoration: const InputDecoration(
                    labelText: 'Bank',
                    prefixIcon: Icon(Icons.account_balance),
                    border: OutlineInputBorder(),
                  ),
                  items: _ethiopianBanks
                      .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedBank = v),
                  validator: (v) =>
                      _selectedMethod == 'BANK_TRANSFER' && (v == null || v.isEmpty)
                      ? 'Select a bank'
                      : null,
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                decoration: InputDecoration(
                  labelText: 'Amount to pay (ETB)',
                  prefixIcon: const Icon(Icons.attach_money),
                  hintText: _selectedTotal > 0
                      ? _selectedTotal.toStringAsFixed(2)
                      : '5000.00',
                  border: const OutlineInputBorder(),
                  helperText: _lineItems.isNotEmpty
                      ? 'Auto-filled from selected items (you can adjust)'
                      : null,
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Amount is required';
                  final n = double.tryParse(v);
                  if (n == null || n <= 0) return 'Enter a valid positive amount';
                  if (_outstandingBalance != null &&
                      _outstandingBalance! > 0 &&
                      n > _outstandingBalance! + 0.01) {
                    return 'Amount exceeds outstanding balance';
                  }
                  return null;
                },
              ),
              if (isManual) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _transactionRefController,
                  decoration: InputDecoration(
                    labelText: _selectedMethod == 'BANK_TRANSFER'
                        ? 'Bank reference / transaction ID'
                        : 'Receipt number',
                    prefixIcon: const Icon(Icons.receipt),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _isLoading ? null : _pickProofImage,
                  icon: const Icon(Icons.upload_file),
                  label: Text(
                    _proofFileName == null
                        ? 'Upload payment proof (photo)'
                        : 'Proof: $_proofFileName',
                  ),
                ),
                if (_proofImageBase64 != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      base64Decode(_proofImageBase64!.split(',').last),
                      height: 120,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isLoading ? null : _pickProofImage,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Replace image'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isLoading ? null : _clearProofImage,
                          icon: const Icon(Icons.close),
                          label: const Text('Remove image'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    prefixIcon: Icon(Icons.note),
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
              ],
              const SizedBox(height: 28),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _isLoading ? null : _onSubmit,
                  icon: _isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(isChapaSelected ? Icons.open_in_browser : Icons.send),
                  label: Text(
                    isChapaSelected ? 'Pay with Chapa' : 'Submit for finance review',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        isChapaSelected ? Colors.green[700] : Colors.blue[700],
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              if (_pendingTxRef != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _verifyChapa(_pendingTxRef!),
                  icon: const Icon(Icons.verified),
                  label: const Text('I completed payment — verify now'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.12) : Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color : Colors.grey.shade300,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? color : Colors.grey, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? color : Colors.grey[700],
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
