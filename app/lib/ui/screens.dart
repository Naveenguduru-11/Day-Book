import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_controller.dart';
import 'shared.dart';
import 'forms.dart';
import 'shell.dart';

class Dashboard extends StatelessWidget {
  final AppController app;
  final String date;
  final ValueChanged<String> onDate;
  final VoidCallback onTasks;
  final VoidCallback onProfile;
  const Dashboard({
    super.key,
    required this.app,
    required this.date,
    required this.onDate,
    required this.onTasks,
    required this.onProfile,
  });
  @override
  Widget build(BuildContext context) {
    final tasks =
        app.records('tasks').where((r) => r['scheduledDate'] == date).toList();
    final expenses =
        app.records('expenses').where((r) => r['expenseDate'] == date).toList();
    final completed = tasks.where((r) => r['taskStatus'] == 'completed').length;
    final pending =
        app
            .records('tasks')
            .where((r) => r['expenseStatus'] == 'pending')
            .length;
    final planned = sum(
      tasks.where((r) => r['involvesExpense'] == true),
      'plannedAmountMinor',
    );
    final budget =
        app
            .records('budgets')
            .where((r) => r['period'] == 'daily' && r['startDate'] == date)
            .firstOrNull;
    final spending = sum(expenses);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 24,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hello, ${(app.user?['name'] ?? 'there').toString().split(' ').first}',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Let’s make a little room for a clearer day.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            DateNavigator(date: date, onChanged: onDate),
          ],
        ),
        const SizedBox(height: 28),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Daily spending', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text('Confirmed expenses for the selected day', style: Theme.of(context).textTheme.bodySmall),
                ])),
                TextButton(
                  onPressed: () => showForm(context, DailyBudgetEditor(app: app, date: date, budget: budget)),
                  child: Text(budget == null ? 'Set limit' : 'Edit limit'),
                ),
              ]),
              const SizedBox(height: 18),
              ResponsiveMetrics(children: [
                Metric('Used', money(app, spending), detail: 'Recorded expenses'),
                Metric('Remaining', budget == null ? 'Set a limit' : money(app, (amount(budget['amountMinor']) - spending).clamp(0, 9007199254740991)),
                  color: budget != null && spending > amount(budget['amountMinor']) ? red : null,
                  detail: budget == null ? 'Add a daily budget' : spending > amount(budget['amountMinor']) ? 'Over by ${money(app, spending - amount(budget['amountMinor']))}' : 'Of your daily limit'),
              ]),
              if (budget != null) ...[
                const SizedBox(height: 20),
                LinearProgressIndicator(
                  value: amount(budget['amountMinor']) <= 0 ? (spending > 0 ? 1 : 0) : (spending / amount(budget['amountMinor'])).clamp(0.0, 1.0),
                  minHeight: 6,
                  color: spending > amount(budget['amountMinor']) ? red : green,
                  backgroundColor: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 8),
                Text('Daily limit ${money(app, amount(budget['amountMinor']))}', style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 18),
              const Divider(),
              const SizedBox(height: 14),
              ResponsiveMetrics(children: [
                Metric('Planned', money(app, planned), detail: 'Task estimates'),
                Metric('Tasks done', '$completed / ${tasks.length}', detail: '${tasks.length - completed} still to do'),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: () => editRecord(context, app, 'task', date: date),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add task'),
            ),
            OutlinedButton.icon(
              onPressed: () => editRecord(context, app, 'expense', date: date),
              icon: const Icon(Icons.north_east, size: 18),
              label: const Text('Add expense'),
            ),
            OutlinedButton.icon(
              onPressed: () => editRecord(context, app, 'income', date: date),
              icon: const Icon(Icons.south_west, size: 18),
              label: const Text('Add income'),
            ),
          ],
        ),
        if (pending > 0)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Panel(
              color: amber.withValues(alpha: .08),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, color: amber),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '$pending expense ${pending == 1 ? 'confirmation needs' : 'confirmations need'} your attention. Your totals may be incomplete.',
                    ),
                  ),
                  TextButton(
                    onPressed: () => showNotifications(context, app),
                    child: const Text('Review'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 28),
        LayoutBuilder(
          builder: (context, c) {
            final todo = Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(
                    'Your day',
                    subtitle: DateFormat(
                      'EEEE, d MMMM',
                    ).format(DateTime.parse(date)),
                    action: TextButton(
                      onPressed: onTasks,
                      child: const Text('View all'),
                    ),
                  ),
                  if (tasks.isEmpty)
                    EmptyState(
                      icon: Icons.checklist_rounded,
                      title: 'A fresh page for your day',
                      message:
                          'Add a task and give your day a little direction.',
                      action: TextButton(
                        onPressed:
                            () => editRecord(context, app, 'task', date: date),
                        child: const Text('Create your first task'),
                      ),
                    )
                  else
                    ...tasks.take(5).map((t) => TaskRow(app: app, task: t)),
                ],
              ),
            );
            final recent = Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(
                    'Recent expenses',
                    subtitle: 'Only what you have recorded',
                    action: IconButton(
                      tooltip: 'Add expense',
                      onPressed:
                          () => editRecord(context, app, 'expense', date: date),
                      icon: const Icon(Icons.add, size: 20),
                    ),
                  ),
                  if (expenses.isEmpty)
                    const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No expenses for this day',
                      message: 'Your recorded spending will appear here.',
                    )
                  else
                    ...expenses.reversed
                        .take(5)
                        .map((e) => TransactionRow(app: app, record: e)),
                ],
              ),
            );
            return c.maxWidth >= 800
                ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: todo),
                    const SizedBox(width: 20),
                    Expanded(flex: 5, child: recent),
                  ],
                )
                : Column(children: [todo, const SizedBox(height: 20), recent]);
          },
        ),
        const SizedBox(height: 20),
        Panel(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lightbulb_outline_rounded,
                size: 21,
                color: green,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'A little perspective',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pending > 0
                          ? 'Confirm your pending expenses before comparing your spending. An accurate picture starts with complete records.'
                          : expenses.isEmpty
                          ? 'Record your expenses as you go. Your first entries will help you understand how your day adds up.'
                          : 'You’ve recorded ${expenses.length} expenses today. A quick evening review helps keep your picture complete.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => showDailyReview(context, app, date),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Review this day'),
          ),
        ),
      ],
    );
  }
}

class DailyBudgetEditor extends StatefulWidget {
  final AppController app;
  final String date;
  final RowData? budget;
  const DailyBudgetEditor({super.key, required this.app, required this.date, this.budget});
  @override
  State<DailyBudgetEditor> createState() => _DailyBudgetEditorState();
}

class _DailyBudgetEditorState extends State<DailyBudgetEditor> {
  late final TextEditingController limit;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    limit = TextEditingController(text: widget.budget == null ? '' : moneyEdit(widget.budget!['amountMinor']));
  }
  @override
  void dispose() { limit.dispose(); super.dispose(); }
  Future<void> save() async {
    int value;
    try { value = moneyInput(limit.text); } catch (_) { setState(() => error = 'Enter a valid amount with up to two decimal places.'); return; }
    setState(() { busy = true; error = null; });
    try {
      await widget.app.submit('budget.upsert', recordId: widget.budget?['id'] as String?,
        baseVersion: amount(widget.budget?['version']),
        payload: {'period': 'daily', 'startDate': widget.date, 'amountMinor': value, 'categoryId': null});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'Daily spending limit', error: error,
    children: [
      Text('For ${DateFormat('d MMM yyyy').format(DateTime.parse(widget.date))}. Remaining is the limit minus recorded expenses.'),
      TextField(controller: limit, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Daily limit', hintText: 'Enter an amount')),
    ],
    action: FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving…' : 'Save limit')),
  );
}

class TasksScreen extends StatefulWidget {
  final AppController app;
  final String date;
  final ValueChanged<String> onDate;
  const TasksScreen({
    super.key,
    required this.app,
    required this.date,
    required this.onDate,
  });
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String filter = 'day';
  String search = '';
  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final today = day(userNow(app));
    final tasks =
        app.records('tasks').where((t) {
            final d = '${t['scheduledDate']}';
            final complete = t['taskStatus'] == 'completed';
            final match = switch (filter) {
              'upcoming' => d.compareTo(today) > 0 && !complete,
              'completed' => complete,
              'overdue' => d.compareTo(today) < 0 && !complete,
              'pending' => t['expenseStatus'] == 'pending',
              _ => d == widget.date,
            };
            return match &&
                '${t['title']} ${t['description']}'.toLowerCase().contains(
                  search.toLowerCase(),
                );
          }).toList()
          ..sort(
            (a, b) => '${a['scheduledDate']} ${a['scheduledTime'] ?? ''}'
                .compareTo('${b['scheduledDate']} ${b['scheduledTime'] ?? ''}'),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(
          'A plan for your day',
          subtitle: 'Simple tasks. A clearer view of your spending.',
          action: FilledButton.icon(
            onPressed:
                () => editRecord(context, app, 'task', date: widget.date),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add task'),
          ),
        ),
        DateNavigator(date: widget.date, onChanged: widget.onDate),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              {
                    'day': 'Selected day',
                    'upcoming': 'Upcoming',
                    'completed': 'Completed',
                    'overdue': 'Overdue',
                    'pending': 'Expense pending',
                  }.entries
                  .map(
                    (e) => ChoiceChip(
                      label: Text(e.value),
                      selected: filter == e.key,
                      onSelected: (_) => setState(() => filter = e.key),
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search tasks',
            prefixIcon: Icon(Icons.search, size: 20),
          ),
          onChanged: (v) => setState(() => search = v),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                '${tasks.length} ${tasks.length == 1 ? 'task' : 'tasks'}',
                subtitle:
                    '${tasks.where((t) => t['taskStatus'] == 'completed').length} complete',
              ),
              if (tasks.isEmpty)
                const EmptyState(
                  icon: Icons.checklist_rounded,
                  title: 'Nothing on this list yet',
                  message: 'Create a task, or try another date or filter.',
                )
              else
                ...tasks.map(
                  (t) => TaskRow(app: app, task: t, showDate: filter != 'day'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class TaskRow extends StatelessWidget {
  final AppController app;
  final RowData task;
  final bool showDate;
  const TaskRow({
    super.key,
    required this.app,
    required this.task,
    this.showDate = false,
  });
  @override
  Widget build(BuildContext context) {
    final done = task['taskStatus'] == 'completed';
    final pending = task['expenseStatus'] == 'pending';
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: IconButton(
              tooltip:
                  done
                      ? pending
                          ? 'Confirm expense'
                          : 'Reopen task'
                      : 'Complete task',
              visualDensity: VisualDensity.compact,
              onPressed: () => completeTask(context, app, task),
              icon: Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                color:
                    done ? green : Theme.of(context).textTheme.bodySmall?.color,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => showTaskDetails(context, app, task),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${task['title']}',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        decoration: done ? TextDecoration.lineThrough : null,
                        color:
                            done
                                ? Theme.of(context).textTheme.bodySmall?.color
                                : null,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          [
                            if (showDate) '${task['scheduledDate']}',
                            if (task['scheduledTime'] != null)
                              '${task['scheduledTime']}',
                            category(app, task['categoryId']),
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (task['priority'] == 'high')
                          const StatusPill('High', color: red),
                        if (task['recurrence'] != 'none')
                          const Icon(Icons.repeat, size: 13),
                        if (pending)
                          const StatusPill('Expense pending', color: amber),
                      ],
                    ),
                    if (task['involvesExpense'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Text(
                          'Planned ${task['plannedAmountMinor'] == null ? '—' : money(app, amount(task['plannedAmountMinor']))}    Actual ${task['expenseStatus'] == 'pending' && actual(app, task) == 0
                              ? 'Pending'
                              : task['expenseStatus'] == 'awaiting' && actual(app, task) == 0
                              ? '—'
                              : money(app, actual(app, task))}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: pending ? amber : null),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Task actions',
            onSelected: (v) {
              if (v == 'edit') editRecord(context, app, 'task', record: task);
              if (v == 'expense')
                editRecord(
                  context,
                  app,
                  'expense',
                  taskId: task['id'],
                  date: task['scheduledDate'],
                );
              if (v == 'delete') deleteRecord(context, app, 'task', task);
            },
            itemBuilder:
                (_) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit or move task'),
                  ),
                  if (task['involvesExpense'] == true)
                    const PopupMenuItem(
                      value: 'expense',
                      child: Text('Add linked expense'),
                    ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete task'),
                  ),
                ],
          ),
        ],
      ),
    );
  }
}

Future<void> showTaskDetails(
  BuildContext context,
  AppController app,
  RowData initialTask,
) => showForm(
  context,
  AnimatedBuilder(
    animation: app,
    builder: (context, _) {
      final task =
          app
              .records('tasks')
              .where((t) => t['id'] == initialTask['id'])
              .firstOrNull ??
          initialTask;
      final entries =
          app
              .records('expenses')
              .where((e) => e['taskId'] == task['id'])
              .toList();
      return FormFrame(
        title: '${task['title']}',
        children: [
          Text(
            '${task['scheduledDate']} ${task['scheduledTime'] ?? ''} · ${category(app, task['categoryId'])}',
          ),
          if ('${task['description'] ?? ''}'.isNotEmpty)
            Text(task['description']),
          if (task['involvesExpense'] == true) ...[
            ResponsiveMetrics(
              children: [
                Metric(
                  'Planned',
                  task['plannedAmountMinor'] == null
                      ? 'Not set'
                      : money(app, amount(task['plannedAmountMinor'])),
                ),
                Metric('Actual spending', money(app, actual(app, task))),
              ],
            ),
            if (task['expenseStatus'] == 'pending')
              const Text(
                'Expense confirmation is pending. Unknown amounts are not deducted.',
                style: TextStyle(color: amber),
              ),
            const SectionHeading('Linked expenses'),
            if (entries.isEmpty)
              const Text('No expenses recorded for this task.')
            else
              ...entries.map((e) => TransactionRow(app: app, record: e)),
            OutlinedButton.icon(
              onPressed:
                  () => editRecord(
                    context,
                    app,
                    'expense',
                    taskId: task['id'],
                    date: task['scheduledDate'],
                  ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add another expense'),
            ),
          ],
        ],
        action: FilledButton(
          onPressed: () {
            Navigator.pop(context);
            completeTask(context, app, task);
          },
          child: Text(
            task['expenseStatus'] == 'pending'
                ? 'Confirm expense'
                : task['taskStatus'] == 'completed'
                ? 'Reopen task'
                : 'Complete task',
          ),
        ),
      );
    },
  ),
);

class ExpensesScreen extends StatefulWidget {
  final AppController app;
  final String date;
  final ValueChanged<String> onDate;
  const ExpensesScreen({
    super.key,
    required this.app,
    required this.date,
    required this.onDate,
  });
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  bool income = false;
  bool history = false;
  bool filters = false;
  String search = '';
  String cat = '';
  int minimum = 0;
  int? maximum;
  int limit = 30;
  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final kind = income ? 'income' : 'expense';
    final dateKey = income ? 'incomeDate' : 'expenseDate';
    final entries =
        app
            .records(income ? 'income' : 'expenses')
            .where(
              (r) =>
                  (history || r[dateKey] == widget.date) &&
                  '${r['title']} ${r['notes']}'.toLowerCase().contains(
                    search.toLowerCase(),
                  ) &&
                  (income || cat.isEmpty || r['categoryId'] == cat) &&
                  amount(r['amountMinor']) >= minimum &&
                  (maximum == null || amount(r['amountMinor']) <= maximum!),
            )
            .toList()
          ..sort(
            (a, b) => '${a[dateKey]} ${a['expenseTime'] ?? ''}'.compareTo(
              '${b[dateKey]} ${b['expenseTime'] ?? ''}',
            ),
          );
    if (history)
      entries.sort(
        (a, b) => '${b[dateKey]} ${b['expenseTime'] ?? ''}'.compareTo(
          '${a[dateKey]} ${a['expenseTime'] ?? ''}',
        ),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(
          'Your money, day by day',
          subtitle: 'A simple record of what comes in and goes out.',
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed:
                  () => editRecord(context, app, 'expense', date: widget.date),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add expense'),
            ),
            OutlinedButton.icon(
              onPressed:
                  () => editRecord(context, app, 'income', date: widget.date),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add income'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Expenses')),
                ButtonSegment(value: true, label: Text('Income')),
              ],
              selected: {income},
              onSelectionChanged:
                  (s) => setState(() {
                    income = s.first;
                    limit = 30;
                  }),
            ),
            FilterChip(
              label: const Text('All history'),
              selected: history,
              onSelected:
                  (v) => setState(() {
                    history = v;
                    limit = 30;
                  }),
            ),
            if (!history)
              DateNavigator(date: widget.date, onChanged: widget.onDate),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search transactions',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
                onChanged:
                    (v) => setState(() {
                      search = v;
                      limit = 30;
                    }),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filledTonal(
              tooltip: 'Filter transactions',
              onPressed: () => setState(() => filters = !filters),
              icon: const Icon(Icons.tune, size: 20),
            ),
          ],
        ),
        if (filters)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              children: [
                if (!income)
                  selectField(
                    label: 'Category',
                    value: cat,
                    values: {'': 'All categories', ...categoryOptions(app)},
                    onChanged: (v) => setState(() => cat = v),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Minimum amount',
                        ),
                        keyboardType: TextInputType.number,
                        onChanged: (v) {
                          try {
                            setState(
                              () => minimum = v.isEmpty ? 0 : moneyInput(v),
                            );
                          } catch (_) {}
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Maximum amount',
                        ),
                        keyboardType: TextInputType.number,
                        onChanged: (v) {
                          try {
                            setState(
                              () => maximum = v.isEmpty ? null : moneyInput(v),
                            );
                          } catch (_) {}
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 24),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                income ? 'Recorded income' : 'Expense timeline',
                subtitle:
                    '${entries.length} entries · ${money(app, sum(entries))} total',
              ),
              if (entries.isEmpty)
                EmptyState(
                  icon: income ? Icons.south_west : Icons.receipt_long_outlined,
                  title: 'No ${income ? 'income' : 'expenses'} in this view',
                  message: 'Add a record or adjust your filters.',
                )
              else
                ...entries
                    .take(limit)
                    .map(
                      (e) => TransactionRow(
                        app: app,
                        record: e,
                        kind: kind,
                        showDate: history,
                      ),
                    ),
              if (entries.length > limit)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => limit += 30),
                    child: const Text('Show more'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class TransactionRow extends StatelessWidget {
  final AppController app;
  final RowData record;
  final String kind;
  final bool showDate;
  const TransactionRow({
    super.key,
    required this.app,
    required this.record,
    this.kind = 'expense',
    this.showDate = false,
  });
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => editRecord(context, app, kind, record: record),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              kind == 'income' ? Icons.south_west : Icons.north_east,
              color: green,
              size: 17,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${record['title']}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (showDate)
                      '${record[kind == 'income' ? 'incomeDate' : 'expenseDate']}',
                    if (record['expenseTime'] != null)
                      '${record['expenseTime']}',
                    if (kind == 'expense') category(app, record['categoryId']),
                    if (record['taskId'] != null) 'Linked task',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${kind == 'income' ? '+' : ''}${money(app, amount(record['amountMinor']))}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: kind == 'income' ? green : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Transaction actions',
            onSelected: (v) {
              if (v == 'edit') editRecord(context, app, kind, record: record);
              if (v == 'delete') deleteRecord(context, app, kind, record);
              if (v == 'task') {
                final task =
                    app
                        .records('tasks')
                        .where((t) => t['id'] == record['taskId'])
                        .firstOrNull;
                if (task != null) showTaskDetails(context, app, task);
              }
            },
            itemBuilder:
                (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (record['taskId'] != null)
                    const PopupMenuItem(
                      value: 'task',
                      child: Text('View linked task'),
                    ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
          ),
        ],
      ),
    ),
  );
}

Future<void> showNotifications(
  BuildContext context,
  AppController app,
) => showForm(
  context,
  AnimatedBuilder(
    animation: app,
    builder: (context, _) {
      final notices =
          app
              .records('notifications')
              .where((n) => n['dismissedAt'] == null && n['resolvedAt'] == null)
              .toList();
      final pending =
          app
              .records('tasks')
              .where((t) => t['expenseStatus'] == 'pending')
              .toList();
      return FormFrame(
        title: 'Notifications',
        children: [
          Text(
            '${notices.where((n) => n['readAt'] == null).length} unread · ${pending.length} unresolved expense confirmations',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (notices.isEmpty && pending.isEmpty)
            const EmptyState(
              icon: Icons.notifications_none,
              title: 'All caught up',
              message: 'Task reminders and useful updates will appear here.',
            ),
          ...notices.map(
            (n) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${n['title']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${n['body']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (n['taskId'] != null)
                        TextButton(
                          onPressed: () {
                            final task =
                                app
                                    .records('tasks')
                                    .where((t) => t['id'] == n['taskId'])
                                    .firstOrNull;
                            if (task != null) {
                              runAction(
                                context,
                                () => app.submit(
                                  'notification.read',
                                  recordId: n['id'],
                                  baseVersion: amount(n['version']),
                                ),
                              );
                              if (n['kind'] == 'missing_expense') {
                                completeTask(context, app, task);
                              } else {
                                showTaskDetails(context, app, task);
                              }
                            }
                          },
                          child: Text(
                            n['kind'] == 'missing_expense'
                                ? 'Enter expense'
                                : 'View task',
                          ),
                        ),
                      if (n['kind'] == 'daily_review')
                        TextButton(
                          onPressed:
                              () => showDailyReview(
                                context,
                                app,
                                RegExp(r'^review:(\d{4}-\d{2}-\d{2})$')
                                        .firstMatch('${n['dedupeKey']}')
                                        ?.group(1) ??
                                    day(userNow(app)),
                              ),
                          child: const Text('Review day'),
                        ),
                      if (n['readAt'] == null)
                        TextButton(
                          onPressed:
                              () => runAction(
                                context,
                                () => app.submit(
                                  'notification.read',
                                  recordId: n['id'],
                                  baseVersion: amount(n['version']),
                                ),
                              ),
                          child: const Text('Mark read'),
                        ),
                      if (n['kind'] != 'missing_expense')
                        TextButton(
                          onPressed:
                              () => runAction(
                                context,
                                () => app.submit(
                                  'notification.dismiss',
                                  recordId: n['id'],
                                  baseVersion: amount(n['version']),
                                ),
                              ),
                          child: const Text('Dismiss'),
                        ),
                    ],
                  ),
                  const Divider(),
                ],
              ),
            ),
          ),
          ...pending
              .where((t) => !notices.any((n) => n['taskId'] == t['id']))
              .map(
                (t) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${t['title']}'),
                  subtitle: const Text('Expense confirmation pending'),
                  trailing: TextButton(
                    onPressed: () => completeTask(context, app, t),
                    child: const Text('Resolve'),
                  ),
                ),
              ),
          const Text(
            'Reading a notification does not confirm an expense.',
            style: TextStyle(fontSize: 12, color: amber),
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
Future<void> showDailyReview(
  BuildContext context,
  AppController app,
  String date,
) => showForm(
  context,
  AnimatedBuilder(
    animation: app,
    builder: (context, _) {
      final tasks =
          app
              .records('tasks')
              .where((t) => t['scheduledDate'] == date)
              .toList();
      final expenses =
          app
              .records('expenses')
              .where((e) => e['expenseDate'] == date)
              .toList();
      final pending =
          tasks.where((t) => t['expenseStatus'] == 'pending').length;
      final budget =
          app
              .records('budgets')
              .where((b) => b['period'] == 'daily' && b['startDate'] == date)
              .firstOrNull;
      final review =
          app
              .records('dailyReviews')
              .where((r) => r['date'] == date)
              .firstOrNull;
      Future<void> save(bool confirmed) async {
        await runAction(context, () async {
          await app.submit(
            'dailyReview.upsert',
            recordId: review?['id'],
            baseVersion: amount(review?['version']),
            payload: {
              'date': date,
              'confirmed': confirmed,
              'snoozedUntil':
                  confirmed
                      ? null
                      : DateTime.now()
                          .add(const Duration(hours: 1))
                          .toUtc()
                          .toIso8601String(),
            },
          );
          if (context.mounted) Navigator.pop(context);
        });
      }

      return FormFrame(
        title: 'Have you recorded all your expenses?',
        children: [
          Text(DateFormat('EEEE, d MMMM').format(DateTime.parse(date))),
          ResponsiveMetrics(
            children: [
              Metric('Planned', money(app, sum(tasks, 'plannedAmountMinor'))),
              Metric('Actual', money(app, sum(expenses))),
              Metric(
                'Daily budget left',
                budget == null
                    ? 'Not set'
                    : money(app, amount(budget['amountMinor']) - sum(expenses)),
              ),
              Metric(
                'Completed tasks',
                '${tasks.where((t) => t['taskStatus'] == 'completed').length}/${tasks.length}',
              ),
              Metric(
                'Unplanned expenses',
                money(app, sum(expenses.where((e) => e['taskId'] == null))),
              ),
            ],
          ),
          if (pending > 0)
            Text(
              '$pending pending expense confirmations. This day’s summary is incomplete.',
              style: const TextStyle(color: amber),
            ),
          ...tasks
              .where((t) => t['expenseStatus'] == 'pending')
              .map((t) => TaskRow(app: app, task: t)),
        ],
        action: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: pending > 0 ? null : () => save(true),
              child: const Text('Yes, all expenses recorded'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => editRecord(context, app, 'expense', date: date),
              child: const Text('Add missing expense'),
            ),
            TextButton(
              onPressed: () => save(false),
              child: const Text('Remind me in one hour'),
            ),
          ],
        ),
      );
    },
  ),
);
