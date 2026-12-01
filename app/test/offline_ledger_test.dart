import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:daybook/data/offline_ledger.dart';

const taskId = 'fe9c57a2-d1a4-4765-8862-969506783c02';
const expenseId = 'fe9c57a2-d1a4-4765-8862-969506783c03';
int counter = 0;
PendingCommand command(String type, String id, Map<String, dynamic> payload, {int version = 0}) =>
  PendingCommand(id: 'command-${counter++}', type: type, recordId: id,
    payload: payload, baseVersion: version, createdAt: '2026-11-30T12:00:00Z');
Map<String, dynamic> task({bool spending = true}) => {'title': 'Groceries',
  'scheduledDate': '2026-11-30', 'involvesExpense': spending, 'plannedAmountMinor': 50000};
Map<String, dynamic> expense(int amount) => {'id': expenseId, 'title': 'Groceries',
  'amountMinor': amount, 'expenseDate': '2026-11-30', 'expenseClassification': 'essential'};
List<Map<String, dynamic>> rows(Map<String, dynamic> state, String name) =>
  (state[name] as List).cast<Map<String, dynamic>>();
int total(Map<String, dynamic> state) => rows(state, 'expenses')
  .fold(0, (sum, row) => sum + (row['amountMinor'] as int));

void main() {
  setUp(() => counter = 0);
  test('estimated spending never becomes recorded spending', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task())]);
    expect(total(ledger.project()), 0);
    expect(rows(ledger.project(), 'tasks').single['plannedAmountMinor'], 50000);
  });
  test('complete later creates one missing reminder and no expense', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'later'}, version: 1)]);
    final projected = ledger.project();
    expect(total(projected), 0);
    expect(rows(projected, 'tasks').single['taskStatus'], 'completed');
    expect(rows(projected, 'tasks').single['expenseStatus'], 'pending');
    final notifications = rows(projected, 'notifications');
    expect(notifications.length, 1);
    expect(notifications.single['dedupeKey'], 'missing:$taskId');
    expect(rows(ledger.project(), 'notifications').single['id'], notifications.single['id']);
  });
  test('reading missing reminder does not resolve financial confirmation', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'later'}, version: 1)]);
    final id = rows(ledger.project(), 'notifications').single['id'] as String;
    ledger.queue.add(command('notification.read', id, {}, version: 1));
    final projected = ledger.project();
    expect(rows(projected, 'notifications').single['readAt'], isNotNull);
    expect(rows(projected, 'notifications').single['resolvedAt'], isNull);
    expect(rows(projected, 'tasks').single['expenseStatus'], 'pending');
  });
  test('completion with expense is idempotent across lost-ack replay', () {
    final finish = command('task.complete', taskId,
      {'action': 'expense', 'expense': expense(45000)}, version: 1);
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()), finish]);
    final serverSnapshot = ledger.project();
    final replay = OfflineLedger(snapshot: serverSnapshot, queue: [finish]).project();
    expect(total(replay), 45000);
    expect(rows(replay, 'expenses').length, 1);
    expect(rows(replay, 'tasks').single['expenseStatus'], 'recorded');
    expect(rows(replay, 'tasks').single['version'], 2);
  });
  test('durable journal restarts with identical pending command ids and money', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'expense', 'expense': expense(45000)}, version: 1),
      command('expense.upsert', 'second', {...expense(5000), 'id': 'second', 'taskId': taskId})]);
    final saved = jsonEncode(ledger.toJson());
    final restored = OfflineLedger.fromJson(jsonDecode(saved) as Map<String, dynamic>);
    expect(restored.queue.map((c) => c.id), ledger.queue.map((c) => c.id));
    expect(total(restored.project()), 50000);
    expect(restored.project(), ledger.project());
  });
  test('editing and deleting linked expenses adjusts actual and confirmation', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'expense', 'expense': expense(45000)}, version: 1),
      command('expense.upsert', expenseId, {...expense(40000), 'taskId': taskId}, version: 1)]);
    expect(total(ledger.project()), 40000);
    expect(rows(ledger.project(), 'tasks').single['version'], 2);
    ledger.queue.add(command('expense.delete', expenseId, {}, version: 2));
    expect(total(ledger.project()), 0);
    expect(rows(ledger.project(), 'tasks').single['expenseStatus'], 'pending');
    expect(rows(ledger.project(), 'tasks').single['version'], 3);
  });
  test('no expense resolves missing reminder without inventing a transaction', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'later'}, version: 1),
      command('task.complete', taskId, {'action': 'no_expense'}, version: 2)]);
    final projected = ledger.project();
    expect(total(projected), 0);
    expect(rows(projected, 'tasks').single['expenseStatus'], 'no_expense');
    expect(rows(projected, 'notifications').single['resolvedAt'], isNotNull);
  });
  test('nonspending completion has no financial fields or reminders', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task(spending: false)),
      command('task.complete', taskId, {'action': 'no_expense'}, version: 1)]);
    expect(rows(ledger.project(), 'tasks').single['expenseStatus'], 'not_applicable');
    expect(rows(ledger.project(), 'notifications'), isEmpty);
  });
  test('conflicted edits retained without changing authoritative financial totals', () {
    final edit = command('expense.upsert', expenseId, expense(70000), version: 1);
    edit.status = 'conflict'; edit.message = 'Changed on another device';
    final ledger = OfflineLedger(queue: [edit]);
    expect(total(ledger.project()), 0);
    expect(OfflineLedger.fromJson(ledger.toJson()).queue.single.payload['amountMinor'], 70000);
  });
  test('reject invalid money and savings withdrawals beyond allocations', () {
    for (final amount in [-1, 0, 1.25, 9007199254740992]) {
      expect(() => OfflineLedger.validate(emptySnapshot(),
        command('expense.upsert', expenseId, {'amountMinor': amount})), throwsFormatException);
    }
    final state = emptySnapshot();
    OfflineLedger.apply(state, command('goal.upsert', 'goal', {'name':'Emergency', 'targetAmountMinor': 100000}));
    OfflineLedger.apply(state, command('contribution.upsert', 'saving',
      {'goalId':'goal', 'kind':'contribution', 'amountMinor': 10000}));
    expect(() => OfflineLedger.validate(state, command('contribution.upsert', 'withdraw',
      {'goalId':'goal', 'kind':'withdrawal', 'amountMinor':10001})), throwsFormatException);
    expect(total(state), 0); // A savings allocation is not an expense.
  });
  test('deleting task retains actual transactions as independent expenses', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action':'expense', 'expense':expense(45000)}, version:1),
      command('task.delete', taskId, {}, version:2)]);
    expect(rows(ledger.project(), 'tasks'), isEmpty);
    expect(total(ledger.project()), 45000);
    expect(rows(ledger.project(), 'expenses').single['taskId'], isNull);
  });
  test('deleting a task updates linked expense and notification versions', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'later'}, version: 1),
      command('expense.upsert', expenseId, {...expense(100), 'taskId': taskId}),
      command('task.delete', taskId, {}, version: 3)]);
    final projected = ledger.project();
    expect(rows(projected, 'expenses').single['version'], 2);
    expect(rows(projected, 'expenses').single['taskId'], isNull);
    expect(rows(projected, 'notifications').single['version'], 2);
  });
  test('resolved reminder can reopen with a new version and unread status', () {
    final ledger = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('task.complete', taskId, {'action': 'later'}, version: 1)]);
    final noticeId = rows(ledger.project(), 'notifications').single['id'] as String;
    ledger.queue.addAll([
      command('notification.read', noticeId, {}, version: 1),
      command('task.complete', taskId, {'action': 'no_expense'}, version: 2),
      command('task.complete', taskId, {'action': 'later'}, version: 3),
    ]);
    final notice = rows(ledger.project(), 'notifications').single;
    expect(notice['version'], 4);
    expect(notice['resolvedAt'], isNull);
    expect(notice['readAt'], isNull);
  });
  test('saving a withdrawal cannot precede its funding', () {
    final ledger = OfflineLedger(queue: [
      command('goal.upsert', 'goal', {'name': 'Emergency', 'targetAmountMinor': 10000}),
      command('contribution.upsert', 'saving', {'goalId': 'goal', 'kind': 'contribution',
        'amountMinor': 5000, 'contributionDate': '2026-11-30'}),
    ]);
    final state = ledger.project();
    expect(() => OfflineLedger.validate(state, command('contribution.upsert', 'withdraw',
      {'goalId': 'goal', 'kind': 'withdrawal', 'amountMinor': 2000,
       'contributionDate': '2026-11-29'})), throwsFormatException);
    OfflineLedger.apply(state, command('contribution.upsert', 'withdraw',
      {'goalId': 'goal', 'kind': 'withdrawal', 'amountMinor': 2000,
       'contributionDate': '2026-11-30'}));
    expect(() => OfflineLedger.validate(state,
      command('contribution.delete', 'saving', {}, version: 1)), throwsFormatException);
  });
  test('linked transactions require a spending task and cannot be hidden by editing it', () {
    final nonspending = OfflineLedger(queue: [command('task.upsert', taskId, task(spending: false))]).project();
    expect(() => OfflineLedger.validate(nonspending, command('expense.upsert', expenseId,
      {...expense(100), 'taskId': taskId})), throwsFormatException);
    expect(() => OfflineLedger.validate(nonspending, command('task.complete', taskId,
      {'action': 'later'}, version: 1)), throwsFormatException);
    final spending = OfflineLedger(queue: [command('task.upsert', taskId, task()),
      command('expense.upsert', expenseId, {...expense(100), 'taskId': taskId})]).project();
    expect(() => OfflineLedger.validate(spending, command('task.upsert', taskId,
      {'involvesExpense': false}, version: 2)), throwsFormatException);
  });

}
