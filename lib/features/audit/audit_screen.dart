import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/audit-logs', pageSize: 20);
  static const _entities = ['employee', 'client', 'role', 'department', 'designation'];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _details(Map<String, dynamic> r) {
    String pretty(dynamic v) => v == null ? '—' : const JsonEncoderIndent().convert(v);
    showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${r['action']} · ${r['entity']}'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['actor_email'] ?? 'system'} · ${dateTimeText(r['created_at'])}', style: Theme.of(dc).textTheme.bodySmall),
              const SizedBox(height: 14),
              Text('Before', style: Theme.of(dc).textTheme.titleSmall),
              SelectableText(pretty(r['before']), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              const SizedBox(height: 14),
              Text('After', style: Theme.of(dc).textTheme.titleSmall),
              SelectableText(pretty(r['after']), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'Audit logs', subtitle: 'Who changed what, and when. Entries cannot be edited or deleted.'),
      PagedTable(
        controller: _c,
        emptyMessage: 'No activity recorded yet',
        onRowTap: _details,
        filters: [
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Entity'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final e in _entities) DropdownMenuItem(value: e, child: Text(StatusBadge.pretty(e)))],
              onChanged: (v) => _c.setFilter('entity', v),
            ),
          ),
        ],
        columns: [
          TableColumn('When', (r) => Text(dateTimeText(r['created_at']))),
          TableColumn('User', (r) => Text(r['actor_email'] as String? ?? 'system')),
          TableColumn('Action', (r) => Text(StatusBadge.pretty(r['action'] as String), style: const TextStyle(fontWeight: FontWeight.w600))),
          TableColumn('Entity', (r) => Text(StatusBadge.pretty(r['entity'] as String))),
          TableColumn('Reference', (r) => Text((r['entity_id'] as String? ?? '—').length > 8 ? '${(r['entity_id'] as String).substring(0, 8)}…' : (r['entity_id'] as String? ?? '—'))),
        ],
        mobileTitle: (r) => Text('${StatusBadge.pretty(r['action'] as String)} · ${StatusBadge.pretty(r['entity'] as String)}'),
        mobileSubtitle: (r) => Text('${r['actor_email'] ?? 'system'} · ${dateTimeText(r['created_at'])}'),
      ),
    ]);
  }
}

class JsonEncoderIndent {
  const JsonEncoderIndent();
  String convert(dynamic v) => _enc(v, 0);

  String _enc(dynamic v, int d) {
    final pad = '  ' * d;
    if (v is Map) {
      if (v.isEmpty) return '{}';
      return '{\n${v.entries.map((e) => '$pad  "${e.key}": ${_enc(e.value, d + 1)}').join(',\n')}\n$pad}';
    }
    if (v is List) {
      if (v.isEmpty) return '[]';
      return '[\n${v.map((e) => '$pad  ${_enc(e, d + 1)}').join(',\n')}\n$pad]';
    }
    return v is String ? '"$v"' : '$v';
  }
}
