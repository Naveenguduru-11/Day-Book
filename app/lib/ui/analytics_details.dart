import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_controller.dart';
import 'screens.dart';
import 'shared.dart';

/// Open the recorded expenses behind an analytics item. Date bounds are
/// inclusive, matching the server's analytics contract.
Future<void> showAnalyticsExpenses(
  BuildContext context,
  AppController app, {
  required String title,
  required String from,
  required String to,
  Map<String, dynamic> filter = const {},
}) {
  final exceededIds = <dynamic>{};
  if (filter['exceededPlan'] == true) {
    for (final t in app.records('tasks')) {
      if (t['scheduledDate'] != null &&
          '${t['scheduledDate']}'.compareTo(from) >= 0 &&
          '${t['scheduledDate']}'.compareTo(to) <= 0 &&
          t['taskStatus'] == 'completed' &&
          (t['expenseStatus'] == 'recorded' ||
              t['expenseStatus'] == 'no_expense') &&
          t['plannedAmountMinor'] != null &&
          actual(app, t) > amount(t['plannedAmountMinor'])) {
        exceededIds.add(t['id']);
      }
    }
  }
  final entries =
      app.records('expenses').where((e) {
          final date = '${e['expenseDate'] ?? ''}';
          if (date.compareTo(from) < 0 || date.compareTo(to) > 0) return false;
          if (filter.containsKey('categoryId') &&
              e['categoryId'] != filter['categoryId'])
            return false;
          if (filter.containsKey('taskId') && e['taskId'] != filter['taskId'])
            return false;
          if (filter['taskRelated'] == true && e['taskId'] == null)
            return false;
          if (filter['independent'] == true && e['taskId'] != null)
            return false;
          if (filter.containsKey('classification') &&
              (e['expenseClassification'] ?? 'unclassified') !=
                  filter['classification'])
            return false;
          if (filter['exceededPlan'] == true &&
              !exceededIds.contains(e['taskId']))
            return false;
          if (filter['search'] != null &&
              !'${e['title']}'.toLowerCase().contains(
                '${filter['search']}'.toLowerCase(),
              ))
            return false;
          if (filter['time'] != null) {
            final time = e['expenseTime']?.toString();
            final hour =
                time == null ? null : int.tryParse(time.split(':').first);
            final bucket =
                hour == null
                    ? 'Time not recorded'
                    : hour < 12
                    ? 'Morning'
                    : hour < 17
                    ? 'Afternoon'
                    : 'Evening';
            if (bucket != filter['time']) return false;
          }
          return true;
        }).toList()
        ..sort(
          (a, b) => '${b['expenseDate']} ${b['expenseTime'] ?? ''}'.compareTo(
            '${a['expenseDate']} ${a['expenseTime'] ?? ''}',
          ),
        );
  final taskIds =
      entries.map((e) => e['taskId']).where((id) => id != null).toSet();
  final linkedTasks =
      app.records('tasks').where((t) => taskIds.contains(t['id'])).toList();
  return showForm(
    context,
    FormFrame(
      title: title,
      children: [
        Text(
          '${entries.length} recorded expenses · ${money(app, sum(entries))}',
        ),
        if (entries.isEmpty)
          const Text('No recorded expenses match this selection.'),
        ...entries.map(
          (entry) => TransactionRow(app: app, record: entry, showDate: true),
        ),
        if (linkedTasks.isNotEmpty) ...[
          Text('Linked tasks', style: Theme.of(context).textTheme.titleMedium),
          ...linkedTasks.map(
            (t) => Text('${t['title']} · ${t['scheduledDate']}'),
          ),
        ],
      ],
      action: OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ),
  );
}

/// Additional detail for the selected analytics date range.
class AnalyticsDetails extends StatelessWidget {
  const AnalyticsDetails({
    super.key,
    required this.app,
    required this.analytics,
  });
  final AppController app;
  final Map<String, dynamic> analytics;

  @override
  Widget build(BuildContext context) {
    final range = Map<String, dynamic>.from(analytics['range'] as Map);
    final totals = Map<String, dynamic>.from(analytics['totals'] as Map);
    final from = '${range['from']}';
    final to = '${range['to']}';
    final days = amount(range['days']);
    final daily = (analytics['daily'] as List).cast<Map>();
    final cats = (analytics['categories'] as List).cast<Map>();
    final classes = (analytics['classifications'] as List).cast<Map>();
    final times = (analytics['timeOfDay'] as List).cast<Map>();
    final plans = (analytics['plannedVsActual'] as List).cast<Map>();
    final pending = (analytics['unresolvedTasks'] as List).cast<Map>();
    final patterns = Map<String, dynamic>.from(analytics['patterns'] as Map);
    final comparison = Map<String, dynamic>.from(
      analytics['comparison'] as Map,
    );
    final projection = Map<String, dynamic>.from(
      analytics['projection'] as Map,
    );
    final frequent = (patterns['frequentPurchases'] as List).cast<Map>();
    final top = cats.isEmpty ? null : cats.first;
    final highest = patterns['highestExpense'] as Map?;
    final highestDay = patterns['highestDay'] as Map?;
    final lowestDay = patterns['lowestDay'] as Map?;
    final maxTime = times.fold<int>(
      0,
      (n, e) => amount(e['expenseMinor']) > n ? amount(e['expenseMinor']) : n,
    );
    final maxClass = classes.fold<int>(
      0,
      (n, e) => amount(e['expenseMinor']) > n ? amount(e['expenseMinor']) : n,
    );
    final maxDay = daily.fold<int>(
      0,
      (n, e) => amount(e['expenseMinor']) > n ? amount(e['expenseMinor']) : n,
    );
    void open(String title, [Map<String, dynamic> filter = const {}]) =>
        showAnalyticsExpenses(
          context,
          app,
          title: title,
          from: from,
          to: to,
          filter: filter,
        );
    final now = userNow(app);
    final thisMonth = DateTime.tryParse(from);
    final isCurrentMonth =
        thisMonth != null &&
        thisMonth.year == now.year &&
        thisMonth.month == now.month &&
        thisMonth.day == 1 &&
        to == day(DateTime(now.year, now.month + 1, 0));
    final relevantBudgets =
        (analytics['budgets'] as List)
            .cast<Map>()
            .where(
              (b) =>
                  b['startDate'] == from &&
                  b['endDate'] == to &&
                  b['period'] != 'category',
            )
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                'Selected period',
                subtitle:
                    'Recorded spending and planned task estimates for these dates.',
              ),
              ResponsiveMetrics(
                children: [
                  Metric(
                    'Planned spending',
                    money(app, amount(totals['plannedMinor'])),
                  ),
                  Metric(
                    'Highest expense',
                    highest == null
                        ? 'None'
                        : '${highest['title']} · ${money(app, amount(highest['amountMinor']))}',
                  ),
                  Metric(
                    'Top category',
                    top == null
                        ? 'None'
                        : '${top['name']} · ${money(app, amount(top['expenseMinor']))}',
                  ),
                  if (days > 1 && highestDay != null)
                    Metric(
                      'Highest spending day',
                      '${highestDay['date']} · ${money(app, amount(highestDay['expenseMinor']))}',
                    ),
                  if (days > 1 && lowestDay != null)
                    Metric(
                      'Lowest spending day',
                      '${lowestDay['date']} · ${money(app, amount(lowestDay['expenseMinor']))}',
                    ),
                  ...relevantBudgets.map(
                    (b) => Metric(
                      '${b['name']} remaining',
                      money(app, amount(b['remainingMinor'])),
                    ),
                  ),
                  ...relevantBudgets.map(
                    (b) => Metric(
                      '${b['name']} used',
                      '${b['utilizationPercent']}%',
                    ),
                  ),
                ],
              ),
              if (relevantBudgets.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('No matching budget set for this period.'),
                ),
              if (comparison['hasComparableData'] == true) ...[
                const SizedBox(height: 16),
                Text(
                  '${comparison['label']}: ${money(app, amount(comparison['expenseMinor']))} (${comparison['from']} to ${comparison['to']}). This period: ${money(app, amount(comparison['currentExpenseMinor']))}.',
                ),
              ],
              if (isCurrentMonth &&
                  projection['monthEndExpenseMinor'] != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Estimated month-end spending: ${money(app, amount(projection['monthEndExpenseMinor']))}. ${projection['explanation']}',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (days == 7) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading(
                  'Spending by day',
                  subtitle: 'Tap a day to see its recorded expenses.',
                ),
                ...daily.map(
                  (d) => _AmountBar(
                    label: DateFormat(
                      'EEE, d MMM',
                    ).format(DateTime.parse('${d['date']}')),
                    value: money(app, amount(d['expenseMinor'])),
                    fraction:
                        maxDay == 0 ? 0 : amount(d['expenseMinor']) / maxDay,
                    onTap:
                        () => showAnalyticsExpenses(
                          context,
                          app,
                          title: 'Expenses on ${d['date']}',
                          from: '${d['date']}',
                          to: '${d['date']}',
                        ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                'When you spend',
                subtitle:
                    'Morning before noon, afternoon until 5 pm, then evening. Tap a row for expenses.',
              ),
              if (amount(totals['transactionCount']) == 0)
                const Text('Record an expense to see when you spend.')
              else
                ...times.map(
                  (t) => _AmountBar(
                    label: '${t['label']}',
                    value: money(app, amount(t['expenseMinor'])),
                    fraction:
                        maxTime == 0 ? 0 : amount(t['expenseMinor']) / maxTime,
                    onTap:
                        () => open('${t['label']} expenses', {
                          'time': t['label'],
                        }),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                'Expense classifications',
                subtitle:
                    'Based on how you classified each expense. Tap a row to review it.',
              ),
              if (amount(totals['transactionCount']) == 0)
                const Text('Classified expenses will appear here.')
              else
                ...classes.map(
                  (c) => _AmountBar(
                    label: switch (c['classification']) {
                      'essential' => 'Essential',
                      'non_essential' => 'Non-essential',
                      _ => 'Unclassified',
                    },
                    value:
                        '${money(app, amount(c['expenseMinor']))} · ${c['percent']}%',
                    fraction:
                        maxClass == 0
                            ? 0
                            : amount(c['expenseMinor']) / maxClass,
                    onTap:
                        () => open('Expenses by classification', {
                          'classification': c['classification'],
                        }),
                  ),
                ),
              if (amount(totals['nonEssentialMinor']) > 0)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Non-essential spending may include opportunities to reduce future costs.',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeading(
                'Tasks and spending',
                subtitle:
                    'Planned and actual amounts compare completed tasks with a confirmed expense and an estimate. Tap a task to view its expenses.',
              ),
              ResponsiveMetrics(
                children: [
                  Metric(
                    'Task-related expenses',
                    money(app, amount(totals['taskExpenseMinor'])),
                  ),
                  Metric(
                    'Independent expenses',
                    money(app, amount(totals['independentExpenseMinor'])),
                  ),
                  Metric(
                    'Average per spending task',
                    money(app, amount(totals['averageExpensePerTaskMinor'])),
                  ),
                  Metric(
                    'Pending confirmations',
                    '${totals['pendingExpenseCount']}',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed:
                        () => open('Task-related expenses', {
                          'taskRelated': true,
                        }),
                    child: const Text('View task expenses'),
                  ),
                  TextButton(
                    onPressed:
                        () =>
                            open('Independent expenses', {'independent': true}),
                    child: const Text('View independent expenses'),
                  ),
                ],
              ),
              if (plans.isEmpty)
                const Text('No confirmed tasks with estimates in this period.')
              else
                ...plans.map(
                  (p) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${p['title']}'),
                    subtitle: Text(
                      'Planned ${money(app, amount(p['plannedMinor']))} · Actual ${money(app, amount(p['actualMinor']))}',
                    ),
                    trailing: Text(
                      amount(p['varianceMinor']) > 0
                          ? 'Over ${money(app, amount(p['varianceMinor']))}'
                          : 'Within plan',
                      style: TextStyle(
                        color: amount(p['varianceMinor']) > 0 ? red : green,
                      ),
                    ),
                    onTap: () {
                      // The server compares all expenses linked to the task, even those
                      // recorded outside its scheduled period.
                      showAnalyticsExpenses(
                        context,
                        app,
                        title: '${p['title']} expenses',
                        from: '0000-01-01',
                        to: '9999-12-31',
                        filter: {'taskId': p['taskId']},
                      );
                    },
                  ),
                ),
              if (pending.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Awaiting expense confirmation',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                ...pending.map(
                  (t) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${t['title']}'),
                    subtitle: Text(
                      '${t['scheduledDate']} · amount not yet confirmed',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (frequent.isNotEmpty || amount(patterns['weekendMinor']) > 0) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading(
                  'Spending patterns',
                  subtitle:
                      'Repeated purchases are grouped by their recorded title.',
                ),
                if (amount(patterns['weekendMinor']) > 0)
                  Text(
                    'Weekend spending: ${money(app, amount(patterns['weekendMinor']))}',
                  ),
                ...frequent
                    .take(5)
                    .map(
                      (f) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${f['title']}'),
                        subtitle: Text(
                          '${f['count']} purchases across ${f['distinctDays']} days',
                        ),
                        trailing: Text(money(app, amount(f['expenseMinor']))),
                        onTap:
                            () => open('${f['title']} purchases', {
                              'search': f['title'],
                            }),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _AmountBar extends StatelessWidget {
  const _AmountBar({
    required this.label,
    required this.value,
    required this.fraction,
    required this.onTap,
  });
  final String label;
  final String value;
  final double fraction;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: fraction.clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: Theme.of(context).dividerColor,
          ),
        ],
      ),
    ),
  );
}

