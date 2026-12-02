import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../calendar/calendar_screen.dart';
import '../feed/feed_screen.dart';
import '../my_club/my_club_screen.dart';
import '../my_events/my_events_screen.dart';
import '../notifications/alerts_screen.dart';
import '../settings/settings_screen.dart';
import '../super_admin/organizers_screen.dart';
import '../super_admin/overview_screen.dart';
import '../../state/notifications_state.dart';
import 'role_shell.dart';

/// B5 / CR-03.1.1 – User: Feed | Calendar | My Events | Alerts | Settings
class UserShell extends StatelessWidget {
  const UserShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(tabs: [
        ShellTab(
          label: 'Feed',
          icon: LucideIcons.rows2,
          selectedIcon: LucideIcons.rows2,
          builder: (_) => const FeedScreen(),
        ),
        ShellTab(
          label: 'Calendar',
          icon: LucideIcons.calendar,
          selectedIcon: LucideIcons.calendar,
          builder: (_) => const CalendarScreen(),
        ),
        ShellTab(
          label: 'My Events',
          icon: LucideIcons.star,
          selectedIcon: LucideIcons.star,
          builder: (c) => MyEventsScreen(onExplore: () => RoleShell.select(c, 0)),
        ),
        ShellTab(
          label: 'Alerts',
          icon: LucideIcons.bell,
          selectedIcon: LucideIcons.bell,
          builder: (_) => const AlertsScreen(),
          badge: unreadCountProvider,
        ),
        ShellTab(
          label: 'Settings',
          icon: LucideIcons.settings,
          selectedIcon: LucideIcons.settings,
          builder: (_) => const SettingsScreen(),
        ),
      ]);
}

/// B6 – Admin: Feed | Calendar | My Club | Alerts | Settings
class AdminShell extends StatelessWidget {
  const AdminShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(tabs: [
        ShellTab(
          label: 'Feed',
          icon: LucideIcons.rows2,
          selectedIcon: LucideIcons.rows2,
          builder: (_) => const FeedScreen(),
        ),
        ShellTab(
          label: 'Calendar',
          icon: LucideIcons.calendar,
          selectedIcon: LucideIcons.calendar,
          builder: (_) => const CalendarScreen(),
        ),
        ShellTab(
          label: 'My Club',
          icon: LucideIcons.users,
          selectedIcon: LucideIcons.users,
          builder: (_) => const MyClubScreen(),
        ),
        ShellTab(
          label: 'Alerts',
          icon: LucideIcons.bell,
          selectedIcon: LucideIcons.bell,
          builder: (_) => const AlertsScreen(),
          badge: unreadCountProvider,
        ),
        ShellTab(
          label: 'Settings',
          icon: LucideIcons.settings,
          selectedIcon: LucideIcons.settings,
          builder: (_) => const SettingsScreen(),
        ),
      ]);
}

/// B7 – Super Admin: Overview | Events | Organizers | Alerts | Settings
class SuperShell extends StatelessWidget {
  const SuperShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(tabs: [
        ShellTab(
          label: 'Overview',
          icon: LucideIcons.layoutDashboard,
          selectedIcon: LucideIcons.layoutDashboard,
          builder: (_) => const OverviewScreen(),
        ),
        ShellTab(
          label: 'Events',
          icon: LucideIcons.calendarDays,
          selectedIcon: LucideIcons.calendarDays,
          builder: (_) => const FeedScreen(manage: true),
        ),
        ShellTab(
          label: 'Organizers',
          icon: LucideIcons.network,
          selectedIcon: LucideIcons.network,
          builder: (_) => const OrganizersScreen(),
        ),
        ShellTab(
          label: 'Alerts',
          icon: LucideIcons.bell,
          selectedIcon: LucideIcons.bell,
          builder: (_) => const AlertsScreen(),
          badge: unreadCountProvider,
        ),
        ShellTab(
          label: 'Settings',
          icon: LucideIcons.settings,
          selectedIcon: LucideIcons.settings,
          builder: (_) => const SettingsScreen(),
        ),
      ]);
}
