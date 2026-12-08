import 'package:flutter/material.dart';
import '../../core/widgets/basics.dart';

const permissionActions = ['view', 'create', 'edit', 'delete', 'approve', 'export', 'assign'];

/// Module × action checkbox grid. Used for roles and (with [inherited]) for per-employee overrides.
///
/// [selected] holds "module:action" keys. When [inherited] is given (the role's grants),
/// cells show whether they come from the role, and toggling creates an override.
class PermissionMatrix extends StatelessWidget {
  const PermissionMatrix({super.key, required this.modules, required this.selected, required this.onChanged, this.inherited, this.readOnly = false});
  final List<Map<String, dynamic>> modules;
  final Set<String> selected;
  final Set<String>? inherited;
  final bool readOnly;
  final void Function(String key, bool value) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final headStyle = t.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const FixedColumnWidth(72),
        columnWidths: const {0: FixedColumnWidth(230)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(horizontalInside: BorderSide(color: t.colorScheme.outline)),
        children: [
          TableRow(decoration: BoxDecoration(color: t.colorScheme.primaryContainer), children: [
            Padding(padding: const EdgeInsets.all(12), child: Text('Module', style: headStyle)),
            for (final a in permissionActions) Center(child: Text(StatusBadge.pretty(a), style: headStyle)),
          ]),
          for (final m in modules)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text(m['name'] as String, style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
              for (final a in permissionActions) _cell('${m['key']}:$a', context),
            ]),
        ],
      ),
    );
  }

  Widget _cell(String key, BuildContext context) {
    final on = selected.contains(key);
    final fromRole = inherited?.contains(key) ?? false;
    final isOverride = inherited != null && on != fromRole;
    return Center(
      child: Tooltip(
        message: inherited == null ? '' : (isOverride ? (on ? 'Extra grant (not in role)' : 'Revoked (role grants it)') : (fromRole ? 'From role' : 'Not granted')),
        child: Checkbox(
          value: on,
          onChanged: readOnly ? null : (v) => onChanged(key, v ?? false),
          side: isOverride ? BorderSide(color: on ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F), width: 2) : null,
        ),
      ),
    );
  }
}
