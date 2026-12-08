import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import 'stages.dart';

class VideoDetailScreen extends StatefulWidget {
  const VideoDetailScreen({super.key, required this.id});
  final String id;

  @override
  State<VideoDetailScreen> createState() => _VideoDetailScreenState();
}

class _VideoDetailScreenState extends State<VideoDetailScreen> {
  Map<String, dynamic>? _v;
  List<Map<String, dynamic>> _history = [];
  String? _error;
  bool _loading = true;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('/videos/${widget.id}'), _api.get('/videos/${widget.id}/history')]);
      _v = r[0] as Map<String, dynamic>;
      _history = (r[1] as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _setStage(String stage) async {
    String? note;
    if (stage == 'changes_requested') {
      final c = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (dc) => AlertDialog(
          title: const Text('Revision requested'),
          content: SizedBox(width: 420, child: TextField(controller: c, autofocus: true, maxLines: 3, decoration: const InputDecoration(labelText: 'What did the client ask to change?'))),
          actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dc, c.text.trim()), child: const Text('Save'))],
        ),
      );
      c.dispose();
      if (note == null) return;
    }
    try {
      await _api.patch('/videos/${widget.id}/stage', {'stage': stage, if (note != null && note.isNotEmpty) 'note': note});
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _edit() async {
    final v = _v!;
    final title = TextEditingController(text: v['title'] as String);
    final raw = TextEditingController(text: v['raw_footage_link'] as String? ?? '');
    final fin = TextEditingController(text: v['final_video_link'] as String? ?? '');
    DateTime? d(String k) => DateTime.tryParse(v[k] as String? ?? '');
    var dates = {'expected_delivery_date': d('expected_delivery_date'), 'editing_deadline': d('editing_deadline'), 'editing_start_date': d('editing_start_date'), 'editing_completed_date': d('editing_completed_date')};
    const labels = {'expected_delivery_date': 'Expected delivery', 'editing_deadline': 'Editing deadline', 'editing_start_date': 'Editing start', 'editing_completed_date': 'Editing completed'};
    final key = GlobalKey<FormState>();
    String? urlOk(String? s) => (s == null || s.trim().isEmpty || (Uri.tryParse(s.trim())?.hasScheme ?? false)) ? null : 'Enter a full link (https://…)';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(
          builder: (dc, setS) => AlertDialog(
            title: const Text('Edit video'),
            content: SizedBox(
              width: 560,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(controller: title, decoration: const InputDecoration(labelText: 'Title *'), validator: (s) => (s == null || s.trim().length < 2) ? 'Required' : null),
                    const SizedBox(height: 14),
                    Wrap(spacing: 12, runSpacing: 14, children: [
                      for (final e in labels.entries)
                        SizedBox(
                          width: 250,
                          child: InkWell(
                            onTap: () async {
                              final p = await showDatePicker(context: dc, initialDate: dates[e.key] ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
                              if (p != null) setS(() => dates = {...dates, e.key: p});
                            },
                            child: InputDecorator(decoration: InputDecoration(labelText: e.value, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)), child: Text(dates[e.key] == null ? '—' : dateText(dates[e.key]!.toIso8601String()))),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 14),
                    TextFormField(controller: raw, decoration: const InputDecoration(labelText: 'Raw footage link'), validator: urlOk),
                    const SizedBox(height: 14),
                    TextFormField(controller: fin, decoration: const InputDecoration(labelText: 'Final video link'), validator: urlOk),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                  ]),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  try {
                    await _api.put('/videos/${widget.id}', {
                      'title': title.text.trim(),
                      for (final e in dates.entries) e.key: e.value == null ? null : ymd(e.value!),
                      'raw_footage_link': nullIfEmpty(raw.text),
                      'final_video_link': nullIfEmpty(fin.text),
                    });
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );
    title.dispose();
    raw.dispose();
    fin.dispose();
    if (saved == true) _load();
  }

  Future<void> _assign() async {
    List<Map<String, dynamic>> emps;
    try {
      emps = await Lookups(_api).employees();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final current = <String>{for (final a in (_v!['assignments'] as List)) '${(a['employee'] as Map)['id']}:${a['role']}'};
    String role = 'editor';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: const Text('Assign people'),
          content: SizedBox(
            width: 460,
            height: 440,
            child: Column(children: [
              SegmentedButton<String>(
                segments: [for (final e in assignmentRoles.entries) ButtonSegment(value: e.key, label: Text(e.value))],
                selected: {role},
                onSelectionChanged: (s) => setS(() => role = s.first),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(children: [
                  for (final e in emps)
                    CheckboxListTile(
                      dense: true,
                      value: current.contains('${e['id']}:$role'),
                      title: Text(e['full_name'] as String),
                      subtitle: Text((e['department'] as Map?)?['name'] as String? ?? ''),
                      onChanged: (v) => setS(() => v == true ? current.add('${e['id']}:$role') : current.remove('${e['id']}:$role')),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Save'))],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _api.put('/videos/${widget.id}/assignments', {
        'assignments': [for (final k in current) {'employee_id': k.split(':')[0], 'role': k.split(':')[1]}],
      });
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context, title: 'Delete video?', message: '"${_v!['title']}" and its history will be removed.', confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await _api.delete('/videos/${widget.id}');
      if (mounted) context.go('/videos');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final v = _v!;
    final t = Theme.of(context);
    final canEdit = auth.can('videos', 'edit');
    final stage = v['stage'] as String;

    Widget f(String label, String? val) => SizedBox(
          width: 220,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: t.textTheme.bodySmall), const SizedBox(height: 2), Text((val == null || val.isEmpty) ? '—' : val, style: t.textTheme.titleSmall)]),
        );

    return ListView(padding: const EdgeInsets.all(24), children: [
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => context.go('/videos'), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('All videos'))),
      PageHeader(
        title: v['title'] as String,
        subtitle: '${(v['client'] as Map?)?['business_name'] ?? ''} · ${(v['project'] as Map?)?['name'] ?? ''}',
        actions: [
          if (canEdit) OutlinedButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
          if (auth.can('videos', 'delete')) OutlinedButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
        ],
      ),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Production stage', style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(canEdit ? 'Tap a stage to move the video there.' : 'Current progress of this video.', style: t.textTheme.bodySmall),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < videoStages.length; i++)
              ChoiceChip(
                label: Text('${i + 1}. ${stageLabel(videoStages[i])}'),
                selected: videoStages[i] == stage,
                selectedColor: stageColor(videoStages[i]).withValues(alpha: 0.2),
                side: BorderSide(color: videoStages.indexOf(stage) >= i ? stageColor(videoStages[i]) : t.colorScheme.outline),
                labelStyle: t.textTheme.labelMedium?.copyWith(fontWeight: videoStages[i] == stage ? FontWeight.w800 : FontWeight.w500, color: videoStages.indexOf(stage) >= i ? stageColor(videoStages[i]) : null),
                onSelected: canEdit && videoStages[i] != stage ? (_) => _setStage(videoStages[i]) : null,
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final details = AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Details', style: t.textTheme.titleMedium),
            const SizedBox(height: 14),
            Wrap(spacing: 24, runSpacing: 16, children: [
              f('Expected delivery', dateText(v['expected_delivery_date'])),
              f('Actual delivery', dateText(v['delivery_date'])),
              f('Footage uploaded', dateText(v['upload_date'])),
              f('Editing start', dateText(v['editing_start_date'])),
              f('Editing deadline', dateText(v['editing_deadline'])),
              f('Editing completed', dateText(v['editing_completed_date'])),
              f('Client review', dateText(v['client_review_date'])),
              f('Revisions', '${v['revision_count']}'),
            ]),
            const SizedBox(height: 14),
            _link(context, 'Raw footage', v['raw_footage_link'] as String?),
            _link(context, 'Final video', v['final_video_link'] as String?),
          ]),
        );
        final people = AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Team', style: t.textTheme.titleMedium)),
              if (auth.can('videos', 'assign')) TextButton.icon(onPressed: _assign, icon: const Icon(Icons.group_add_outlined, size: 18), label: const Text('Assign')),
            ]),
            const SizedBox(height: 8),
            for (final r in assignmentRoles.entries) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [SizedBox(width: 110, child: Text(r.value, style: t.textTheme.bodySmall)), Expanded(child: Text(assignee(v, r.key) ?? 'Not assigned', style: t.textTheme.titleSmall))])),
          ]),
        );
        return wide ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: details), const SizedBox(width: 16), Expanded(flex: 2, child: people)]) : Column(children: [details, const SizedBox(height: 16), people]);
      }),
      const SizedBox(height: 16),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('History', style: t.textTheme.titleMedium),
          const SizedBox(height: 14),
          if (_history.isEmpty) Text('No history yet', style: t.textTheme.bodySmall),
          for (var i = 0; i < _history.length; i++) _HistoryRow(entry: _history[i], last: i == _history.length - 1),
        ]),
      ),
    ]);
  }

  Widget _link(BuildContext context, String label, String? url) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(width: 110, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          Expanded(child: url == null ? const Text('—') : SelectableText(url, style: TextStyle(color: Theme.of(context).colorScheme.primary, decoration: TextDecoration.underline))),
        ]),
      );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry, required this.last});
  final Map<String, dynamic> entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final to = entry['to_stage'] as String;
    final from = entry['from_stage'] as String?;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 24,
          child: Column(children: [
            Container(width: 12, height: 12, margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(color: stageColor(to), shape: BoxShape.circle)),
            if (!last) Expanded(child: Container(width: 2, color: t.colorScheme.outline)),
          ]),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(from == null ? 'Created as ${stageLabel(to)}' : '${stageLabel(from)} → ${stageLabel(to)}', style: t.textTheme.titleSmall),
              Text('${dateTimeText(entry['created_at'])} · ${(entry['by'] as Map?)?['email'] ?? 'system'}', style: t.textTheme.bodySmall),
              if (entry['note'] != null && '${entry['note']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${entry['note']}', style: t.textTheme.bodyMedium)),
            ]),
          ),
        ),
      ]),
    );
  }
}
