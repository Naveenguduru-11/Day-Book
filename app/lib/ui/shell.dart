import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/app_controller.dart';
import 'shared.dart';
import 'screens.dart';
import 'insights.dart';
import 'profile.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int page = 0;
  String? _date;
  static const names = ['Home', 'To-Do', 'Expenses', 'Insights', 'Profile'];
  static const icons = [
    Icons.space_dashboard_outlined,
    Icons.checklist_rounded,
    Icons.account_balance_wallet_outlined,
    Icons.bar_chart_rounded,
    Icons.person_outline_rounded,
  ];
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appProvider);
    final date = _date ??= day(userNow(app));
    final pendingTarget = app.notificationTaskId;
    if (pendingTarget != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final task =
            app
                .records('tasks')
                .where((t) => t['id'] == pendingTarget)
                .firstOrNull;
        app.clearNotificationTarget();
        if (!mounted) return;
        if (pendingTarget == 'daily_review') {
          showDailyReview(context, app, day(userNow(app)));
        } else if (task != null) {
          showTaskDetails(context, app, task);
        }
      });
    }
    final unread =
        app
            .records('notifications')
            .where(
              (n) =>
                  n['readAt'] == null &&
                  n['dismissedAt'] == null &&
                  n['resolvedAt'] == null,
            )
            .length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1000;
        return Scaffold(
          bottomNavigationBar:
              wide
                  ? null
                  : NavigationBar(
                    selectedIndex: page,
                    onDestinationSelected: (v) => setState(() => page = v),
                    destinations: [
                      for (var i = 0; i < names.length; i++)
                        NavigationDestination(
                          icon: Icon(icons[i]),
                          label: names[i],
                        ),
                    ],
                  ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide)
                  Container(
                    width: 220,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                        right: BorderSide(
                          color: Theme.of(context).dividerColor,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(28, 32, 20, 48),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                color: green,
                                size: 29,
                              ),
                              SizedBox(width: 10),
                              Text(
                                'daybook',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (var i = 0; i < names.length; i++)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
                            child: Material(
                              color:
                                  page == i
                                      ? Theme.of(context).colorScheme.primary
                                          .withValues(alpha: .09)
                                      : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              child: ListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                leading: Icon(
                                  icons[i],
                                  size: 21,
                                  color:
                                      page == i
                                          ? Theme.of(
                                            context,
                                          ).colorScheme.primary
                                          : Theme.of(
                                            context,
                                          ).textTheme.bodySmall?.color,
                                ),
                                title: Text(
                                  names[i],
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight:
                                        page == i
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                    color:
                                        page == i
                                            ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                            : null,
                                  ),
                                ),
                                onTap: () => setState(() => page = i),
                              ),
                            ),
                          ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'A little clarity, every day.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: .10),
                                    child: Text(
                                      (app.user?['name']?.toString() ?? 'Y')
                                          .characters
                                          .first
                                          .toUpperCase(),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${app.user?['name'] ?? 'Your account'}',
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 36 : 20,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          border: Border(
                            bottom: BorderSide(
                              color: Theme.of(context).dividerColor,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              wide ? names[page] : 'daybook',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: app.syncLabel,
                              onPressed:
                                  app.busy
                                      ? null
                                      : () => runAction(context, app.refresh),
                              icon: Icon(
                                app.pendingCount > 0
                                    ? Icons.cloud_upload_outlined
                                    : app.isOnline
                                    ? Icons.cloud_done_outlined
                                    : Icons.cloud_off_outlined,
                                size: 20,
                                color: app.conflictCount > 0 ? amber : null,
                              ),
                            ),
                            if (wide)
                              Padding(
                                padding: const EdgeInsets.only(right: 18),
                                child: Text(
                                  app.syncLabel,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Notifications ($unread unread)',
                              onPressed: () => showNotifications(context, app),
                              icon: Badge(
                                isLabelVisible: unread > 0,
                                label: Text('$unread'),
                                child: const Icon(
                                  Icons.notifications_none_rounded,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (app.busy) const LinearProgressIndicator(minHeight: 2),
                      if (app.error != null)
                        Material(
                          color: amber.withValues(alpha: .10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: amber,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    app.error!,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                TextButton(
                                  onPressed:
                                      () => runAction(context, app.refresh),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.all(wide ? 36 : 20),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1200),
                              child: switch (page) {
                                0 => Dashboard(
                                  app: app,
                                  date: date,
                                  onDate: (v) => setState(() => _date = v),
                                  onTasks: () => setState(() => page = 1),
                                  onProfile: () => setState(() => page = 4),
                                ),
                                1 => TasksScreen(
                                  app: app,
                                  date: date,
                                  onDate: (v) => setState(() => _date = v),
                                ),
                                2 => ExpensesScreen(
                                  app: app,
                                  date: date,
                                  onDate: (v) => setState(() => _date = v),
                                ),
                                3 => InsightsScreen(app: app),
                                _ => ProfileScreen(app: app),
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class DateNavigator extends StatelessWidget {
  final String date;
  final ValueChanged<String> onChanged;
  const DateNavigator({super.key, required this.date, required this.onChanged});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Previous day',
        constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
        padding: EdgeInsets.zero,
        onPressed:
            () => onChanged(
              day(DateTime.parse(date).subtract(const Duration(days: 1))),
            ),
        icon: const Icon(Icons.chevron_left, size: 20),
      ),
      Flexible(
        child: TextButton.icon(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () async {
            final selected = await showDatePicker(
              context: context,
              initialDate: DateTime.parse(date),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (selected != null) onChanged(day(selected));
          },
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text(
            DateFormat('EEE, d MMM').format(DateTime.parse(date)),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Next day',
        constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
        padding: EdgeInsets.zero,
        onPressed:
            () => onChanged(
              day(DateTime.parse(date).add(const Duration(days: 1))),
            ),
        icon: const Icon(Icons.chevron_right, size: 20),
      ),
    ],
  );
}
