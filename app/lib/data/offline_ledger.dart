import 'dart:convert';
import 'package:uuid/uuid.dart';

const collectionNames = <String>[
  'tasks', 'expenses', 'income', 'categories', 'budgets', 'savingsGoals',
  'savingsContributions', 'notifications', 'dailyReviews',
];
const typeCollections = <String, String>{
  'task': 'tasks', 'expense': 'expenses', 'income': 'income',
  'category': 'categories', 'budget': 'budgets', 'goal': 'savingsGoals',
  'contribution': 'savingsContributions', 'notification': 'notifications',
  'dailyReview': 'dailyReviews',
};

Map<String, dynamic> cloneMap(Map<String, dynamic> source) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(source)) as Map);

Map<String, dynamic> emptySnapshot() => {
  'preferences': {'currency': 'INR', 'timezone': 'Asia/Kolkata',
    'openingBalanceMinor': 0, 'expectedMonthlyIncomeMinor': 0,
    'monthlySavingsTargetMinor': 0, 'reminderTime': '20:00',
    'notificationsEnabled': true, 'theme': 'system', 'version': 0},
  for (final name in collectionNames) name: <Map<String, dynamic>>[],
};

class PendingCommand {
  final String id;
  final String type;
  final String recordId;
  final Map<String, dynamic> payload;
  final int baseVersion;
  final String createdAt;
  String status;
  String? message;

  PendingCommand({required this.id, required this.type,
    required this.recordId, required this.payload, required this.baseVersion,
    required this.createdAt, this.status = 'pending', this.message});

  factory PendingCommand.fromJson(Map<String, dynamic> value) => PendingCommand(
    id: value['id'] as String, type: value['type'] as String,
    recordId: value['recordId'] as String,
    payload: Map<String, dynamic>.from(value['payload'] as Map),
    baseVersion: value['baseVersion'] as int,
    createdAt: value['createdAt'] as String,
    status: value['status'] as String? ?? 'pending',
    message: value['message'] as String?,
  );
  Map<String, dynamic> toJson() => {...toWire(), 'createdAt': createdAt,
    'status': status, if (message != null) 'message': message};
  Map<String, dynamic> toWire() => {'id': id, 'type': type,
    'recordId': recordId, 'payload': payload, 'baseVersion': baseVersion};
}

/// Pure deterministic projection. Server snapshots remain the source of truth;
/// this projection provides offline views without inventing unconfirmed money.
class OfflineLedger {
  Map<String, dynamic> snapshot;
  List<PendingCommand> queue;
  OfflineLedger({Map<String, dynamic>? snapshot, List<PendingCommand>? queue})
    : snapshot = snapshot ?? emptySnapshot(), queue = queue ?? [];

  factory OfflineLedger.fromJson(Map<String, dynamic> json) => OfflineLedger(
    snapshot: Map<String, dynamic>.from(json['snapshot'] as Map),
    queue: (json['queue'] as List).map((e) =>
      PendingCommand.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
  );
  Map<String, dynamic> toJson() => {'snapshot': snapshot,
    'queue': queue.map((e) => e.toJson()).toList()};

  Map<String, dynamic> project() {
    final result = cloneMap(snapshot);
    for (final command in queue.where((e) => e.status == 'pending')) {
      try { apply(result, command); }
      on FormatException { /* Dependent invalid edits remain in the queue. */ }
    }
    return result;
  }

  static List<Map<String, dynamic>> rows(Map<String, dynamic> state, String name) {
    final rows = (state[name] as List? ?? []).map((e) =>
      Map<String, dynamic>.from(e as Map)).toList();
    state[name] = rows;
    return rows;
  }

  /// Validate before durable enqueue; reject negative, fractional or unsafe money.
  static void validate(Map<String, dynamic> state, PendingCommand command) {
    final payload = command.payload;
    for (final key in ['amountMinor', 'targetAmountMinor', 'plannedAmountMinor',
      'openingBalanceMinor', 'expectedMonthlyIncomeMinor', 'monthlySavingsTargetMinor']) {
      final value = payload[key];
      if (value != null && (value is! int || value.abs() > 1000000000000 ||
          (key != 'openingBalanceMinor' && value < 0))) {
        throw FormatException('Enter a valid amount with at most two decimal places.');
      }
    }
    if ((command.type == 'expense.upsert' || command.type == 'income.upsert' ||
          command.type == 'contribution.upsert') &&
        (payload['amountMinor'] == null || (payload['amountMinor'] as int) <= 0)) {
      throw const FormatException('The recorded amount must be greater than zero.');
    }
    if (command.type == 'task.complete') {
      final task = rows(state, 'tasks').where((e) => e['id'] == command.recordId).firstOrNull;
      if (task == null) throw const FormatException('This task no longer exists.');
      if (!['expense','no_expense','later','reopen'].contains(payload['action'])) {
        throw const FormatException('Choose how to complete this task.');
      }
      if (['expense', 'later'].contains(payload['action']) && task['involvesExpense'] != true) {
        throw const FormatException('Enable spending for this task first.');
      }
      if (payload['action'] == 'no_expense' && rows(state, 'expenses').any((e) => e['taskId'] == command.recordId)) {
        throw const FormatException('Remove incorrect linked expenses before confirming no spending.');
      }
      if (payload['action'] == 'expense') {
        final expense = Map<String, dynamic>.from(payload['expense'] as Map? ?? {});
        validate(state, PendingCommand(id: command.id, type: 'expense.upsert',
          recordId: expense['id'] as String? ?? '', payload: expense,
          baseVersion: 0, createdAt: command.createdAt));
      }
    }
    if (command.type == 'task.upsert' && payload['involvesExpense'] == false &&
        rows(state, 'expenses').any((e) => e['taskId'] == command.recordId)) {
      throw const FormatException('Remove linked expenses before changing this to a non-spending task.');
    }
    if (command.type == 'expense.upsert' && payload['taskId'] != null &&
        !rows(state, 'tasks').any((e) => e['id'] == payload['taskId'] && e['involvesExpense'] == true)) {
      throw const FormatException('Select an existing spending-related task.');
    }
    if (command.type == 'contribution.upsert') {
      final goalId = payload['goalId'];
      if (!rows(state, 'savingsGoals').any((e) => e['id'] == goalId)) {
        throw const FormatException('Select an existing savings goal.');
      }
    }
    if (command.type == 'contribution.upsert' || command.type == 'contribution.delete') {
      final contributions = rows(state, 'savingsContributions');
      final existing = contributions.where((e) => e['id'] == command.recordId).firstOrNull;
      final next = contributions.where((e) => e['id'] != command.recordId).toList();
      if (command.type == 'contribution.upsert') next.add({...?existing, ...payload, 'id': command.recordId});
      final goalIds = {if (existing?['goalId'] != null) existing!['goalId'],
        if (payload['goalId'] != null) payload['goalId']};
      for (final goalId in goalIds) {
        final entries = next.where((e) => e['goalId'] == goalId).toList()
          ..sort((a, b) {
            final date = '${a['contributionDate'] ?? ''}'.compareTo('${b['contributionDate'] ?? ''}');
            if (date != 0) return date;
            final kind = '${a['kind']}'.compareTo('${b['kind']}');
            return kind != 0 ? kind : '${a['id']}'.compareTo('${b['id']}');
          });
        var balance = 0;
        for (final entry in entries) {
          balance += (entry['kind'] == 'withdrawal' ? -1 : 1) * (entry['amountMinor'] as int);
          if (balance < 0) throw const FormatException('A withdrawal cannot exceed savings recorded by that date.');
        }
      }
    }
  }

  static void apply(Map<String, dynamic> state, PendingCommand command) {
    validate(state, command);
    final parts = command.type.split('.');
    final payload = cloneMap(command.payload);
    final now = command.createdAt;
    if (command.type == 'preferences.update') {
      state['preferences'] = {...Map<String, dynamic>.from(state['preferences'] as Map? ?? {}),
        ...payload, 'version': command.baseVersion + 1, 'updatedAt': now};
      return;
    }
    final collection = typeCollections[parts.first];
    if (collection == null) throw const FormatException('Unsupported change.');
    final list = rows(state, collection);
    final existing = list.where((e) => e['id'] == command.recordId).firstOrNull;
    if (parts.last == 'delete') {
      list.removeWhere((e) => e['id'] == command.recordId);
      if (collection == 'tasks') {
        for (final expense in rows(state, 'expenses')) {
          if (expense['taskId'] == command.recordId) {
            expense['taskId'] = null;
            expense['version'] = (expense['version'] as int? ?? 0) + 1;
            expense['updatedAt'] = now;
          }
        }
        for (final item in rows(state, 'notifications')) {
          if (item['taskId'] == command.recordId && item['resolvedAt'] == null) {
            item['resolvedAt'] = now;
            item['version'] = (item['version'] as int? ?? 0) + 1;
            item['updatedAt'] = now;
          }
        }
      }
      if (collection == 'expenses') _reconcileTask(state, existing?['taskId'] as String?, now);
      return;
    }
    if (command.type == 'task.complete') {
      final action = payload['action'];
      existing!['taskStatus'] = action == 'reopen' ? 'pending' : 'completed';
      existing['completedAt'] = action == 'reopen' ? null : now;
      existing['version'] = command.baseVersion + 1;
      existing['updatedAt'] = now;
      if (action == 'expense') {
        final expense = Map<String, dynamic>.from(payload['expense'] as Map);
        final entries = rows(state, 'expenses');
        entries.removeWhere((e) => e['id'] == expense['id']);
        entries.add({...expense, 'clientRecordId': expense['id'],
          'taskId': command.recordId, 'version': 1, 'createdAt': now, 'updatedAt': now});
      }
      final hasExpenses = rows(state, 'expenses').any((e) => e['taskId'] == command.recordId);
      existing['expenseStatus'] = existing['involvesExpense'] != true ? 'not_applicable'
        : hasExpenses ? 'recorded' : action == 'no_expense' ? 'no_expense'
        : action == 'later' ? 'pending' : 'awaiting';
      _resolveReminders(state, existing, now);
      return;
    }
    if (parts.first == 'notification') {
      if (existing != null) {
        existing[parts.last == 'read' ? 'readAt' : 'dismissedAt'] = now;
        existing['version'] = command.baseVersion + 1;
      }
      return;
    }
    final entry = <String, dynamic>{...?existing, ...payload, 'id': command.recordId,
      'version': command.baseVersion + 1,
      'createdAt': existing?['createdAt'] ?? now, 'updatedAt': now};
    if (collection == 'tasks') {
      entry.putIfAbsent('taskStatus', () => 'pending');
      entry.putIfAbsent('priority', () => 'medium');
      entry.putIfAbsent('recurrence', () => 'none');
      entry.putIfAbsent('expenseStatus', () => entry['involvesExpense'] == true
        ? 'awaiting' : 'not_applicable');
    }
    if (collection == 'expenses') entry['clientRecordId'] = command.recordId;
    list.removeWhere((e) => e['id'] == command.recordId);
    list.add(entry);
    if (collection == 'expenses') {
      _reconcileTask(state, existing?['taskId'] as String?, now);
      _reconcileTask(state, entry['taskId'] as String?, now);
    }
    if (collection == 'tasks') _reconcileTask(state, command.recordId, now, bumpVersion: false);
  }

  static void _reconcileTask(Map<String, dynamic> state, String? taskId, String now, {bool bumpVersion = true}) {
    if (taskId == null) return;
    final task = rows(state, 'tasks').where((e) => e['id'] == taskId).firstOrNull;
    if (task == null) return;
    final beforeStatus = task['expenseStatus'];
    if (task['involvesExpense'] != true) {
      task['expenseStatus'] = 'not_applicable';
    } else if (rows(state, 'expenses').any((e) => e['taskId'] == taskId)) {
      task['expenseStatus'] = 'recorded';
    } else if (task['expenseStatus'] != 'no_expense') {
      task['expenseStatus'] = task['taskStatus'] == 'completed' ? 'pending' : 'awaiting';
    }
    if (bumpVersion && beforeStatus != task['expenseStatus']) {
      task['version'] = (task['version'] as int? ?? 0) + 1;
      task['updatedAt'] = now;
    }
    _resolveReminders(state, task, now);
  }

  static void _resolveReminders(Map<String, dynamic> state, Map<String, dynamic> task, String now) {
    if (task['expenseStatus'] == 'pending') {
      final notifications = rows(state, 'notifications');
      final key = 'missing:${task['id']}';
      final existing = notifications.where((e) => e['dedupeKey'] == key).firstOrNull;
      if (existing == null) {
        notifications.add({'id': const Uuid().v5(Namespace.url.value, key), 'version': 1,
          'kind': 'missing_expense', 'title': 'Expense confirmation needed',
          'body': 'Add the expense for ${task['title']} or confirm no spending.',
          'taskId': task['id'], 'dedupeKey': key, 'readAt': null,
          'resolvedAt': null, 'dismissedAt': null, 'createdAt': now, 'updatedAt': now});
      } else if (existing['resolvedAt'] != null) {
        existing['resolvedAt'] = null;
        existing['readAt'] = null;
        existing['dismissedAt'] = null;
        existing['version'] = (existing['version'] as int? ?? 0) + 1;
        existing['updatedAt'] = now;
      }
    } else {
      for (final item in rows(state, 'notifications')) {
        if (item['taskId'] == task['id'] && item['kind'] == 'missing_expense' && item['resolvedAt'] == null) {
          item['resolvedAt'] = now;
          item['version'] = (item['version'] as int? ?? 0) + 1;
          item['updatedAt'] = now;
        }
      }
    }
  }
}

