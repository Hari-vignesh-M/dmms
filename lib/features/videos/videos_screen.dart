import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';
import 'stages.dart';

class VideosScreen extends StatefulWidget {
  const VideosScreen({super.key, this.projectId});
  final String? projectId;

  @override
  State<VideosScreen> createState() => _VideosScreenState();
}

class _VideosScreenState extends State<VideosScreen> {
  bool _board = true;
  String? _projectId;
  String? _clientId;
  List<Map<String, dynamic>> _projects = [];
  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _videos = [];
  bool _loading = true;
  String? _error;
  PagedController? _list;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _projectId = widget.projectId;
    _loadRefs();
    _loadBoard();
    _list = PagedController(_api, '/videos', pageSize: 15)..filters['project_id'] = _projectId;
  }

  @override
  void dispose() {
    _list?.dispose();
    super.dispose();
  }

  Future<void> _loadRefs() async {
    try {
      final r = await Future.wait([_api.get('/projects', query: {'pageSize': 100}), _api.get('/clients', query: {'pageSize': 100})]);
      _projects = ((r[0] as Map)['items'] as List).cast<Map<String, dynamic>>();
      _clients = ((r[1] as Map)['items'] as List).cast<Map<String, dynamic>>();
      if (mounted) setState(() {});
    } catch (_) {/* filters are optional; board still works */}
  }

  Future<void> _loadBoard() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/videos', query: {'pageSize': 100, 'project_id': _projectId, 'client_id': _clientId}) as Map<String, dynamic>;
      _videos = (res['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyFilters() {
    _loadBoard();
    _list?.filters['project_id'] = _projectId;
    _list?.filters['client_id'] = _clientId;
    _list?.page = 1;
    _list?.load();
  }

  Future<void> _move(Map<String, dynamic> video, String stage) async {
    if (video['stage'] == stage) return;
    String? note;
    if (stage == 'changes_requested') {
      note = await _askNote('What changes did the client request?');
      if (note == null) return; // cancelled
    }
    final old = video['stage'] as String;
    setState(() => video['stage'] = stage); // optimistic
    try {
      final updated = await _api.patch('/videos/${video['id']}/stage', {'stage': stage, if (note != null && note.isNotEmpty) 'note': note}) as Map<String, dynamic>;
      final i = _videos.indexWhere((v) => v['id'] == video['id']);
      if (i >= 0 && mounted) setState(() => _videos[i] = updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => video['stage'] = old);
      showMessage(context, errorText(e), error: true);
    }
  }

  Future<String?> _askNote(String label) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Add a note'),
        content: SizedBox(width: 420, child: TextField(controller: c, autofocus: true, maxLines: 3, decoration: InputDecoration(labelText: label))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dc, c.text.trim()), child: const Text('Move')),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _create() async {
    List<Map<String, dynamic>> projects = _projects;
    final title = TextEditingController();
    String? projectId = _projectId;
    DateTime? due;
    final key = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(
          builder: (dc, setS) => AlertDialog(
            title: const Text('New video'),
            content: SizedBox(
              width: 480,
              child: Form(
                key: key,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(
                    initialValue: projectId,
                    decoration: const InputDecoration(labelText: 'Project *'),
                    items: [for (final p in projects) DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']} · ${(p['client'] as Map?)?['business_name'] ?? ''}', overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => projectId = v,
                    validator: (v) => v == null ? 'Required' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(controller: title, decoration: const InputDecoration(labelText: 'Video title *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: () async {
                      final d = await showDatePicker(context: dc, initialDate: due ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
                      if (d != null) setS(() => due = d);
                    },
                    child: InputDecorator(decoration: const InputDecoration(labelText: 'Expected delivery', suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)), child: Text(due == null ? '—' : dateText(due!.toIso8601String()))),
                  ),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  try {
                    await _api.post('/videos', {'project_id': projectId, 'title': title.text.trim(), 'expected_delivery_date': due == null ? null : ymd(due!)});
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Create'),
              ),
            ],
          ),
        );
      },
    );
    title.dispose();
    if (saved == true) _applyFilters();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canMove = auth.can('videos', 'edit');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PageHeader(
            title: 'Videos',
            subtitle: canMove ? 'Drag a card to another column, or use its menu, to update the stage.' : 'Production status of every video.',
            actions: [
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: true, icon: Icon(Icons.view_kanban_outlined), label: Text('Board')), ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined), label: Text('List'))],
                selected: {_board},
                onSelectionChanged: (s) => setState(() => _board = s.first),
              ),
              if (auth.can('videos', 'create')) FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New video')),
            ],
          ),
          Wrap(spacing: 12, runSpacing: 12, children: [
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String?>(
                key: ValueKey('client-$_clientId-${_clients.length}'),
                initialValue: _clients.any((c) => c['id'] == _clientId) ? _clientId : null,
                decoration: const InputDecoration(labelText: 'Client'),
                items: [const DropdownMenuItem(value: null, child: Text('All clients')), for (final c in _clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String, overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  _clientId = v;
                  _applyFilters();
                },
              ),
            ),
            SizedBox(
              width: 260,
              child: DropdownButtonFormField<String?>(
                key: ValueKey('project-$_projectId-${_projects.length}'),
                initialValue: _projects.any((p) => p['id'] == _projectId) ? _projectId : null,
                decoration: const InputDecoration(labelText: 'Project'),
                items: [const DropdownMenuItem(value: null, child: Text('All projects')), for (final p in _projects) DropdownMenuItem(value: p['id'] as String, child: Text(p['name'] as String, overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  _projectId = v;
                  _applyFilters();
                },
              ),
            ),
          ]),
          const SizedBox(height: 16),
        ]),
      ),
      Expanded(child: _board ? _boardView(canMove) : _listView()),
    ]);
  }

  Widget _boardView(bool canMove) {
    if (_loading && _videos.isEmpty) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _loadBoard);
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final stage in videoStages)
            _Column(
              stage: stage,
              videos: _videos.where((v) => v['stage'] == stage).toList(),
              canMove: canMove,
              onDrop: _move,
              onOpen: (v) => context.go('/videos/${v['id']}'),
            ),
        ]),
      ),
    );
  }

  Widget _listView() => ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
        PagedTable(
          controller: _list!,
          emptyMessage: 'No videos yet',
          onRowTap: (r) => context.go('/videos/${r['id']}'),
          filters: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Stage'),
                items: [const DropdownMenuItem(value: null, child: Text('All stages')), for (final s in videoStages) DropdownMenuItem(value: s, child: Text(stageLabel(s)))],
                onChanged: (v) => _list!.setFilter('stage', v),
              ),
            ),
          ],
          columns: [
            TableColumn('Video', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${(r['project'] as Map?)?['name'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
                ])),
            TableColumn('Stage', (r) => _StageChip(r['stage'] as String)),
            TableColumn('Cameraman', (r) => Text(assignee(r, 'cameraman') ?? '—')),
            TableColumn('Editor', (r) => Text(assignee(r, 'editor') ?? '—')),
            TableColumn('Due', (r) => Text(dateText(r['expected_delivery_date']), style: TextStyle(color: isOverdue(r) ? const Color(0xFFD32F2F) : null, fontWeight: isOverdue(r) ? FontWeight.w700 : null))),
          ],
          mobileTitle: (r) => Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
          mobileSubtitle: (r) => Text('${stageLabel(r['stage'] as String)} · ${(r['client'] as Map?)?['business_name'] ?? ''}'),
          rowActions: (r) => const Icon(Icons.chevron_right),
        ),
      ]);
}

class _StageChip extends StatelessWidget {
  const _StageChip(this.stage);
  final String stage;
  @override
  Widget build(BuildContext context) {
    final c = stageColor(stage);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(stageLabel(stage), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c, fontWeight: FontWeight.w700)),
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({required this.stage, required this.videos, required this.canMove, required this.onDrop, required this.onOpen});
  final String stage;
  final List<Map<String, dynamic>> videos;
  final bool canMove;
  final Future<void> Function(Map<String, dynamic> video, String stage) onDrop;
  final void Function(Map<String, dynamic> video) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final color = stageColor(stage);
    return DragTarget<Map<String, dynamic>>(
      onWillAcceptWithDetails: (d) => canMove && d.data['stage'] != stage,
      onAcceptWithDetails: (d) => onDrop(d.data, stage),
      builder: (context, candidates, _) => Container(
        width: 280,
        margin: const EdgeInsets.only(right: 14),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: candidates.isNotEmpty ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: candidates.isNotEmpty ? t.colorScheme.primary : t.colorScheme.outline),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(stageLabel(stage), style: t.textTheme.titleSmall, overflow: TextOverflow.ellipsis)),
              Text('${videos.length}', style: t.textTheme.labelMedium),
            ]),
          ),
          if (videos.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Center(child: Text('Empty', style: t.textTheme.bodySmall))),
          for (final v in videos)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: canMove
                  ? Draggable<Map<String, dynamic>>(
                      data: v,
                      feedback: Material(color: Colors.transparent, child: SizedBox(width: 260, child: Opacity(opacity: 0.9, child: _Card(video: v, onOpen: () {}, onMove: (_) {})))),
                      childWhenDragging: Opacity(opacity: 0.35, child: _Card(video: v, onOpen: () {}, onMove: (_) {})),
                      child: _Card(video: v, onOpen: () => onOpen(v), onMove: (s) => onDrop(v, s)),
                    )
                  : _Card(video: v, onOpen: () => onOpen(v), onMove: null),
            ),
        ]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.video, required this.onOpen, required this.onMove});
  final Map<String, dynamic> video;
  final VoidCallback onOpen;
  final void Function(String stage)? onMove;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final overdue = isOverdue(video);
    final editor = assignee(video, 'editor');
    final cam = assignee(video, 'cameraman');
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(video['title'] as String, style: t.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (onMove != null)
            PopupMenuButton<String>(
              tooltip: 'Move to…',
              icon: const Icon(Icons.more_vert, size: 18),
              padding: EdgeInsets.zero,
              onSelected: onMove,
              itemBuilder: (_) => [for (final s in videoStages) if (s != video['stage']) PopupMenuItem(value: s, child: Text(stageLabel(s)))],
            ),
        ]),
        const SizedBox(height: 2),
        Text('${(video['client'] as Map?)?['business_name'] ?? ''}', style: t.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 8),
        if (cam != null) _line(context, Icons.videocam_outlined, cam),
        if (editor != null) _line(context, Icons.edit_outlined, editor),
        Row(children: [
          if (video['expected_delivery_date'] != null) ...[
            Icon(Icons.event_outlined, size: 14, color: overdue ? const Color(0xFFD32F2F) : t.colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(dateText(video['expected_delivery_date']), style: t.textTheme.labelSmall?.copyWith(color: overdue ? const Color(0xFFD32F2F) : null, fontWeight: overdue ? FontWeight.w700 : null)),
          ],
          const Spacer(),
          if ((video['revision_count'] as int? ?? 0) > 0) Text('${video['revision_count']} rev', style: t.textTheme.labelSmall),
        ]),
      ]),
    );
  }

  Widget _line(BuildContext context, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(children: [
          Icon(icon, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      );
}
