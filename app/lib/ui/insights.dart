import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

import '../data/app_controller.dart';
import 'shared.dart';
import 'forms.dart';
import 'screens.dart';
import 'analytics_details.dart';

class InsightsScreen extends StatefulWidget {
  final AppController app;
  const InsightsScreen({super.key, required this.app});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  String range = 'This month';
  String planPeriod = 'monthly';
  bool planExpanded = false;
  final Set<String> dismissedRecommendations = {};
  DateTimeRange? custom;
  Future<List<dynamic>>? data;
  AppController get app => widget.app;
  late String _snapshotKey;
  String _key() => jsonEncode([
    app.preferences,
    for (final collection in [
      'tasks',
      'expenses',
      'income',
      'categories',
      'budgets',
      'savingsGoals',
      'savingsContributions',
    ])
      app.records(collection),
  ]);
  void _onAppChanged() {
    if (!mounted || app.busy) return;
    final next = _key();
    if (next != _snapshotKey) {
      _snapshotKey = next;
      reload();
    }
  }

  @override
  void initState() {
    super.initState();
    _snapshotKey = _key();
    app.addListener(_onAppChanged);
    load();
  }

  @override
  void dispose() {
    app.removeListener(_onAppChanged);
    super.dispose();
  }

  DateTimeRange bounds() {
    final now = userNow(app);
    final today = DateTime(now.year, now.month, now.day);
    final week = today.subtract(Duration(days: today.weekday - 1));
    final month = DateTime(today.year, today.month);
    switch (range) {
      case 'Today':
        return DateTimeRange(start: today, end: today);
      case 'Yesterday':
        final d = today.subtract(const Duration(days: 1));
        return DateTimeRange(start: d, end: d);
      case 'This week':
        return DateTimeRange(
          start: week,
          end: week.add(const Duration(days: 6)),
        );
      case 'Last week':
        return DateTimeRange(
          start: week.subtract(const Duration(days: 7)),
          end: week.subtract(const Duration(days: 1)),
        );
      case 'Last month':
        return DateTimeRange(
          start: DateTime(today.year, today.month - 1),
          end: month.subtract(const Duration(days: 1)),
        );
      case 'This year':
        return DateTimeRange(
          start: DateTime(today.year),
          end: DateTime(today.year, 12, 31),
        );
      case 'Custom':
        if (custom != null) return custom!;
    }
    return DateTimeRange(
      start: month,
      end: DateTime(today.year, today.month + 1, 0),
    );
  }

  void load() {
    final b = bounds();
    data = Future.wait([
      app.getRemote('/analytics?from=${day(b.start)}&to=${day(b.end)}'),
      app.getRemote('/recommendations'),
      app.getRemote('/plans?period=$planPeriod'),
    ]);
  }

  void reload() => setState(load);
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading(
          'Insights',
          subtitle: 'A clear view of your recorded spending.',
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: DropdownButtonFormField<String>(
            initialValue: range,
            decoration: const InputDecoration(labelText: 'Time period'),
            items:
                const [
                      'Today',
                      'Yesterday',
                      'This week',
                      'Last week',
                      'This month',
                      'Last month',
                      'This year',
                      'Custom',
                    ]
                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                    .toList(),
            onChanged: (v) async {
              if (v == null) return;
              if (v == 'Custom') {
                final selected = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDateRange: custom,
                );
                if (selected == null || !mounted) return;
                custom = selected;
              }
              setState(() {
                range = v;
                load();
              });
            },
          ),
        ),
        const SizedBox(height: 22),
        FutureBuilder<List<dynamic>>(
          future: data,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done)
              return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError)
              return Panel(
                child: Column(
                  children: [
                    const Text('Insights need a connection to update.'),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: reload,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              );
            final analytics = Map<String, dynamic>.from(
              snapshot.data![0] as Map,
            );
            final rec = Map<String, dynamic>.from(snapshot.data![1] as Map);
            final plan = Map<String, dynamic>.from(snapshot.data![2] as Map);
            final totals = Map<String, dynamic>.from(
              analytics['totals'] as Map,
            );
            final daily = (analytics['daily'] as List).cast<Map>();
            final cats = (analytics['categories'] as List).cast<Map>();
            final insights = (analytics['insights'] as List).cast<Map>();
            final budgets = (analytics['budgets'] as List).cast<Map>();
            final goals = (analytics['savingsGoals'] as List).cast<Map>();
            final b = bounds();
            final peak = daily.fold<int>(
              0,
              (n, e) =>
                  amount(e['expenseMinor']) > n ? amount(e['expenseMinor']) : n,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${day(b.start)} to ${day(b.end)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (amount(totals['pendingExpenseCount']) > 0)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Some expenses are still pending. Recorded totals may be incomplete.',
                      style: TextStyle(color: amber),
                    ),
                  ),
                Panel(
                  child: ResponsiveMetrics(
                    children: [
                      Metric(
                        'Expenses',
                        money(app, amount(totals['expenseMinor'])),
                      ),
                      Metric(
                        'Income',
                        money(app, amount(totals['incomeMinor'])),
                      ),
                      Metric(
                        'Daily average',
                        money(app, amount(totals['averageDailyMinor'])),
                      ),
                      Metric('Transactions', '${totals['transactionCount']}'),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeading('What stands out'),
                      if (insights.isEmpty)
                        const Text(
                          'Add more records to see patterns in your spending.',
                        )
                      else
                        ...insights.map(
                          (i) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${i['title']}'),
                            subtitle: Text('${i['body']}'),
                            onTap: () {
                              final filter = Map<String, dynamic>.from(
                                i['filter'] as Map? ?? {},
                              );
                              if (filter['pending'] == true) {
                                showNotifications(context, app);
                              } else {
                                showAnalyticsExpenses(
                                  context,
                                  app,
                                  title: '${i['title']}',
                                  from: day(b.start),
                                  to: day(b.end),
                                  filter: filter,
                                );
                              }
                            },
                            trailing:
                                i['amountMinor'] == null
                                    ? null
                                    : Text(
                                      money(app, amount(i['amountMinor'])),
                                    ),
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
                        'Spending over time',
                        subtitle:
                            'Tap a bar to see the amount recorded that day.',
                      ),
                      if (daily.isEmpty || peak == 0)
                        const EmptyState(
                          title: 'No spending in this period',
                          message: 'Recorded expenses will appear here.',
                        )
                      else
                        SizedBox(
                          height: 200,
                          child: BarChart(
                            BarChartData(
                              maxY: peak.toDouble() * 1.2,
                              barTouchData: BarTouchData(
                                touchTooltipData: BarTouchTooltipData(
                                  getTooltipItem:
                                      (
                                        group,
                                        groupIndex,
                                        rod,
                                        rodIndex,
                                      ) => BarTooltipItem(
                                        '${daily[group.x]['date']}\n${money(app, rod.toY)}',
                                        const TextStyle(color: Colors.white),
                                      ),
                                ),
                              ),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(),
                                rightTitles: const AxisTitles(),
                                leftTitles: const AxisTitles(),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (v, meta) {
                                      final i = v.toInt();
                                      if (i < 0 ||
                                          i >= daily.length ||
                                          (daily.length > 8 &&
                                              i % (daily.length ~/ 6 + 1) != 0))
                                        return const SizedBox.shrink();
                                      return Text(
                                        DateFormat('d/M').format(
                                          DateTime.parse('${daily[i]['date']}'),
                                        ),
                                        style: const TextStyle(fontSize: 9),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: false),
                              barGroups: [
                                for (var i = 0; i < daily.length; i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY:
                                            amount(
                                              daily[i]['expenseMinor'],
                                            ).toDouble(),
                                        color: green,
                                        width: daily.length > 31 ? 3 : 10,
                                      ),
                                    ],
                                  ),
                              ],
                            ),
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
                        'By category',
                        subtitle: 'Share of recorded spending in this period.',
                      ),
                      if (cats.isEmpty)
                        const Text('No expenses recorded in this period.')
                      else
                        ...cats.map(
                          (c) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${c['name']}'),
                            subtitle: Text('${c['percent']}% of spending'),
                            trailing: Text(
                              money(app, amount(c['expenseMinor'])),
                            ),
                            onTap: () {
                              final entries =
                                  app
                                      .records('expenses')
                                      .where(
                                        (e) =>
                                            e['categoryId'] ==
                                                c['categoryId'] &&
                                            '${e['expenseDate']}'.compareTo(
                                                  day(b.start),
                                                ) >=
                                                0 &&
                                            '${e['expenseDate']}'.compareTo(
                                                  day(b.end),
                                                ) <=
                                                0,
                                      )
                                      .toList();
                              showForm(
                                context,
                                FormFrame(
                                  title: '${c['name']} expenses',
                                  children:
                                      entries
                                          .map(
                                            (e) => TransactionRow(
                                              app: app,
                                              record: e,
                                              showDate: true,
                                            ),
                                          )
                                          .toList(),
                                  action: OutlinedButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('Done'),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                      title: const Text('More analysis'),
                      subtitle: const Text(
                        'Patterns, task spending and comparisons',
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      children: [
                        AnalyticsDetails(app: app, analytics: analytics),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                      title: const Text('Suggestions'),
                      subtitle: const Text('Ideas to help you save'),
                      childrenPadding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                      children: [
                        const Text(
                          'Potential savings are estimates, not money already saved.',
                        ),
                        Text('${rec['explanation']}'),
                        ...(rec['items'] as List)
                            .cast<Map>()
                            .where(
                              (i) =>
                                  !dismissedRecommendations.contains(
                                    '${i['id']}',
                                  ),
                            )
                            .map(
                              (i) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${i['title']}'),
                                subtitle: Text(
                                  '${i['observed']}\n${i['why']} ${i['action']}',
                                ),
                                trailing: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (amount(i['estimatedSavingsMinor']) > 0)
                                      Text(
                                        '${money(app, amount(i['estimatedSavingsMinor']))} est.',
                                      ),
                                    IconButton(
                                      tooltip: 'Dismiss suggestion',
                                      onPressed:
                                          () => setState(
                                            () => dismissedRecommendations.add(
                                              '${i['id']}',
                                            ),
                                          ),
                                      icon: const Icon(Icons.close, size: 18),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeading(
                        'Budgets',
                        action: TextButton(
                          onPressed: () => editRecord(context, app, 'budget'),
                          child: const Text('Add budget'),
                        ),
                      ),
                      if (budgets.isEmpty)
                        const Text('No budgets overlap this period.')
                      else
                        ...budgets.map((b) {
                          final pct = (amount(b['utilizationPercent']) / 100)
                              .clamp(0.0, 1.0);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${b['name']} · ${money(app, amount(b['spentMinor']))} / ${money(app, amount(b['amountMinor']))}',
                            ),
                            subtitle: LinearProgressIndicator(
                              value: pct,
                              color:
                                  amount(b['spentMinor']) >
                                          amount(b['amountMinor'])
                                      ? red
                                      : green,
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) {
                                final row =
                                    app
                                        .records('budgets')
                                        .where((r) => r['id'] == b['id'])
                                        .firstOrNull;
                                if (row != null) {
                                  if (v == 'edit')
                                    editRecord(
                                      context,
                                      app,
                                      'budget',
                                      record: row,
                                    );
                                  else
                                    deleteRecord(context, app, 'budget', row);
                                }
                              },
                              itemBuilder:
                                  (_) => const [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Edit'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Delete'),
                                    ),
                                  ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeading(
                        'Savings goals',
                        action: TextButton(
                          onPressed: () => editRecord(context, app, 'goal'),
                          child: const Text('Add goal'),
                        ),
                      ),
                      if (goals.isEmpty)
                        const Text(
                          'Create a goal to track money you actually set aside.',
                        )
                      else
                        ...goals.map((g) {
                          final row =
                              app
                                  .records('savingsGoals')
                                  .where((r) => r['id'] == g['id'])
                                  .firstOrNull;
                          return Column(
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${g['name']}'),
                                subtitle: Text(
                                  '${money(app, amount(g['netSavingsMinor']))} of ${money(app, amount(g['targetAmountMinor']))}',
                                ),
                                trailing: PopupMenuButton<String>(
                                  onSelected: (v) {
                                    if (row == null) return;
                                    if (v == 'history')
                                      showSavingsHistory(
                                        context,
                                        app,
                                        '${g['id']}',
                                        '${g['name']}',
                                      );
                                    if (v == 'add')
                                      editRecord(
                                        context,
                                        app,
                                        'contribution',
                                        goalId: '${g['id']}',
                                      );
                                    if (v == 'edit')
                                      editRecord(
                                        context,
                                        app,
                                        'goal',
                                        record: row,
                                      );
                                    if (v == 'delete')
                                      deleteRecord(context, app, 'goal', row);
                                  },
                                  itemBuilder:
                                      (_) => const [
                                        PopupMenuItem(
                                          value: 'history',
                                          child: Text('View savings history'),
                                        ),
                                        PopupMenuItem(
                                          value: 'add',
                                          child: Text(
                                            'Add contribution or withdrawal',
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Edit goal'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete goal'),
                                        ),
                                      ],
                                ),
                              ),
                              LinearProgressIndicator(
                                value: (amount(g['progressPercent']) / 100)
                                    .clamp(0.0, 1.0),
                              ),
                            ],
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                      title: const Text('Plan ahead'),
                      subtitle: const Text(
                        'Estimate a budget for the next period',
                      ),
                      initiallyExpanded: planExpanded,
                      onExpansionChanged: (value) => planExpanded = value,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      childrenPadding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                      children: [
                        const Text(
                          'Suggestions are estimates until you choose a budget.',
                        ),
                        DropdownButton<String>(
                          value: planPeriod,
                          items: const [
                            DropdownMenuItem(
                              value: 'weekly',
                              child: Text('Next week'),
                            ),
                            DropdownMenuItem(
                              value: 'monthly',
                              child: Text('Next month'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null)
                              setState(() {
                                planPeriod = v;
                                load();
                              });
                          },
                        ),
                        Text('${plan['explanation']}'),
                        const SizedBox(height: 14),
                        ResponsiveMetrics(
                          children: [
                            Metric(
                              'Suggested spending',
                              money(
                                app,
                                amount(plan['suggestedSpendingMinor']),
                              ),
                            ),
                            Metric(
                              'Daily allowance',
                              money(app, amount(plan['suggestedDailyMinor'])),
                            ),
                            Metric(
                              'Potential savings',
                              money(app, amount(plan['potentialSavingsMinor'])),
                            ),
                            Metric(
                              'Estimated remaining',
                              money(
                                app,
                                amount(plan['estimatedRemainingMinor']),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ...(plan['warnings'] as List).map(
                          (w) => Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '$w',
                              style: const TextStyle(color: amber),
                            ),
                          ),
                        ),
                        ...(plan['categories'] as List).cast<Map>().map(
                          (c) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${c['name']} · ${money(app, amount(c['suggestedMinor']))}',
                            ),
                            subtitle: Text('${c['reason']}'),
                          ),
                        ),
                        OutlinedButton(
                          onPressed:
                              () => showForm(
                                context,
                                PlanEditor(app: app, plan: plan),
                              ),
                          child: const Text('Review and adjust plan'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<void> showSavingsHistory(
  BuildContext context,
  AppController app,
  String goalId,
  String name,
) => showForm(
  context,
  AnimatedBuilder(
    animation: app,
    builder: (context, _) {
      final entries =
          app
              .records('savingsContributions')
              .where((r) => r['goalId'] == goalId)
              .toList()
            ..sort(
              (a, b) => '${b['contributionDate']}'.compareTo(
                '${a['contributionDate']}',
              ),
            );
      return FormFrame(
        title: '$name · savings history',
        children: [
          if (entries.isEmpty)
            const Text('No contributions or withdrawals recorded.')
          else
            ...entries.map(
              (e) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  e['kind'] == 'withdrawal' ? 'Withdrawal' : 'Contribution',
                ),
                subtitle: Text(
                  '${e['contributionDate']} · ${e['notes'] ?? ''}',
                ),
                trailing: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(money(app, amount(e['amountMinor']))),
                    PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'edit')
                          editRecord(
                            context,
                            app,
                            'contribution',
                            record: e,
                            goalId: goalId,
                          );
                        if (v == 'delete')
                          deleteRecord(context, app, 'contribution', e);
                      },
                      itemBuilder:
                          (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                          ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        action: OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      );
    },
  ),
);

/// A suggestion changes no budgets until the user explicitly saves it.
class PlanEditor extends StatefulWidget {
  final AppController app;
  final Map<String, dynamic> plan;
  const PlanEditor({super.key, required this.app, required this.plan});
  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  late final List<Map<String, dynamic>> categories;
  late final List<TextEditingController> amounts;
  late final List<bool> included;
  late final TextEditingController manualTotal;
  bool busy = false;
  String? error;
  bool get monthly => widget.plan['period'] == 'monthly';
  @override
  void initState() {
    super.initState();
    categories =
        (widget.plan['categories'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    amounts =
        categories
            .map(
              (c) =>
                  TextEditingController(text: moneyEdit(c['suggestedMinor'])),
            )
            .toList();
    included = List.filled(categories.length, true);
    manualTotal = TextEditingController(
      text: moneyEdit(widget.plan['suggestedSpendingMinor']),
    );
  }

  @override
  void dispose() {
    for (final c in amounts) {
      c.dispose();
    }
    manualTotal.dispose();
    super.dispose();
  }

  Future<void> _upsert(String period, String? categoryId, int value) async {
    final date = '${widget.plan['startDate']}';
    final existing =
        widget.app
            .records('budgets')
            .where(
              (b) =>
                  b['period'] == period &&
                  b['startDate'] == date &&
                  b['categoryId'] == categoryId,
            )
            .firstOrNull;
    await widget.app.submit(
      'budget.upsert',
      recordId: existing?['id'] as String?,
      baseVersion: amount(existing?['version']),
      payload: {
        'period': period,
        'categoryId': categoryId,
        'startDate': date,
        'amountMinor': value,
      },
    );
  }

  Future<void> saveCategory(int index) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = moneyInput(amounts[index].text);
      await _upsert(
        'category',
        categories[index]['categoryId'] as String,
        value,
      );
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${categories[index]['name']} budget saved.')),
        );
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> accept() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final selected = <int, int>{};
      for (var i = 0; i < categories.length; i++) {
        if (included[i]) selected[i] = moneyInput(amounts[i].text);
      }
      final total =
          categories.isEmpty
              ? moneyInput(manualTotal.text)
              : selected.values.fold<int>(0, (a, b) => a + b);
      // Save only explicitly selected categories. Each command is durable on the
      // device independently; an error does not undo earlier saved commands.
      await _upsert('${widget.plan['period']}', null, total);
      if (monthly) {
        for (final entry in selected.entries) {
          final categoryId = categories[entry.key]['categoryId'];
          if (categoryId is String && categoryId.isNotEmpty)
            await _upsert('category', categoryId, entry.value);
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(
          () =>
              error =
                  'Some budgets may already be saved. ${e.toString().replaceFirst('Exception: ', '')}',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: monthly ? 'Review next month' : 'Review next week',
    error: error,
    children: [
      Text(
        'Starting ${widget.plan['startDate']}. Adjust amounts or clear categories you do not want to accept. Existing matching budgets are updated when saved.',
      ),
      if (!monthly)
        const Text(
          'Weekly plans save a weekly total. Individual category budgets are monthly.',
          style: TextStyle(color: amber),
        ),
      if (categories.isEmpty) ...[
        const Text(
          'No previous category spending is available. Enter your own total.',
        ),
        TextField(
          controller: manualTotal,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Plan total'),
        ),
      ],
      for (var i = 0; i < categories.length; i++) ...[
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${categories[i]['name']}'),
          subtitle: Text('${categories[i]['reason']}'),
          value: included[i],
          onChanged:
              busy ? null : (v) => setState(() => included[i] = v ?? false),
        ),
        TextField(
          controller: amounts[i],
          enabled: !busy && included[i],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount for ${categories[i]['name']}',
          ),
        ),
        if (monthly &&
            categories[i]['categoryId'] is String &&
            '${categories[i]['categoryId']}'.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy || !included[i] ? null : () => saveCategory(i),
              child: Text('Save ${categories[i]['name']}'),
            ),
          ),
      ],
      const Text(
        'Excluded categories are left unchanged, including any budgets you already saved.',
      ),
    ],
    action: FilledButton(
      onPressed: busy ? null : accept,
      child: Text(busy ? 'Saving…' : 'Accept selected plan'),
    ),
  );
}
