import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'offline_ledger.dart';

abstract class LedgerPersistence {
  Future<OfflineLedger> load();
  Future<void> save(OfflineLedger ledger);
}

/// A single encrypted journal value atomically stores snapshot and command queue.
/// Each account has its own encryption key, never stored in the Hive database.
class EncryptedLedgerStore implements LedgerPersistence {
  static const secure = FlutterSecureStorage();
  static bool _hiveReady = false;
  Box<String>? _box;
  String? _keyName;

  Future<void> open(String userId) async {
    if (!_hiveReady) { await Hive.initFlutter('daybook'); _hiveReady = true; }
    await _box?.close();
    final account = base64UrlEncode(utf8.encode(userId)).replaceAll('=', '');
    _keyName = 'daybook_key_$account';
    var encoded = await secure.read(key: _keyName!);
    if (encoded == null) {
      encoded = base64UrlEncode(Hive.generateSecureKey());
      await secure.write(key: _keyName!, value: encoded);
    }
    _box = await Hive.openBox<String>('ledger_$account',
      encryptionCipher: HiveAesCipher(base64Url.decode(encoded)));
  }

  @override
  Future<OfflineLedger> load() async {
    final value = _box?.get('journal');
    return value == null ? OfflineLedger() : OfflineLedger.fromJson(
      Map<String, dynamic>.from(jsonDecode(value) as Map));
  }
  @override
  Future<void> save(OfflineLedger ledger) async {
    if (_box == null) throw StateError('Sign in before recording changes.');
    await _box!.put('journal', jsonEncode(ledger.toJson()));
    await _box!.flush();
  }
  Future<void> close() async { await _box?.close(); _box = null; }
  Future<void> destroy() async {
    await _box?.deleteFromDisk(); _box = null;
    if (_keyName != null) await secure.delete(key: _keyName!);
  }
}
