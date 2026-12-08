import 'dart:async';
import 'package:flutter/material.dart';
import '../network/api_client.dart';
import 'basics.dart';

/// Server-side paged list state: search + filters + pagination.
class PagedController extends ChangeNotifier {
  PagedController(this._api, this.path, {this.pageSize = 15}) {
    // Deferred so callers can set filters right after construction (..filters[...] = ...) before the first request.
    scheduleMicrotask(load);
  }
  final ApiClient _api;
  final String path;
  final int pageSize;

  List<Map<String, dynamic>> items = [];
  int total = 0;
  int page = 1;
  bool loading = true;
  String? error;
  String search = '';
  final Map<String, String?> filters = {};
  Timer? _debounce;
  int _seq = 0;

  int get pages => (total / pageSize).ceil().clamp(1, 1 << 30);

  Future<void> load() async {
    final seq = ++_seq;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final res = await _api.get(path, query: {'page': page, 'pageSize': pageSize, if (search.isNotEmpty) 'search': search, ...filters}) as Map<String, dynamic>;
      if (seq != _seq) return; // a newer request superseded this one
      items = (res['items'] as List).cast<Map<String, dynamic>>();
      total = res['total'] as int;
    } catch (e) {
      if (seq != _seq) return;
      error = errorText(e);
    }
    loading = false;
    notifyListeners();
  }

  void onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      search = v.trim();
      page = 1;
      load();
    });
  }

  void setFilter(String key, String? value) {
    filters[key] = value;
    page = 1;
    load();
  }

  void goTo(int p) {
    page = p.clamp(1, pages);
    load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class TableColumn {
  const TableColumn(this.label, this.cell, {this.flex = 1});
  final String label;
  final Widget Function(Map<String, dynamic> row) cell;
  final double flex;
}

/// Responsive table: a real table on wide screens, stacked cards on phones.
class PagedTable extends StatelessWidget {
  const PagedTable({super.key, required this.controller, required this.columns, required this.mobileTitle, this.mobileSubtitle, this.onRowTap, this.rowActions, this.filters = const [], this.emptyMessage = 'Nothing here yet', this.showSearch = true});
  final PagedController controller;
  final List<TableColumn> columns;
  final Widget Function(Map<String, dynamic> row) mobileTitle;
  final Widget Function(Map<String, dynamic> row)? mobileSubtitle;
  final void Function(Map<String, dynamic> row)? onRowTap;
  final Widget Function(Map<String, dynamic> row)? rowActions;
  final List<Widget> filters;
  final String emptyMessage;
  final bool showSearch;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 900;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (showSearch || filters.isNotEmpty) ...[
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (showSearch)
                SizedBox(
                  width: 300,
                  child: TextField(
                    onChanged: controller.onSearch,
                    decoration: const InputDecoration(hintText: 'Search…', prefixIcon: Icon(Icons.search)),
                  ),
                ),
              ...filters,
            ]),
            const SizedBox(height: 16),
          ],
          AppCard(
            padding: EdgeInsets.zero,
            child: controller.error != null
                ? ErrorView(message: controller.error!, onRetry: controller.load)
                : controller.loading && controller.items.isEmpty
                    ? const LoadingView()
                    : controller.items.isEmpty
                        ? EmptyView(message: emptyMessage)
                        : Column(children: [
                            if (controller.loading) const LinearProgressIndicator(minHeight: 2),
                            wide ? _table(context) : _cards(context),
                            _pager(context),
                          ]),
          ),
        ]);
      },
    );
  }

  Widget _table(BuildContext context) {
    final t = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 340),
        child: DataTable(
          showCheckboxColumn: false,
          columns: [for (final c in columns) DataColumn(label: Text(c.label)), if (rowActions != null) const DataColumn(label: Text(''))],
          rows: [
            for (final row in controller.items)
              DataRow(
                onSelectChanged: onRowTap == null ? null : (_) => onRowTap!(row),
                cells: [for (final c in columns) DataCell(c.cell(row)), if (rowActions != null) DataCell(rowActions!(row))],
              ),
          ],
          dividerThickness: 1,
          headingRowHeight: 48,
          dataTextStyle: t.textTheme.bodyMedium,
        ),
      ),
    );
  }

  Widget _cards(BuildContext context) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: controller.items.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) {
        final row = controller.items[i];
        return ListTile(
          onTap: onRowTap == null ? null : () => onRowTap!(row),
          title: mobileTitle(row),
          subtitle: mobileSubtitle?.call(row),
          trailing: rowActions?.call(row),
        );
      },
    );
  }

  Widget _pager(BuildContext context) {
    final c = controller;
    final from = (c.page - 1) * c.pageSize + 1;
    final to = (c.page * c.pageSize).clamp(0, c.total);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Expanded(child: Text('$from–$to of ${c.total}', style: Theme.of(context).textTheme.bodySmall)),
        IconButton(onPressed: c.page > 1 ? () => c.goTo(c.page - 1) : null, icon: const Icon(Icons.chevron_left), tooltip: 'Previous page'),
        Text('${c.page} / ${c.pages}'),
        IconButton(onPressed: c.page < c.pages ? () => c.goTo(c.page + 1) : null, icon: const Icon(Icons.chevron_right), tooltip: 'Next page'),
      ]),
    );
  }
}
