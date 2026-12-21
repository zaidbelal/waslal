import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'connectivity_service.dart';

/// Persists the intent before the first network attempt. Only ledger entries
/// are replayed automatically. Other operations require explicit user action.
class PendingCalls {
  static const _storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static const _ledger = 'recordLedgerTransaction';
  static final changed = ValueNotifier<int>(0);
  static final _running = <String, Future<Map<String, dynamic>>>{};
  static final _busy = <String>{};
  static String get _uid {
    final id = FirebaseAuth.instance.currentUser?.uid;
    if (id == null || id.isEmpty) throw StateError('يلزم تسجيل الدخول');
    return id;
  }

  static String _hash(Object value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();
  static String _prefix(String uid) => 'wissal_pending_v1_${_hash(uid)}_';
  static bool uncertain(Object e) =>
      e is TimeoutException ||
      ConnectivityHelper.isNetworkException(e) ||
      e is FirebaseFunctionsException &&
          !{
            'invalid-argument',
            'failed-precondition',
            'permission-denied',
            'not-found',
            'out-of-range',
            'already-exists',
            'unauthenticated'
          }.contains(e.code);

  static String newId() =>
      FirebaseFirestore.instance.collection('merchant_ledger_entries').doc().id;
  static Future<Map<String, dynamic>> send(
      String name, Map<String, dynamic> body,
      {String? id, String? label}) async {
    final uid = _uid;
    final key =
        '${_prefix(uid)}${_hash([name, body, if (name == _ledger) id])}';
    if (_running.containsKey(key)) return _running[key]!;
    final task = _prepare(key, uid, name, body, id, label);
    _running[key] = task;
    try {
      return await task;
    } finally {
      _running.remove(key);
    }
  }

  static Future<Map<String, dynamic>> _prepare(String key, String uid,
      String name, Map<String, dynamic> body, String? id, String? label) async {
    final old = await _storage.read(key: key);
    final idField = name == _ledger
        ? 'transactionId'
        : name == 'placeOrder'
            ? 'orderId'
            : 'operationId';
    final entry = old != null
        ? Map<String, dynamic>.from(jsonDecode(old) as Map)
        : <String, dynamic>{
            'name': name,
            'uid': uid,
            'label': label,
            'at': DateTime.now().toUtc().toIso8601String(),
            'data': {
              ...body,
              idField:
                  id ?? FirebaseFirestore.instance.collection('orders').doc().id
            },
          };
    if (old == null) {
      await _storage.write(key: key, value: jsonEncode(entry));
      changed.value++;
    }
    return _deliver(key, entry, background: false);
  }

  static Future<Map<String, dynamic>> _deliver(
      String key, Map<String, dynamic> entry,
      {required bool background}) async {
    final ledger = entry['name'] == _ledger;
    if (entry['uid'] != _uid) throw StateError('تغير الحساب');
    final name = entry['name'] as String;
    try {
      final fn = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable(
              name,
              options: HttpsCallableOptions(
                  timeout: Duration(seconds: ledger ? 12 : 35)));
      final response = await fn.call(entry['data']);
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['success'] != true) throw StateError('لم يصل تأكيد الحفظ');
      try {
        await _storage.delete(key: key);
        changed.value++;
      } catch (_) {
        // A successful server receipt is authoritative. Replaying its ID is safe.
      }
      return data;
    } catch (e) {
      if (ledger && uncertain(e)) return {'pending': true};
      if (!uncertain(e) && e is FirebaseFunctionsException) {
        if (ledger && background) {
          entry['error'] = e.message ?? 'راجع هذا القيد';
          await _storage.write(key: key, value: jsonEncode(entry));
        } else {
          await _storage.delete(key: key);
        }
        changed.value++;
      }
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> ledgerQueue() async {
    final uid = _uid;
    final all = await _storage.readAll();
    final result = <Map<String, dynamic>>[];
    for (final e in all.entries.where((e) => e.key.startsWith(_prefix(uid)))) {
      final row = Map<String, dynamic>.from(jsonDecode(e.value) as Map);
      if (row['name'] == _ledger && row['uid'] == uid)
        result.add({...row, 'key': e.key});
    }
    result.sort((a, b) => (a['at'] as String).compareTo(b['at'] as String));
    return result;
  }

  static Future<void> sync({bool includeRejected = false}) async {
    final uid = _uid;
    if (!_busy.add(uid)) return;
    try {
      for (final row in await ledgerQueue()) {
        final key = row.remove('key') as String;
        if (_running.containsKey(key) ||
            (!includeRejected && row['error'] != null)) continue;
        if (_uid != uid) break;
        if (await _storage.read(key: key) == null || _running.containsKey(key))
          continue;
        final task = _deliver(key, row, background: true);
        _running[key] = task;
        try {
          if ((await task)['pending'] == true) break;
        } on FirebaseFunctionsException catch (e) {
          if (uncertain(e)) break;
        } finally {
          _running.remove(key);
        }
      }
    } finally {
      _busy.remove(uid);
    }
  }

  static Future<void> clearRejected(String key) async {
    if (!key.startsWith(_prefix(_uid)) || _running.containsKey(key)) return;
    final raw = await _storage.read(key: key);
    if (raw != null && jsonDecode(raw)['error'] != null) {
      await _storage.delete(key: key);
      changed.value++;
    }
  }
}
