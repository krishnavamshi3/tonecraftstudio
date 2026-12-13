import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/presentation/auth_providers.dart';
import 'breakpoints.dart';

/// Home of the signed-in app. Kept here (not imported from the dashboard
/// feature) so the design system has no dependency on feature code.
const dashboardPath = '/projects';
const globalCharactersPath = '/vault';
const globalLocationsPath = '/locations';
const profilePath = '/profile';
const usagePath = '/usage';

/// Back button for pushed (non-top-level) pages. Pops when there is history,
/// otherwise falls back to the dashboard so the user is never stranded
/// (e.g. after a browser refresh on a deep link).
class BackOrDashboardButton extends StatelessWidget {
  const BackOrDashboardButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Back',
      icon: const BackButtonIcon(),
      onPressed: () =>
          context.canPop() ? context.pop() : context.go(dashboardPath),
    );
  }
}

/// Dashboard shortcut for the app bar of pushed pages.
class DashboardAction extends StatelessWidget {
  const DashboardAction({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Dashboard',
      icon: const Icon(Icons.space_dashboard_outlined),
      onPressed: () => context.go(dashboardPath),
    );
  }
}

/// Scaffold for top-level destinations. The navigation drawer is permanent on
/// wide screens (web / tablet landscape) and a modal drawer otherwise.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.currentPath,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });

  final String title;
  final String currentPath;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    final permanent = Breakpoints.of(context) == FormFactor.expanded;
    final drawer = AppDrawer(currentPath: currentPath, permanent: permanent);

    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      drawer: permanent ? null : drawer,
      floatingActionButton: floatingActionButton,
      body: permanent
          ? Row(
              children: [
                drawer,
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
    );
  }
}

class AppDrawer extends ConsumerWidget {
  const AppDrawer({
    super.key,
    required this.currentPath,
    required this.permanent,
  });

  final String currentPath;
  final bool permanent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;

    void go(String path) {
      if (!permanent) Navigator.of(context).pop(); // close the modal drawer
      if (path != currentPath) context.go(path);
    }

    final content = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          _DrawerItem(
            icon: Icons.space_dashboard_outlined,
            selectedIcon: Icons.space_dashboard,
            label: 'Dashboard',
            selected: currentPath == dashboardPath,
            onTap: () => go(dashboardPath),
          ),
          _DrawerItem(
            icon: Icons.groups_2_outlined,
            selectedIcon: Icons.groups_2,
            label: 'Global Characters',
            selected: currentPath == globalCharactersPath,
            onTap: () => go(globalCharactersPath),
          ),
          _DrawerItem(
            icon: Icons.landscape_outlined,
            selectedIcon: Icons.landscape,
            label: 'Global Locations',
            selected: currentPath == globalLocationsPath,
            onTap: () => go(globalLocationsPath),
          ),
          _DrawerItem(
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long,
            label: 'Usage & Credits',
            selected: currentPath == usagePath,
            onTap: () => go(usagePath),
          ),
          _DrawerItem(
            icon: Icons.person_outline,
            selectedIcon: Icons.person,
            label: 'Profile',
            selected: currentPath == profilePath,
            onTap: () => go(profilePath),
          ),
          const Spacer(),
          if (user != null) ...[
            const Divider(height: 1),
            ListTile(
              leading: CircleAvatar(
                backgroundImage: user.photoUrl != null
                    ? NetworkImage(user.photoUrl!)
                    : null,
                child: user.photoUrl == null
                    ? Text(_initial(user.displayName, user.email))
                    : null,
              ),
              title: Text(
                user.displayName?.isNotEmpty == true
                    ? user.displayName!
                    : user.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                user.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => go(profilePath),
            ),
          ],
        ],
      ),
    );

    return permanent
        ? SizedBox(width: 280, child: Material(child: content))
        : Drawer(child: content);
  }

  static String _initial(String? name, String email) {
    final s = (name?.isNotEmpty == true ? name! : email).trim();
    return s.isEmpty ? '?' : s[0].toUpperCase();
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: ListTile(
        selected: selected,
        selectedTileColor: scheme.secondaryContainer,
        selectedColor: scheme.onSecondaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        leading: Icon(selected ? selectedIcon : icon),
        title: Text(label),
        onTap: onTap,
      ),
    );
  }
}
