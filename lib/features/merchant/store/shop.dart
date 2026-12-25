import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../../core/constants/app_adaptive_colors.dart';
import '../../../core/utils/ledger_money.dart';
import '../../../core/utils/arabic_normalizer.dart';
import '../ledger/screens/ledger_home_screen.dart';
import '../products/screens/refill_screen.dart';
import '../products/services/live_catalog.dart';
import '../products/services/products_service.dart';
import '../products/widgets/product_details_sheet.dart';
import '../widgets/search_results_view.dart';
import 'privacy.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as speech;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/models/product_unit.dart';
import '../cart/providers/cart_provider.dart';
import '../cart/models/cart_item_model.dart';
import '../cart/screens/cart_screen.dart';
import '../orders/models/order_model.dart';
import '../orders/services/orders_service.dart' show OrdersService;
import '../../../core/services/realtime_hub.dart' show merchantOrdersProvider, merchantOrdersFailureProvider;
import '../../../core/services/catalog_service.dart' show productsProvider;
import 'dart:math' as math;

part 'desk.dart';
part 'register.dart';
part 'stock.dart';
part 'insights.dart';
part 'team.dart';
part 'zaza.dart';
part 'commands.dart';
part 'operations.dart';

typedef RowData = Map<String, dynamic>;
RowData obj(dynamic raw) => raw is RowData
    ? raw
    : raw is Map
        ? Map<String, dynamic>.from(raw)
        : {};
List<RowData> rows(dynamic raw) => raw is List ? raw.map(obj).toList() : [];
int val(dynamic v) => v is num ? v.round() : 0;
String money(dynamic v) => ledgerMoney(val(v) / 100);
String digits(String s) =>
    ArabicNormalizer.normalizeDigits(s.trim()).replaceAll('٫', '.');
int? amount(String s) {
  final v = digits(s);
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(v)) return null;
  final parts = v.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}

String iso(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime sanaa(int at) => DateTime.fromMillisecondsSinceEpoch(at, isUtc: true)
    .add(const Duration(hours: 3));
String stamp(dynamic at) =>
    sanaa(val(at)).toIso8601String().substring(0, 16).replaceFirst('T', ' ');
String dayNow() => iso(sanaa(DateTime.now().millisecondsSinceEpoch));
String newId() =>
    FirebaseFirestore.instance.collection('retail_shops').doc().id;
Future<RowData> request(RowData data) async {
  final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
      .httpsCallable('merchantDesk',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 24)))
      .call(data);
  return obj(jsonDecode(jsonEncode(result.data)));
}

String explain(Object e) {
  if (e is StateError) return e.message;
  if (e is FirebaseFunctionsException) {
    if (e.code == 'not-found')
      return 'خدمة المتجر غير متاحة. راجع نشر merchantDesk.';
    if (e.code == 'permission-denied')
      return 'لا توجد صلاحية لهذا المتجر. راجع المالك.';
    if (e.message != null && RegExp('[ء-ي]').hasMatch(e.message!))
      return e.message!;
  }
  return 'تعذّر الاتصال بالمتجر. تحقق من الإنترنت وأعد المحاولة.';
}

const _safe = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true));
final shopProvider = ChangeNotifierProvider.autoDispose<Shop>((ref) {
  final shop=Shop();
  ref.listen(merchantOrdersProvider,(previous,next){
    if(shop.own && shop.ready && next.any((o)=>const {'delivered','returned','return_requested'}.contains(o['status']))){
      shop.scheduleStockRefresh();
    }
  });
  return shop;
});

class Shop extends ChangeNotifier with WidgetsBindingObserver {
  Timer? _stockRefresh;
  void scheduleStockRefresh(){
    final g=generation;
    _stockRefresh?.cancel();
    _stockRefresh=Timer(const Duration(seconds:5),(){
      if(!valid(g) || !own || !ready)return;
      if(busy){scheduleStockRefresh();return;}
      if(queue.isEmpty) unawaited(refresh());
    });
  }
  String uid = '', owner = '', warning = '', status = '';
  bool busy = false, offline = false, closed = false, ready = false;
  RowData data = {};
  final savings = <String, int>{};
  Future<void> _watchPrices(int g) async {
    if (!own || !valid(g)) return;
    final watches = catalog
        .where((i) => i['product'] != null && val(i['target']) > 0)
        .toList();
    if (watches.isEmpty) {
      savings.clear();
      return;
    }
    try {
      final fresh =
          await readLiveCatalog(watches.map((i) => i['product'] as String));
      if (!valid(g) || !own || offline) return;
      final live = {
        for (final m in fresh)
          if (m['is_deleted'] != true && m['is_active'] != false)
            m['id']: ProductModel.fromMap(m)
      };
      savings.clear();
      for (final i in watches) {
        final p = live[i['product']];
        if (p == null) continue;
        final vid = i['variant'];
        final v = p.variants.where((v) => v.id == vid).firstOrNull;
        if (vid != '' && vid != 'base_default' && v == null) continue;
        final u = (v?.units ?? p.units)
            .where((u) => u.label == i['pack'] && u.qty == i['per'])
            .firstOrNull;
        if (u == null || (v?.stock ?? p.baseStock) <= 0) continue;
        final price = (u.price * 100).round();
        if (price <= val(i['target']))
          savings[i['name']] = val(i['purchasePack']) - price;
      }
      paint();
    } catch (_) {
      if (valid(g)) {
        savings.clear();
        paint();
      }
    }
  }

  // Drafts are never submitted as part of the offline queue.
  final drafts = <Map<String,int>>[];
  List<RowData> _queue = [];
  List<RowData> get queue => _queue;
  final _reserved = <Object?,int>{};
  set queue(List<RowData> next) {
    _queue = next;
    _reserved.clear();
    for(final op in next){
      if(op['error']!=null)continue;
      for(final line in rows(op['lines'])){
        final id=line['id'];
        _reserved[id]=(_reserved[id]??0)+val(line['qty']);
      }
    }
  }
  StreamSubscription<User?>? _auth;
  StreamSubscription<List<ConnectivityResult>>? _net;
  Timer? _retry;
  int generation = 0;
  String get scope =>
      'retail_v1_' + base64Url.encode(utf8.encode(jsonEncode([uid, owner])));
  RowData get shift => obj(data['shift']);
  bool get own => uid.isNotEmpty && owner == uid;
  bool get opened => shift['open'] == true;
  RowData get roles => obj(data['roles']);
  Object? _source;
  List<RowData> _catalog = const [];
  List<RowData> get catalog {
    final source = data['items'];
    if (!identical(_source,source)) {
      _source=source;
      _catalog=rows(source);
    }
    return _catalog;
  }
  List<RowData> get needs => rows(data['needs']);
  List<RowData> get people => rows(data['people']);
  List<RowData> get log => rows(data['log']);
  List<RowData> get days => rows(data['days']);
  String get today => data['today'] ?? dayNow();
  RowData day(String d) => days.where((r) => r['id'] == d).firstOrNull ?? {};
  List<RowData> get due => people
      .where((p) =>
          val(p['balance']) > 0 &&
          (p['due'] ?? '') != '' &&
          (p['due'] as String).compareTo(today) <= 0)
      .toList();
  List<RowData> get low =>
      catalog.where((i) => available(i) <= val(i['low'])).toList();
  int available(RowData i) {
    final q = val(i['qty'])-(_reserved[i['id']]??0);
    return q < 0 ? 0 : q;
  }

  bool valid(int g) =>
      !closed &&
      g == generation &&
      uid.isNotEmpty &&
      FirebaseAuth.instance.currentUser?.uid == uid;
  void paint() {
    if (!closed) notifyListeners();
  }

  Shop() {
    WidgetsBinding.instance.addObserver(this);
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (uid == user?.uid) return;
      uid = user?.uid ?? '';
      unawaited(switchTo(uid));
    });
    _net = Connectivity().onConnectivityChanged.listen((result) {
      if (!busy &&
          ready &&
          (offline || queue.isNotEmpty) &&
          result.any((r) => r != ConnectivityResult.none)) refresh();
    }, onError: (_) {});
    _retry = Timer.periodic(const Duration(minutes: 2), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !busy &&
          ready &&
          (queue.any((q) => q['error'] == null) || today != dayNow()))
        refresh();
    });
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ready &&
        !busy &&
        (offline ||
            queue.isNotEmpty ||
            DateTime.now().millisecondsSinceEpoch - val(data['fetched']) >
                60000)) refresh();
  }

  @override
  void dispose() {
    closed = true;
    _auth?.cancel();
    _net?.cancel();
    _stockRefresh?.cancel();
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> switchTo(String target) async {
    final g = ++generation;
    savings.clear();
    drafts.clear();
    _source=null;
    _catalog=const [];
    owner = target;
    warning = '';
    status = '';
    data = {};
    queue = [];
    busy = true;
    ready = false;
    offline = false;
    paint();
    if (!valid(g)) {
      busy = false;
      return;
    }
    try {
      final pending = await _safe.read(key: scope + '_pending');
      if (!valid(g)) return;
      queue = pending == null ? [] : rows(jsonDecode(pending));
      if (own) {
        final cache = await _safe.read(key: scope + '_board');
        if (!valid(g)) return;
        if (cache != null) {
          data = obj(jsonDecode(cache));
          offline = true;
          paint();
        }
      }
      ready = true;
      await _sync(g);
    } catch (e) {
      if (valid(g)) warning = explain(e);
    } finally {
      if (valid(g)) {
        busy = false;
        paint();
      }
    }
  }

  Future<void> refresh() async {
    if (busy || !valid(generation)) return;
    if (!ready) return switchTo(owner);
    final g = generation;
    busy = true;
    paint();
    try {
      await _sync(g);
    } catch (e) {
      if (valid(g)) warning = explain(e);
    } finally {
      if (valid(g)) {
        busy = false;
        paint();
      }
    }
  }

  Future<void> _sync(int g) async {
    if (!valid(g)) return;
    warning = '';
    try {
      final delta = await _flush(g);
      if (!valid(g)) return;
      if (delta != null &&
          data.isNotEmpty &&
          delta['today'] == today &&
          !offline) {
        _applyUpdate(delta);
        await _cache();
        return;
      }
      final shop = owner;
      final b = await request({'kind': 'board', 'owner': shop});
      while (valid(g) && b['cursor'] != '') {
        final next = await request(
            {'kind': 'board', 'owner': shop, 'cursor': b['cursor']});
        (b['items'] as List).addAll(next['items']);
        b['cursor'] = next['cursor'];
      }
      if (!valid(g)) return;
      b['fetched'] = DateTime.now().millisecondsSinceEpoch;
      data = b;
      if(b["syncing"]==true && own) scheduleStockRefresh();
      offline = false;
      unawaited(_watchPrices(g));
      // Only the owner may keep a cross-session catalog on this device.
      await _cache();
    } catch (e) {
      if (!valid(g)) return;
      offline = true;
      if (e is FirebaseFunctionsException &&
          ['unauthenticated', 'permission-denied'].contains(e.code)) {
        data = {};
        await _safe.delete(key: scope + '_board');
      }
      rethrow;
    }
  }

  Future<void> more(String type) async {
    if (busy) return;
    final g = generation;
    busy = true;
    paint();
    try {
      final items = rows(data[type]);
      final res = await request(
          {'kind': type, 'owner': owner, 'cursor': items.last['id']});
      if (!valid(g)) return;
      final next = rows(res['list']);
      final seen = items.map((i) => i['id']).toSet();
      data[type] = [...items, ...next.where((v) => seen.add(v['id']))];
      data[type == 'people'
          ? 'morePeople'
          : type == 'log'
              ? 'moreLog'
              : 'moreNeeds'] = next.length ==
          (type == 'people'
              ? 150
              : type == 'log'
                  ? 40
                  : 100);
    } catch (e) {
      if (valid(g)) warning = explain(e);
    } finally {
      if (valid(g)) {
        busy = false;
        paint();
      }
    }
  }

  Future<void> _persist(List<RowData> updated, int g) async {
    if (!valid(g)) throw StateError('تغيّر الحساب');
    await _safe.write(key: scope + '_pending', value: jsonEncode(updated));
    if (!valid(g)) throw StateError('تغيّر الحساب');
    queue = updated;
  }

  Future<RowData?> _flush(int g) async {
    RowData? delta;
    final short = queue.length == 1 &&
        queue.first['kind'] == 'sale' &&
        queue.first['fast'] == true;
    for (final item in List.of(queue)) {
      if (!valid(g)) return null;
      if (item.containsKey('error')) continue;
      try {
        final response = await request(item);
        if (short && response['update'] != null)
          delta = obj(response['update']);
      } on FirebaseFunctionsException catch (e) {
        if (![
          'invalid-argument',
          'failed-precondition',
          'already-exists',
          'out-of-range',
          'permission-denied'
        ].contains(e.code)) rethrow;
        await _persist([
          for (final x in queue)
            if (x == item) {...x, 'error': explain(e)} else x
        ], g);
        continue;
      }
      await _persist([...queue]..remove(item), g);
    }
    return delta;
  }

  void _applyUpdate(RowData u) {
    final fresh = {for (final i in rows(u['items'])) i['id']: i};
    data['items'] = [for (final i in catalog) fresh[i['id']] ?? i];
    data['shift'] = u['shift'];
    data['roles'] = u['roles'];
    if (!own && roles['credit'] != true) data['people'] = [];
    if (own) {
      data['days'] = [u['day'], ...days.where((d) => d['id'] != today)];
      data['best'] = u['best'];
      data['profit'] = u['profit'];
      if (log.length >= 40) data['moreLog'] = true;
      data['log'] = [u['entry'], ...log.take(39)];
      if (u['customer'] != null)
        data['people'] = [
          for (final p in people)
            if (p['id'] == u['customer']) {...p, 'balance': u['balance']} else p
        ];
    }
  }

  Future<void> _cache() async {
    if (!own) return;
    final compact = {...data, 'log': [], 'staff': []};
    await _safe.write(key: scope + '_board', value: jsonEncode(compact));
  }

  Future<void> removeFailure(RowData op) async {
    if (busy || op['error'] == null) return;
    final g = generation;
    busy = true;
    paint();
    try {
      await _persist([...queue]..remove(op), g);
    } catch (e) {
      if (valid(g)) warning = explain(e);
    } finally {
      if (valid(g)) {
        busy = false;
        paint();
      }
    }
  }

  // A successful local sale means a durable intent. Display confirmation separately.
  Future<bool> post(String kind, RowData details) async {
    if (!ready || busy || !valid(generation)) {
      status = 'انتظر اكتمال التحديث';
      return false;
    }
    if (kind != 'sale' && queue.isNotEmpty) {
      status = 'راجع العمليات المعلّقة أولاً';
      return false;
    }
    if (kind != 'sale' && offline) {
      status = 'حدّث الاتصال لإتمام هذه العملية';
      return false;
    }
    final g = generation;
    busy = true;
    status = '';
    paint();
    final id = newId();
    final body = {
      ...details,
      'owner': owner,
      'operationId': id,
      'kind': kind,
      if (kind == 'sale') 'fast': !offline && queue.isEmpty,
      'clientTime': DateTime.now().millisecondsSinceEpoch
    };
    bool stored = false;
    try {
      await _persist([...queue, body], g);
      stored = true;
      if (!offline || kind != 'sale') await _sync(g);
    } catch (e) {
      if (!valid(g)) return false;
      warning = explain(e);
      if (!stored) {
        status = 'تعذّر حفظ العملية على الجهاز. لم تُرسل.';
        return false;
      }
    } finally {
      if (valid(g)) {
        busy = false;
        paint();
      }
    }
    if (!valid(g)) return false;
    final current = queue.where((x) => x['operationId'] == id).firstOrNull;
    if (current?['error'] != null) {
      status = current!['error'];
      if (queue.length == 1) await removeFailure(current);
      return false;
    }
    if (kind == 'close' && current == null) drafts.clear();
    status = current != null
        ? 'محفوظ على الجهاز بانتظار التأكيد. لا تُعد الإدخال.'
        : 'تم التأكيد • ' + id.substring(id.length - 6);
    return true;
  }
}
