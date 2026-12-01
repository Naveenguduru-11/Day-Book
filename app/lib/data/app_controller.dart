import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'api_client.dart';
import 'local_store.dart';
import 'offline_ledger.dart';
import 'reminder_service.dart';

final appProvider = ChangeNotifierProvider<AppController>((ref) => AppController());

class AppController extends ChangeNotifier {
  final ApiClient _api;
  final EncryptedLedgerStore _store;
  final ReminderService _reminders;
  final Uuid _uuid = const Uuid();
  OfflineLedger _ledger = OfflineLedger();
  Map<String, dynamic> _view = emptySnapshot();
  Future<void> _tail = Future.value();
  Future<void>? _initializing;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  Timer? _retryTimer;
  bool _disposed = false;
  bool initialized = false;
  bool busy = false;
  bool isOnline = true;
  String? error;
  Map<String, dynamic>? user;
  String? notificationTaskId;

  AppController({ApiClient? api, EncryptedLedgerStore? store, ReminderService? reminders})
      : _api = api ?? ApiClient(), _store = store ?? EncryptedLedgerStore(),
        _reminders = reminders ?? ReminderService();

  Map<String, dynamic> get preferences =>
    Map<String, dynamic>.from(_view['preferences'] as Map? ?? {});
  List<Map<String, dynamic>> records(String collection) =>
    (_view[collection] as List? ?? []).map((e) =>
      Map<String, dynamic>.from(e as Map)).toList();
  int get pendingCount => _ledger.queue.where((c) => c.status == 'pending').length;
  int get conflictCount => _ledger.queue.where((c) => c.status != 'pending').length;
  List<Map<String, dynamic>> get conflicts => _ledger.queue
    .where((c) => c.status != 'pending').map((c) => c.toJson()).toList();
  bool get authenticated => user != null;
  String? get notificationWarning => _reminders.warning;
  bool get notificationsAvailable => _reminders.available;
  String get syncLabel => busy ? 'Syncing…' : conflictCount > 0
    ? '$conflictCount changes need review' : pendingCount > 0
    ? '$pendingCount changes saved on this device' : isOnline ? 'All changes synced' : 'Offline · saved on this device';

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
  void _notify() { if (!_disposed) notifyListeners(); }
  void _project() { _view = _ledger.project(); _notify(); }
  void clearNotificationTarget() { notificationTaskId = null; }

  Future<void> initialize() => _initializing ??= _initialize();
  Future<void> _initialize() async {
    try {
      _reminders.onTask = (id) { notificationTaskId = id; _notify(); };
      await _reminders.initialize();
      await _api.restore();
      if (_api.session?['user'] is Map) {
        user = Map<String, dynamic>.from(_api.session!['user'] as Map);
        await _store.open(user!['id'] as String);
        _ledger = await _store.load(); _project();
      }
      _connectivity = Connectivity().onConnectivityChanged.listen((statuses) {
        final connected = statuses.any((e) => e != ConnectivityResult.none);
        isOnline = connected; _notify();
        if (connected && authenticated) unawaited(refresh());
      });
      _retryTimer = Timer.periodic(const Duration(seconds: 45), (_) {
        if (authenticated && !busy) unawaited(refresh());
      });
    } catch (e) { error = 'Could not open secure local storage. ${_message(e)}'; }
    initialized = true; _notify();
    if (authenticated) await refresh();
  }

  Future<void> login(String email, String password) =>
    _authenticate('/auth/login', {'email': email.trim(), 'password': password});
  Future<void> register(String name, String email, String password) =>
    _authenticate('/auth/register', {'name': name.trim(), 'email': email.trim(), 'password': password});
  Future<void> _authenticate(String path, Map<String, dynamic> body) => _serial(() async {
    busy = true; error = null; _notify();
    try {
      final response = Map<String, dynamic>.from(await _api.request('POST', path, body: body, auth: false) as Map);
      final nextUser = Map<String, dynamic>.from(response['user'] as Map);
      await _store.open(nextUser['id'] as String);
      final cached = await _store.load();
      await _api.setSession(response);
      user = nextUser; _ledger = cached; isOnline = true; _project();
      await _reminders.requestPermission();
      await _syncUnlocked();
    } catch (e) { error = _message(e); rethrow; }
    finally { busy = false; _notify(); }
  });

  Future<void> refresh() => _serial(() async {
    if (!authenticated || _disposed) return;
    busy = true; _notify();
    try { await _syncUnlocked(); }
    catch (e) {
      if (e is! ApiException || e.status == 0) isOnline = false;
      error = _message(e);
    } finally { busy = false; _notify(); }
  });

  Future<void> _syncUnlocked() async {
    final pending = _ledger.queue.where((c) => c.status == 'pending').toList();
    final acknowledged = <String>{};
    if (pending.isNotEmpty) {
      // Ordered commands retain their original ids across retries and restarts.
      // A response lost after commit can be retried without duplicating money.
      // A rejected change can affect linked records as well as its own record.
      // Later commands must not use versions derived from a change that failed.
      Set<String> affected(PendingCommand c) {
        final ids = <String>{c.recordId};
        if (c.type.startsWith('expense.')) {
          if (c.payload['taskId'] is String) ids.add(c.payload['taskId'] as String);
          for (final record in [
            ...OfflineLedger.rows(cloneMap(_ledger.snapshot), 'expenses'),
            ...records('expenses')
          ]) {
            if (record['id'] == c.recordId && record['taskId'] is String) {
              ids.add(record['taskId'] as String);
            }
          }
        }
        if (c.type == 'task.complete' && c.payload['expense'] is Map) {
          final expense = c.payload['expense'] as Map;
          if (expense['id'] is String) ids.add(expense['id'] as String);
        }
        if (c.type == 'task.delete') {
          for (final record in [
            ...OfflineLedger.rows(cloneMap(_ledger.snapshot), 'expenses'),
            ...records('expenses')
          ]) {
            if (record['taskId'] == c.recordId && record['id'] is String) {
              ids.add(record['id'] as String);
            }
          }
        }
        return ids;
      }
      final blocked = <String>{
        for (final c in _ledger.queue.where((c) => c.status != 'pending')) ...affected(c)
      };
      for (final command in pending) {
        final nestedExpense = command.payload['expense'];
        final dependencies = <String>{command.recordId,
          if (command.payload['taskId'] is String) command.payload['taskId'] as String,
          if (command.payload['goalId'] is String) command.payload['goalId'] as String,
          if (command.payload['categoryId'] is String) command.payload['categoryId'] as String,
          if (nestedExpense is Map && nestedExpense['categoryId'] is String)
            nestedExpense['categoryId'] as String};
        if (dependencies.any(blocked.contains)) {
          command.status = 'conflict';
          command.message = 'An earlier change to a related record needs review first.';
          blocked.addAll(affected(command));
          await _store.save(_ledger);
          _project();
          continue;
        }
        // Send in order. If a version conflicts, do not let a dependent next
        // version accidentally match and overwrite the concurrent server edit.
        final result = await _api.request('POST', '/sync',
          body: {'commands': [command.toWire()]}) as Map;
        final row = Map<String, dynamic>.from((result['results'] as List).single as Map);
        if (row['status'] == 'applied' || row['status'] == 'duplicate') {
          acknowledged.add(command.id);
        } else {
          command.status = row['status'] as String? ?? 'error';
          command.message = row['message'] as String? ?? 'Review this change against the latest saved record.';
          blocked.addAll(affected(command));
          // Persist each rejection immediately: a later network failure must not
          // make this edit look pending or project it as though it succeeded.
          await _store.save(_ledger);
          _project();
        }
      }
    }
    final snapshot = await _api.request('GET', '/snapshot') as Map;
    final canonical = Map<String, dynamic>.from(snapshot['data'] as Map);
    final next = OfflineLedger(snapshot: canonical,
      queue: _ledger.queue.where((c) => !acknowledged.contains(c.id)).toList());
    await _store.save(next);
    _ledger = next;
    if (canonical['user'] is Map) {
      user = Map<String, dynamic>.from(canonical['user'] as Map);
      await _api.setSession({..._api.session!, 'user': user});
    }
    isOnline = true; error = conflictCount > 0
      ? 'Some changes need review. Your original changes remain saved; no conflict has been overwritten.' : null;
    _project();
    await _reminders.schedule(preferences, records('tasks'));
  }

  Future<void> submit(String type, {String? recordId,
      Map<String, dynamic>? payload, int? baseVersion}) => _serial(() async {
    if (!authenticated) throw StateError('Sign in before saving changes.');
    final body = cloneMap(payload ?? {});
    final collection = typeCollections[type.split('.').first];
    final id = recordId ?? (type == 'preferences.update' ? preferences['id'] as String? : null) ?? _uuid.v4();
    final current = type == 'preferences.update' ? preferences :
      records(collection ?? '').where((e) => e['id'] == id).firstOrNull;
    if (type == 'task.complete' && body['action'] == 'expense') {
      final expense = Map<String, dynamic>.from(body['expense'] as Map? ?? {});
      expense['id'] ??= _uuid.v4(); body['expense'] = expense;
    }
    final command = PendingCommand(id: _uuid.v4(), type: type, recordId: id,
      payload: body, baseVersion: baseVersion ?? current?['version'] as int? ?? 0,
      createdAt: DateTime.now().toUtc().toIso8601String());
    try {
      OfflineLedger.validate(cloneMap(_view), command);
      final next = OfflineLedger(snapshot: _ledger.snapshot, queue: [..._ledger.queue, command]);
      // Durability precedes the optimistic view, including a crash between these steps.
      await _store.save(next); _ledger = next; error = null; _project();
      if (type == 'preferences.update' && body['notificationsEnabled'] == true) {
        await _reminders.requestPermission();
      }
      await _reminders.schedule(preferences, records('tasks'));
    } catch (e) { error = _message(e); _notify(); rethrow; }
    // Saving offline is successful; network failures must not discard the edit.
    try { await _syncUnlocked(); }
    catch (e) { if (e is! ApiException || e.status == 0) isOnline = false;
      error = 'Saved on this device. ${_message(e)}'; _notify(); }
  });

  Future<void> retryConflicts() => _serial(() async {
    for (final command in _ledger.queue.where((c) => c.status != 'pending')) {
      command.status = 'pending'; command.message = null;
    }
    // Never replace baseVersion with the server version: that would overwrite
    // another device's edit. An unresolved conflict needs discard and re-entry.
    await _store.save(_ledger);
    try { await _syncUnlocked(); } catch (e) { error = _message(e); _notify(); }
  });
  Future<void> discardConflict(String commandId) => _serial(() async {
    final selected = _ledger.queue.where((c) => c.id == commandId).firstOrNull;
    if (selected == null || selected.status == 'pending') return;
    final next = OfflineLedger(snapshot: _ledger.snapshot,
      queue: _ledger.queue.where((c) => c.id != commandId).toList());
    await _store.save(next); _ledger = next; _project();
  });

  Future<void> updateProfile(String name) => _serial(() async {
    final result = await _api.request('PATCH', '/profile', body: {'name': name.trim()}) as Map;
    user = Map<String, dynamic>.from(result['user'] as Map? ?? result);
    await _api.setSession({..._api.session!, 'user': user});
    await _syncUnlocked();
  });
  Future<void> logout() => _serial(() async {
    // Unsynced work stays encrypted in this account's separate cache and is
    // restored only after signing into the same account again.
    try { await _api.request('POST', '/auth/logout',
      body: {'refreshToken': _api.session?['refreshToken']}); } catch (_) {}
    await _api.setSession(null); await _store.close(); await _reminders.cancel();
    user = null; _ledger = OfflineLedger(); _view = emptySnapshot(); error = null; _notify();
  });
  Future<void> deleteAccount(String password) => _serial(() async {
    await _api.request('DELETE', '/profile', body: {'password': password});
    await _store.destroy(); await _api.setSession(null); await _reminders.cancel();
    user = null; _ledger = OfflineLedger(); _view = emptySnapshot(); error = null; _notify();
  });
  Future<void> forgotPassword(String email) async {
    await _api.request('POST', '/auth/forgot-password', body: {'email': email.trim()}, auth: false);
  }
  Future<void> resetPassword(String token, String password) async {
    await _api.request('POST', '/auth/reset-password', body: {'token': token, 'password': password}, auth: false);
  }
  Future<dynamic> getRemote(String path) => _serial(() async {
    if (pendingCount > 0) await _syncUnlocked();
    return _api.request('GET', path);
  });
  Future<List<int>> download(String path) => _serial(() async {
    if (pendingCount > 0) await _syncUnlocked();
    return (await _api.raw('GET', path)).bodyBytes;
  });
  String _message(Object e) => e is FormatException ? e.message
    : e is ApiException ? e.message : e is TimeoutException
      ? 'The server did not respond. Changes will retry automatically.'
      : 'Could not connect. Check your connection or server settings.';
  @override
  void dispose() {
    _disposed = true; _retryTimer?.cancel(); unawaited(_connectivity?.cancel());
    _api.close(); super.dispose();
  }
}

