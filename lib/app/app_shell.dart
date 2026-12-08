import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/auth/auth_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_provider.dart';
import '../core/utils/formatters.dart';
import '../features/notifications/notifications_screen.dart';
import 'nav_items.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final items = visibleNav(auth);
    final location = GoRouterState.of(context).uri.path;
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 1000;
    final current = items.where((n) => location.startsWith(n.route)).firstOrNull;

    final sidebar = _Sidebar(items: items, location: location, collapsed: desktop && _collapsed, auth: auth, onNavigate: () {
      if (!desktop) Navigator.of(context).maybePop();
    });

    return Scaffold(
      drawer: desktop ? null : Drawer(backgroundColor: AppColors.primaryDark, width: 280, child: sidebar),
      body: Row(children: [
        if (desktop) AnimatedContainer(duration: const Duration(milliseconds: 160), width: _collapsed ? 76 : 264, child: sidebar),
        Expanded(
          child: Column(children: [
            _TopBar(
              title: current?.label ?? '',
              leading: desktop
                  ? IconButton(icon: Icon(_collapsed ? Icons.menu : Icons.menu_open), tooltip: 'Toggle sidebar', onPressed: () => setState(() => _collapsed = !_collapsed))
                  : Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(c).openDrawer())),
            ),
            Expanded(child: widget.child),
          ]),
        ),
      ]),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.items, required this.location, required this.collapsed, required this.auth, required this.onNavigate});
  final List<NavItem> items;
  final String location;
  final bool collapsed;
  final AuthProvider auth;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      color: AppColors.primaryDark,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 20, vertical: 22),
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Text('D', style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
              if (!collapsed) ...[
                const SizedBox(width: 12),
                Expanded(child: Text('DMMS', style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1))),
              ],
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (final n in items)
                _NavTile(item: n, selected: location.startsWith(n.route), collapsed: collapsed, onTap: () {
                  context.go(n.route);
                  onNavigate();
                }),
            ]),
          ),
          Container(
            margin: const EdgeInsets.all(12),
            padding: EdgeInsets.all(collapsed ? 8 : 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              CircleAvatar(radius: 17, backgroundColor: AppColors.secondary, child: Text(initials(auth.name), style: t.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700))),
              if (!collapsed) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(auth.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(color: Colors.white)),
                    Text(auth.roleName, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(color: Colors.white70)),
                  ]),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.item, required this.selected, required this.collapsed, required this.onTap});
  final NavItem item;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final tile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: 0.08),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 14, vertical: 12),
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Icon(item.icon, size: 21, color: selected ? Colors.white : Colors.white70),
              if (!collapsed) ...[
                const SizedBox(width: 12),
                Expanded(child: Text(item.label, style: t.labelLarge?.copyWith(color: selected ? Colors.white : Colors.white70, fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
              ],
            ]),
          ),
        ),
      ),
    );
    return collapsed ? Tooltip(message: item.label, child: tile) : tile;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.leading});
  final String title;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeProvider>();
    final auth = context.watch<AuthProvider>();
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: cs.surface, border: Border(bottom: BorderSide(color: cs.outline))),
      child: Row(children: [
        leading,
        const SizedBox(width: 6),
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        if (auth.canView('notifications')) const NotificationBell(),
        IconButton(
          tooltip: theme.mode == ThemeMode.dark ? 'Light theme' : 'Dark theme',
          icon: Icon(theme.mode == ThemeMode.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
          onPressed: theme.toggle,
        ),
        PopupMenuButton<String>(
          tooltip: 'Account',
          offset: const Offset(0, 48),
          onSelected: (v) {
            if (v == 'profile') context.go('/profile');
            if (v == 'logout') auth.signOut();
          },
          itemBuilder: (_) => [
            PopupMenuItem(enabled: false, child: Text(auth.email, style: Theme.of(context).textTheme.bodySmall)),
            const PopupMenuItem(value: 'profile', child: ListTile(leading: Icon(Icons.person_outline), title: Text('My profile'), dense: true)),
            const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout), title: Text('Sign out'), dense: true)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: CircleAvatar(radius: 17, backgroundColor: cs.primary, child: Text(initials(auth.name), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.w700))),
          ),
        ),
      ]),
    );
  }
}
