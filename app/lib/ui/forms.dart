import 'package:flutter/material.dart';

import '../data/app_controller.dart';
import 'shared.dart';

Future<void> editRecord(
  BuildContext context,
  AppController app,
  String kind, {
  RowData? record,
  String? date,
  String? taskId,
  String? goalId,
}) => showForm(
  context,
  RecordEditor(
    app: app,
    kind: kind,
    record: record,
    date: date,
    taskId: taskId,
    goalId: goalId,
  ),
);

class RecordEditor extends StatefulWidget {
  final AppController app;
  final String kind;
  final RowData? record;
  final String? date;
  final String? taskId;
  final String? goalId;
  const RecordEditor({
    super.key,
    required this.app,
    required this.kind,
    this.record,
    this.date,
    this.taskId,
    this.goalId,
  });
  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final form = GlobalKey<FormState>();
  late TextEditingController title, value, notes, time, reminder;
  late String date,
      cat,
      priority,
      recurrence,
      classification,
      period,
      contributionKind,
      linkedTask;
  bool spending = false;
  bool busy = false;
  bool targetDate = false;
  String? error;
  String get kind => widget.kind;
  RowData get record => widget.record ?? {};
  @override
  void initState() {
    super.initState();
    title = TextEditingController(
      text: record['title'] ?? record['name'] ?? '',
    );
    value = TextEditingController(
      text:
          record.containsKey('amountMinor')
              ? moneyEdit(record['amountMinor'])
              : record.containsKey('plannedAmountMinor') &&
                  record['plannedAmountMinor'] != null
              ? moneyEdit(record['plannedAmountMinor'])
              : record.containsKey('targetAmountMinor')
              ? moneyEdit(record['targetAmountMinor'])
              : '',
    );
    notes = TextEditingController(
      text: record['notes'] ?? record['description'] ?? '',
    );
    time = TextEditingController(
      text: record['scheduledTime'] ?? record['expenseTime'] ?? '',
    );
    reminder = TextEditingController(text: record['reminderTime'] ?? '');
    date =
        record['scheduledDate'] ??
        record['expenseDate'] ??
        record['incomeDate'] ??
        record['startDate'] ??
        record['targetDate'] ??
        record['contributionDate'] ??
        widget.date ??
        day(userNow(widget.app));
    cat =
        '${record['categoryId'] ?? (kind == 'task' ? '' : widget.app.records('categories').firstOrNull?['id']) ?? ''}';
    priority = record['priority'] ?? 'medium';
    recurrence = record['recurrence'] ?? 'none';
    classification = record['expenseClassification'] ?? 'unclassified';
    period = record['period'] ?? 'monthly';
    contributionKind = record['kind'] ?? 'contribution';
    linkedTask = record['taskId'] ?? widget.taskId ?? '';
    spending = record['involvesExpense'] == true;
    targetDate = record['targetDate'] != null;
  }

  @override
  void dispose() {
    for (final c in [title, value, notes, time, reminder]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final n =
          (kind == 'task' && !spending) || value.text.trim().isEmpty
              ? null
              : moneyInput(value.text);
      Map<String, dynamic> payload;
      switch (kind) {
        case 'task':
          payload = {
            'title': title.text.trim(),
            'description': notes.text.trim(),
            'scheduledDate': date,
            'scheduledTime': time.text.trim().isEmpty ? null : time.text.trim(),
            'categoryId': cat.isEmpty ? null : cat,
            'priority': priority,
            'involvesExpense': spending,
            'plannedAmountMinor': spending ? n : null,
            'recurrence': recurrence,
            'reminderTime':
                reminder.text.trim().isEmpty ? null : reminder.text.trim(),
          };
        case 'expense':
          payload = {
            'title': title.text.trim(),
            'amountMinor': n,
            'categoryId': cat,
            'expenseDate': date,
            'expenseTime': time.text.trim().isEmpty ? null : time.text.trim(),
            'notes': notes.text.trim(),
            'taskId': linkedTask.isEmpty ? null : linkedTask,
            'expenseClassification': classification,
          };
        case 'income':
          payload = {
            'title': title.text.trim(),
            'amountMinor': n,
            'incomeDate': date,
            'notes': notes.text.trim(),
          };
        case 'goal':
          payload = {
            'name': title.text.trim(),
            'targetAmountMinor': n,
            'targetDate': targetDate ? date : null,
          };
        case 'contribution':
          payload = {
            'goalId': widget.goalId ?? record['goalId'],
            'amountMinor': n,
            'kind': contributionKind,
            'contributionDate': date,
            'notes': notes.text.trim(),
          };
        case 'budget':
          var start = DateTime.parse(date);
          if (period == 'monthly' || period == 'category')
            start = DateTime(start.year, start.month, 1);
          if (period == 'weekly')
            start = start.subtract(Duration(days: start.weekday - 1));
          payload = {
            'period': period,
            'amountMinor': n,
            'categoryId': period == 'category' ? cat : null,
            'startDate': day(start),
          };
        default:
          payload = {'name': title.text.trim()};
      }
      await widget.app.submit(
        '$kind.upsert',
        recordId: record['id'],
        baseVersion: amount(record['version']),
        payload: payload,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    TextEditingController c,
    String label, {
    bool required = false,
    bool isMoney = false,
    bool isTime = false,
    int lines = 1,
  }) => TextFormField(
    controller: c,
    maxLines: lines,
    keyboardType:
        isMoney
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
    decoration: InputDecoration(labelText: label),
    validator: (s) {
      if (required && (s ?? '').trim().isEmpty) return 'This field is required';
      if (isMoney && (s ?? '').trim().isNotEmpty) {
        try {
          if (moneyInput(s!) <= 0 && kind != 'task')
            return 'Enter an amount greater than zero';
        } catch (_) {
          return 'Enter a valid amount with up to two decimals';
        }
      }
      if (isTime &&
          (s ?? '').isNotEmpty &&
          !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(s!))
        return 'Use 24-hour time, for example 18:30';
      return null;
    },
  );
  Widget taskTimeField(TextEditingController controller, String label) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
            onPressed: () async {
              final parts = controller.text.split(':');
              final initial =
                  parts.length == 2 &&
                          int.tryParse(parts[0]) != null &&
                          int.tryParse(parts[1]) != null
                      ? TimeOfDay(
                        hour: int.parse(parts[0]),
                        minute: int.parse(parts[1]),
                      )
                      : TimeOfDay.now();
              final selected = await showTimePicker(
                context: context,
                initialTime: initial,
              );
              if (selected != null && mounted) {
                setState(() {
                  controller.text =
                      '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
                });
              }
            },
            icon: const Icon(Icons.access_time, size: 18),
            label: Text(
              controller.text.isEmpty
                  ? '$label: not set'
                  : '$label: ${controller.text}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (controller.text.isNotEmpty)
          IconButton(
            tooltip: 'Clear $label',
            onPressed: () => setState(controller.clear),
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  List<Widget> taskFields(Map<String, String> categories) => [
    field(title, 'What do you need to do?', required: true),
    DateField(
      label: 'Date',
      value: date,
      onChanged: (v) => setState(() => date = v),
    ),
    SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: const Text('Includes spending'),
      subtitle: const Text(
        'Add the actual expense when you complete the task.',
      ),
      value: spending,
      onChanged: (v) => setState(() => spending = v),
    ),
    if (spending) field(value, 'Planned amount (optional)', isMoney: true),
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 4),
      maintainState: true,
      title: const Text('More options'),
      subtitle: const Text('Time, priority, repeat, reminder and notes'),
      children: [
        taskTimeField(time, 'Time'),
        const SizedBox(height: 16),
        if (categories.isNotEmpty) ...[
          selectField(
            label: 'Category (optional)',
            value: cat,
            values: {'': 'No category', ...categories},
            onChanged: (v) => setState(() => cat = v),
          ),
          const SizedBox(height: 16),
        ],
        selectField(
          label: 'Priority',
          value: priority,
          values: const {'low': 'Low', 'medium': 'Medium', 'high': 'High'},
          onChanged: (v) => setState(() => priority = v),
        ),
        const SizedBox(height: 16),
        selectField(
          label: 'Repeat',
          value: recurrence,
          values: const {
            'none': 'Does not repeat',
            'daily': 'Every day',
            'weekly': 'Every week',
            'monthly': 'Every month',
          },
          onChanged: (v) => setState(() => recurrence = v),
        ),
        const SizedBox(height: 16),
        taskTimeField(reminder, 'Reminder'),
        const SizedBox(height: 16),
        field(notes, 'Description (optional)', lines: 2),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final labels = {
      'task': 'task',
      'expense': 'expense',
      'income': 'income',
      'goal': 'savings goal',
      'contribution': 'savings entry',
      'budget': 'budget',
      'category': 'category',
    };
    final categories = categoryOptions(widget.app);
    return Form(
      key: form,
      child: FormFrame(
        title: '${widget.record == null ? 'Add' : 'Edit'} ${labels[kind]}',
        error: error,
        action: FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'Saving…' : 'Save ${labels[kind]}'),
        ),
        children: [
          if (kind == 'task') ...taskFields(categories),
          if (kind != 'task' && kind != 'budget' && kind != 'contribution')
            field(
              title,
              kind == 'goal' || kind == 'category' ? 'Name' : 'Title',
              required: true,
            ),
          if (kind != 'task' && kind != 'category')
            field(
              value,
              kind == 'goal' ? 'Target amount' : 'Amount',
              isMoney: true,
              required: true,
            ),
          if (kind == 'budget')
            selectField(
              label: 'Budget period',
              value: period,
              values: const {
                'daily': 'Daily',
                'weekly': 'Weekly',
                'monthly': 'Monthly',
                'category': 'Category (monthly)',
              },
              onChanged: (v) => setState(() => period = v),
            ),
          if (categories.isNotEmpty &&
              (kind == 'expense' || (kind == 'budget' && period == 'category')))
            selectField(
              label: 'Category',
              value: cat,
              values: categories,
              onChanged: (v) => setState(() => cat = v),
            ),
          if (kind == 'expense') ...[
            selectField(
              label: 'Classification',
              value: classification,
              values: const {
                'unclassified': 'Unclassified',
                'essential': 'Essential',
                'non_essential': 'Non-essential',
              },
              onChanged: (v) => setState(() => classification = v),
            ),
            selectField(
              label: 'Linked task (optional)',
              value: linkedTask,
              values: {
                '': 'Independent expense',
                for (final task in widget.app
                    .records('tasks')
                    .where((r) => r['involvesExpense'] == true))
                  '${task['id']}':
                      '${task['title']} · ${task['scheduledDate']}',
              },
              onChanged: (v) => setState(() => linkedTask = v),
            ),
          ],
          if (kind == 'contribution')
            selectField(
              label: 'Entry type',
              value: contributionKind,
              values: const {
                'contribution': 'Add to savings',
                'withdrawal': 'Withdraw from savings',
              },
              onChanged: (v) => setState(() => contributionKind = v),
            ),
          if (kind == 'goal')
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Set a target date'),
              value: targetDate,
              onChanged: (v) => setState(() => targetDate = v),
            ),
          if (kind != 'task' &&
              kind != 'category' &&
              (kind != 'goal' || targetDate))
            DateField(
              label: kind == 'budget' ? 'Period begins' : 'Date',
              value: date,
              onChanged: (v) => setState(() => date = v),
            ),
          if (kind == 'expense')
            field(time, 'Time (optional, HH:mm)', isTime: true),
          if (kind != 'task' &&
              kind != 'category' &&
              kind != 'goal' &&
              kind != 'budget')
            field(notes, 'Notes (optional)', lines: 2),
          if (kind == 'contribution')
            Text(
              'Savings allocations reduce available money. They are tracked separately from expenses.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

Future<void> completeTask(
  BuildContext context,
  AppController app,
  RowData task,
) async {
  if (task['taskStatus'] == 'completed' && task['expenseStatus'] != 'pending') {
    if (await confirm(
      context,
      'Reopen task?',
      'Its recorded expenses will stay in your history.',
      action: 'Reopen',
    )) {
      if (!context.mounted) return;
      await runAction(
        context,
        () => app.submit(
          'task.complete',
          recordId: task['id'],
          baseVersion: amount(task['version']),
          payload: {'action': 'reopen'},
        ),
      );
    }
  } else if (task['involvesExpense'] != true) {
    await runAction(
      context,
      () => app.submit(
        'task.complete',
        recordId: task['id'],
        baseVersion: amount(task['version']),
        payload: {'action': 'no_expense'},
      ),
    );
  } else {
    await showForm(context, CompletionForm(app: app, task: task));
  }
}

class CompletionForm extends StatefulWidget {
  final AppController app;
  final RowData task;
  const CompletionForm({super.key, required this.app, required this.task});
  @override
  State<CompletionForm> createState() => _CompletionFormState();
}

class _CompletionFormState extends State<CompletionForm> {
  final value = TextEditingController();
  final note = TextEditingController();
  String? error;
  bool busy = false;
  late String cat;
  late String expenseDate;
  @override
  void initState() {
    super.initState();
    expenseDate = day(userNow(widget.app));
    cat =
        '${widget.task['categoryId'] ?? widget.app.records('categories').firstOrNull?['id'] ?? ''}';
  }

  @override
  void dispose() {
    value.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> finish(String action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final now = userNow(widget.app);
      final amountMinor = action == 'expense' ? moneyInput(value.text) : 0;
      if (action == 'expense' && amountMinor <= 0)
        throw const FormatException('Enter an amount greater than zero.');
      await widget.app.submit(
        'task.complete',
        recordId: widget.task['id'],
        baseVersion: amount(widget.task['version']),
        payload: {
          'action': action,
          if (action == 'expense')
            'expense': {
              'title': widget.task['title'],
              'amountMinor': amountMinor,
              'categoryId': cat,
              'expenseDate': expenseDate,
              'expenseTime':
                  '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
              'notes': note.text.trim(),
              'expenseClassification': 'unclassified',
            },
        },
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormFrame(
    title: 'How much did you spend?',
    error: error,
    children: [
      Text(
        '${widget.task['title']}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Text(
        'Planned ${widget.task['plannedAmountMinor'] == null ? 'amount not set' : money(widget.app, amount(widget.task['plannedAmountMinor']))} · Already recorded ${money(widget.app, actual(widget.app, widget.task))}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      TextField(
        controller: value,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Amount spent in this entry',
        ),
      ),
      DateField(
        label: 'Date spent',
        value: expenseDate,
        onChanged: (v) => setState(() => expenseDate = v),
      ),
      if (categoryOptions(widget.app).isNotEmpty)
        selectField(
          label: 'Category',
          value: cat,
          values: categoryOptions(widget.app),
          onChanged: (v) => setState(() => cat = v),
        ),
      TextField(
        controller: note,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
    ],
    action: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: busy ? null : () => finish('expense'),
          child: const Text('Save expense & complete task'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed:
              busy
                  ? null
                  : () => finish(
                    actual(widget.app, widget.task) > 0
                        ? 'later'
                        : 'no_expense',
                  ),
          child: Text(
            actual(widget.app, widget.task) > 0
                ? 'Complete with recorded expenses'
                : 'Complete without spending',
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : () => finish('later'),
          child: const Text('Complete & add expense later'),
        ),
      ],
    ),
  );
}

Future<void> deleteRecord(
  BuildContext context,
  AppController app,
  String kind,
  RowData record,
) async {
  if (await confirm(
    context,
    'Delete ${kind == 'goal' ? 'savings goal' : kind}?',
    kind == 'task'
        ? 'Linked expenses will remain in your history as independent expenses.'
        : 'This removes the record and updates your totals.',
  )) {
    if (!context.mounted) return;
    await runAction(
      context,
      () => app.submit(
        '$kind.delete',
        recordId: record['id'],
        baseVersion: amount(record['version']),
      ),
    );
  }
}
