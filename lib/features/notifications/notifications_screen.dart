import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';

IconData notificationIcon(String kind) => switch (kind) {
      'leave_request' || 'leave_decision' => Icons.event_available_outlined,
      'equipment' => Icons.videocam_outlined,
      'payroll' => Icons.payments_outlined,
      'video' || 'revision' => Icons.movie_filter_outlined,
      _ => Icons.notifications_none,
    };

/// Bell with an unread badge for the top bar. Polls gently; failures are silent.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int _count = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final r = await context.read<ApiClient>().get('/notifications/unread-count') as Map<String, dynamic>;
      if (mounted) setState(() => _count = (r['count'] as num).toInt());
    } catch (_) {/* the bell is a convenience */}
  }

  @override
  Widget build(BuildContext context) {
    // Refresh whenever the user leaves the notifications page.
    return IconButton(
      tooltip: _count == 0 ? 'Notifications' : '$_count unread notifications',
      icon: Badge(isLabelVisible: _count > 0, label: Text(_count > 99 ? '99+' : '$_count'), child: const Icon(Icons.notifications_none)),
      onPressed: () async {
        context.go('/notifications');
        await Future<void>.delayed(const Duration(seconds: 2));
        _poll();
      },
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/notifications', pageSize: 20);
  bool _unreadOnly = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _open(Map<String, dynamic> n) async {
    final api = context.read<ApiClient>();
    final link = n['link'] as String?;
    final router = GoRouter.of(context);
    if (n['is_read'] == false) {
      try {
        await api.patch('/notifications/${n['id']}/read', {});
        _c.load();
      } catch (_) {/* reading state is not critical */}
    }
    if (link != null && link.startsWith('/')) router.go(link);
  }

  Future<void> _readAll() async {
    try {
      await context.read<ApiClient>().post('/notifications/read-all');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(title: 'Notifications', subtitle: 'Approvals, assignments, deadlines and payroll updates for you.', actions: [
        OutlinedButton.icon(onPressed: _readAll, icon: const Icon(Icons.done_all), label: const Text('Mark all as read')),
      ]),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<bool>(segments: const [ButtonSegment(value: false, label: Text('All')), ButtonSegment(value: true, label: Text('Unread'))], selected: {_unreadOnly}, onSelectionChanged: (s) { setState(() => _unreadOnly = s.first); _c.setFilter('unread', s.first ? '1' : null); }),
      ),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        showSearch: false,
        emptyMessage: _unreadOnly ? 'You are all caught up' : 'No notifications yet',
        onRowTap: _open,
        columns: [
          TableColumn('', (r) => Icon(notificationIcon(r['kind'] as String), color: r['is_read'] == true ? Theme.of(context).disabledColor : Theme.of(context).colorScheme.primary)),
          TableColumn('Notification', (r) => SizedBox(width: 480, child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Text(r['title'] as String, style: TextStyle(fontWeight: r['is_read'] == true ? FontWeight.w500 : FontWeight.w800)), if (r['body'] != null) Text(r['body'] as String, style: Theme.of(context).textTheme.bodySmall)]))),
          TableColumn('When', (r) => Text(dateTimeText(r['created_at']))),
        ],
        mobileTitle: (r) => Text(r['title'] as String, style: TextStyle(fontWeight: r['is_read'] == true ? FontWeight.w500 : FontWeight.w800)),
        mobileSubtitle: (r) => Text('${r['body'] ?? ''}\n${dateTimeText(r['created_at'])}'),
      ),
    ]);
  }
}
