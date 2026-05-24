import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/notification_service.dart';

enum _ActivityCategory { payment, withdrawal, clearance, system, other }

enum _FilterTab { all, unread }

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.embedded = false});

  /// When true, renders as feed only (no nested Scaffold/AppBar).
  final bool embedded;

  @override
  State<NotificationsScreen> createState() => NotificationsScreenState();
}

class NotificationsScreenState extends State<NotificationsScreen> {
  List<dynamic> _notifications = [];
  bool _isLoading = true;
  Timer? _pollTimer;
  _FilterTab _filterTab = _FilterTab.all;
  _ActivityCategory? _categoryFilter;

  int? _parseNotificationId(dynamic value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return int.tryParse(value?.toString() ?? '');
  }

  Map<String, dynamic> _parseData(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {};
  }

  _ActivityCategory _categoryFor(Map<String, dynamic> item) {
    final data = _parseData(item['data']);
    final type = (data['type']?.toString() ?? '').toUpperCase();
    final title = (item['title']?.toString() ?? '').toUpperCase();
    final body = (item['body']?.toString() ?? '').toUpperCase();
    final haystack = '$type $title $body';

    if (haystack.contains('PAYMENT') || haystack.contains('CHAPA')) {
      return _ActivityCategory.payment;
    }
    if (haystack.contains('WITHDRAWAL')) {
      return _ActivityCategory.withdrawal;
    }
    if (haystack.contains('CLEARANCE') || haystack.contains('GRADUAT')) {
      return _ActivityCategory.clearance;
    }
    if (type.contains('USER_') ||
        type.contains('STUDENT_CREATED') ||
        type.contains('STUDENT_DELETED') ||
        haystack.contains('ACCOUNT') ||
        haystack.contains('SYSTEM')) {
      return _ActivityCategory.system;
    }
    return _ActivityCategory.other;
  }

  String _categoryLabel(_ActivityCategory category) {
    switch (category) {
      case _ActivityCategory.payment:
        return 'Payments';
      case _ActivityCategory.withdrawal:
        return 'Withdrawals';
      case _ActivityCategory.clearance:
        return 'Clearance';
      case _ActivityCategory.system:
        return 'System';
      case _ActivityCategory.other:
        return 'Other';
    }
  }

  IconData _categoryIcon(_ActivityCategory category) {
    switch (category) {
      case _ActivityCategory.payment:
        return Icons.account_balance_wallet_outlined;
      case _ActivityCategory.withdrawal:
        return Icons.exit_to_app_outlined;
      case _ActivityCategory.clearance:
        return Icons.school_outlined;
      case _ActivityCategory.system:
        return Icons.settings_outlined;
      case _ActivityCategory.other:
        return Icons.notifications_none_outlined;
    }
  }

  Color _categoryColor(_ActivityCategory category) {
    switch (category) {
      case _ActivityCategory.payment:
        return const Color(0xFF059669);
      case _ActivityCategory.withdrawal:
        return const Color(0xFFD97706);
      case _ActivityCategory.clearance:
        return const Color(0xFF2563EB);
      case _ActivityCategory.system:
        return const Color(0xFF64748B);
      case _ActivityCategory.other:
        return const Color(0xFF94A3B8);
    }
  }

  String _dateGroupLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return 'This week';
    return 'Earlier';
  }

  @override
  void initState() {
    super.initState();
    _loadNotifications();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _loadNotifications(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> reload({bool silent = false}) => _loadNotifications(silent: silent);

  Future<void> markAllRead() async {
    await NotificationService.markAllRead();
    await _loadNotifications();
  }

  Future<void> clearAll() async {
    await NotificationService.clearAll();
    await _loadNotifications();
  }

  Future<void> _loadNotifications({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    try {
      final items = await NotificationService.getNotifications();
      if (mounted) setState(() => _notifications = items);
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading notifications: $e')),
        );
      }
    } finally {
      if (mounted && !silent) setState(() => _isLoading = false);
    }
  }

  Future<void> _markRead(int id) async {
    try {
      await NotificationService.markAsRead(id);
      await _loadNotifications();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Future<void> _delete(int id) async {
    try {
      await NotificationService.deleteNotification(id);
      await _loadNotifications();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  List<Map<String, dynamic>> get _filteredNotifications {
    return _notifications
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) {
          if (_filterTab == _FilterTab.unread && item['is_read'] == true) {
            return false;
          }
          if (_categoryFilter != null &&
              _categoryFor(item) != _categoryFilter) {
            return false;
          }
          return true;
        })
        .toList();
  }

  int get unreadCount =>
      _notifications.where((n) => (n as Map)['is_read'] != true).length;

  Widget _buildFilters() {
    final categories = _notifications
        .whereType<Map>()
        .map((item) => _categoryFor(Map<String, dynamic>.from(item)))
        .toSet()
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<_FilterTab>(
          segments: [
            ButtonSegment(
              value: _FilterTab.all,
              label: Text('All (${_notifications.length})'),
            ),
            ButtonSegment(
              value: _FilterTab.unread,
              label: Text('Unread ($unreadCount)'),
            ),
          ],
          selected: {_filterTab},
          onSelectionChanged: (value) {
            setState(() => _filterTab = value.first);
          },
        ),
        if (categories.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('All types'),
                selected: _categoryFilter == null,
                onSelected: (_) => setState(() => _categoryFilter = null),
              ),
              for (final category in categories)
                FilterChip(
                  avatar: Icon(
                    _categoryIcon(category),
                    size: 16,
                    color: _categoryColor(category),
                  ),
                  label: Text(_categoryLabel(category)),
                  selected: _categoryFilter == category,
                  onSelected: (_) =>
                      setState(() => _categoryFilter = category),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildFeed() {
    final dateFormat = DateFormat('MMM d, h:mm a');
    final filtered = _filteredNotifications;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.notifications_none, size: 56, color: Colors.grey[400]),
              const SizedBox(height: 12),
              Text(
                _filterTab == _FilterTab.unread
                    ? 'No unread notifications'
                    : 'No activity yet',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Updates about payments, withdrawals, and approvals appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

  final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in filtered) {
      final createdAt = DateTime.tryParse(item['created_at'].toString());
      final label = createdAt != null ? _dateGroupLabel(createdAt) : 'Earlier';
      grouped.putIfAbsent(label, () => []).add(item);
    }

    const groupOrder = ['Today', 'Yesterday', 'This week', 'Earlier'];
    final sections = groupOrder.where(grouped.containsKey).toList();

    return RefreshIndicator(
      onRefresh: _loadNotifications,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.embedded) ...[
            Text(
              'All updates related to your account',
              style: TextStyle(color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
          ],
          _buildFilters(),
          const SizedBox(height: 16),
          for (final section in sections) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                section.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: Colors.grey[600],
                ),
              ),
            ),
            for (final item in grouped[section]!) ...[
              _buildActivityCard(item, dateFormat),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildActivityCard(
    Map<String, dynamic> item,
    DateFormat dateFormat,
  ) {
    final notificationId = _parseNotificationId(item['notification_id']);
    final isRead = item['is_read'] == true;
    final createdAt = DateTime.tryParse(item['created_at'].toString());
    final title = item['title']?.toString() ?? 'Notification';
    final body = item['body']?.toString() ?? '';
    final category = _categoryFor(item);
    final color = _categoryColor(category);

    return Dismissible(
      key: ValueKey(item['notification_id']),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.red[400],
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        if (notificationId != null) {
          await _delete(notificationId);
        }
        return false;
      },
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isRead ? Colors.grey.shade300 : const Color(0xFFBFDBFE),
          ),
        ),
        color: isRead ? Colors.white : const Color(0xFFF8FAFF),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isRead || notificationId == null
              ? null
              : () => _markRead(notificationId),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_categoryIcon(category), color: color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight:
                                  isRead ? FontWeight.w600 : FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          if (!isRead)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'New',
                                style: TextStyle(
                                  color: Colors.blue.shade700,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(color: color.withValues(alpha: 0.35)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _categoryLabel(category),
                              style: TextStyle(
                                color: color,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(body),
                      const SizedBox(height: 8),
                      Text(
                        createdAt != null ? dateFormat.format(createdAt) : '',
                        style: TextStyle(color: Colors.grey[600], fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (isRead)
                  const Icon(Icons.done, color: Colors.green, size: 18)
                else
                  Icon(Icons.circle, size: 10, color: Colors.green[700]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feed = _buildFeed();

    if (widget.embedded) {
      return feed;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Activity'),
        actions: [
          IconButton(
            tooltip: 'Mark all read',
            icon: const Icon(Icons.done_all),
            onPressed: markAllRead,
          ),
          IconButton(
            tooltip: 'Clear all',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: clearAll,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadNotifications,
          ),
        ],
      ),
      body: feed,
    );
  }
}
