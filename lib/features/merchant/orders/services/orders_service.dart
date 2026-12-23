import 'package:wissal/core/services/pending_calls.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/order_model.dart';
import 'package:wissal/core/services/app_cache.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'dart:async';
import 'package:wissal/core/services/local_storage.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';

class OrdersService {
  static final _db = FirebaseFirestore.instance;

  static void _assertMerchantSession(String merchantId) {
    final cleanMerchantId = merchantId.trim();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? AppStorage.userId;

    if (uid == null ||
        uid.isEmpty ||
        cleanMerchantId.isEmpty ||
        uid != cleanMerchantId) {
      throw StateError('جلسة التاجر غير صالحة');
    }
  }

  /// 🚀 تنفيذ آمن للمعاملات مع ترك إدارة المهلة لمحرك Firestore داخلياً لمنع تعارض الـ Completer
  static Future<T> runContentionSafeTransaction<T>(
    Future<T> Function(Transaction tx) action,
  ) async {
    return _db.runTransaction<T>(action);
  }

// ════════════════════════════════════════
  // استلام السائق للطلب (عبر السيرفر حصراً)
  // ════════════════════════════════════════
// ✅ عقد برمجي موثق ومطابق للسيرفر: يتم التحقق من السائق عبر سياق المصادقة السحابي
  static Future<void> assignOrderToDriver({
    required String orderId,
  }) async {
    final cleanOrderId = orderId.trim();
    if (cleanOrderId.isEmpty) throw ArgumentError('معرّف الطلب غير صالح');

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('assignOrderToDriver',
            options:
                HttpsCallableOptions(timeout: const Duration(seconds: 15)));

    await callable.call({'orderId': cleanOrderId});
  }

  // ════════════════════════════════════════
  // تأكيد تسليم السائق للطلب واعتماد الأرباح والتوقيع سحابياً
  // ════════════════════════════════════════
  static Future<void> deliverOrderByDriver({
    required String orderId,
    String? signatureUrl,
  }) async {
    final cleanOrderId = orderId.trim();
    if (cleanOrderId.isEmpty) throw ArgumentError('معرّف الطلب غير صالح');

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('deliverOrderByDriver',
            options:
                HttpsCallableOptions(timeout: const Duration(seconds: 25)));

    await callable.call({
      'orderId': cleanOrderId,
      'signatureData': signatureUrl,
    });
  }

  /// إبلاغ الإدارة بتعذر التسليم أو وجود مشكلة ميدانية من قبل السائق
  static Future<void> reportDeliveryIssue({
    required String orderId,
    required String reason,
    String? notes,
  }) async {
    final cleanOrderId = orderId.trim();
    if (cleanOrderId.isEmpty) throw ArgumentError('معرّف الطلب غير صالح');

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('reportDeliveryIssue',
            options:
                HttpsCallableOptions(timeout: const Duration(seconds: 15)));

    await callable.call({
      'orderId': cleanOrderId,
      'reason': reason.trim(),
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
  }

// ════════════════════════════════════════
// تقديم طلب جديد (عبر السيرفر حصراً)
// ════════════════════════════════════════
  static Future<OrderModel> placeOrder({
    required String merchantId,
    required List<Map<String, dynamic>> items,
    required double expectedTotal,
    String? notes,
    Map<String, dynamic>? extraData,
    String? orderId,
  }) async {
    final cleanMerchantId = merchantId.trim();
    _assertMerchantSession(cleanMerchantId);

    final data = await PendingCalls.send(
        'placeOrder',
        {
          'items': items,
          'expectedTotal': expectedTotal,
          'notes': notes?.trim(),
          'extraData': extraData,
        },
        id: orderId);
    final orderMap = Map<String, dynamic>.from(data['order'] as Map);
    final createdOrder = OrderModel.fromJson(orderMap);

    try {
      await AppCache.instance.invalidateProducts();
    } catch (_) {}

    return createdOrder;
  }

  // ════════════════════════════════════════
  // مراقبة طلب واحد (Realtime)
  // ════════════════════════════════════════
  static Stream<OrderModel?> watchOrder(String orderId) {
    return _db.collection('orders').doc(orderId).snapshots().map(
          (d) =>
              d.exists ? OrderModel.fromJson({...d.data()!, 'id': d.id}) : null,
        );
  }

// ════════════════════════════════════════
  // مراقبة كل طلبات التاجر (Realtime)
  // ════════════════════════════════════════
  static Stream<List<OrderModel>> watchMerchantOrders(String merchantId) {
    return _db
        .collection('orders')
        .where('merchant_id', isEqualTo: merchantId)
        .where('financial_safe', isEqualTo: true)
        .orderBy('created_at', descending: true)
        .limit(100)
        .snapshots(includeMetadataChanges: false)
        .map((snap) {
      return snap.docs
          .map((d) => OrderModel.fromJson({...d.data(), 'id': d.id}))
          .toList();
    });
  }

  // ════════════════════════════════════════
  // مراقبة طلبات التاجر بحالات محددة (محمية معمارياً من انهيار الفهارس)
  // ════════════════════════════════════════
  static Query<Map<String, dynamic>> merchantHistoryQuery(
    String merchantId, {
    List<String> statuses = const ['delivered', 'returned', 'return_requested'],
  }) {
    return _db
        .collection('orders')
        .where('merchant_id', isEqualTo: merchantId)
        .where('financial_safe', isEqualTo: true)
        .where('status', whereIn: statuses)
        .orderBy('created_at', descending: true);
  }

  static Stream<List<OrderModel>> watchMerchantOrdersByStatuses(
    String merchantId,
    List<String> statuses,
  ) {
    if (statuses.isEmpty) return const Stream.empty();
    return merchantHistoryQuery(merchantId,
            statuses: statuses.take(30).toList())
        .limit(200)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => OrderModel.fromJson({...doc.data(), 'id': doc.id}))
            .toList());
  }

  static Stream<List<Map<String, dynamic>>> watchMerchantReturns(
      String merchantId) {
    return merchantReturnsQuery(merchantId).limit(100).snapshots().map(
          (snapshot) => snapshot.docs
              .map((doc) => {...doc.data(), 'id': doc.id})
              .toList(),
        );
  }

  static Query<Map<String, dynamic>> merchantReturnsQuery(String merchantId) {
    return _db
        .collection('order_returns')
        .where('merchant_id', isEqualTo: merchantId)
        .orderBy('created_at', descending: true);
  }

  // Both the merchant and the order are required for a scoped return query.
  static Stream<List<Map<String, dynamic>>> watchOrderReturns(String orderId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty || uid != AppStorage.userId) {
      return Stream.error(FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unauthenticated',
      ));
    }
    return _db
        .collection('order_returns')
        .where('merchant_id', isEqualTo: uid)
        .where('order_id', isEqualTo: orderId)
        .snapshots()
        .map((snapshot) {
      final rows =
          snapshot.docs.map((doc) => {...doc.data(), 'id': doc.id}).toList();
      rows.sort((a, b) => AppDateParser.parse(b['created_at'])
          .compareTo(AppDateParser.parse(a['created_at'])));
      return rows;
    });
  }

  static Future<List<Map<String, dynamic>>> getOrderItems(
    String orderId, {
    Source source = Source.serverAndCache,
  }) async {
    final snap = await _db
        .collection('order_items')
        .where('order_id', isEqualTo: orderId)
        .get(GetOptions(source: source))
        .timeout(const Duration(seconds: 15));
    return snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
  }

  /// جلب سجل الطلبات المسلمة للسائق مفروزة زمنياً ونظيفة معمارياً
  static Future<List<Map<String, dynamic>>> getDriverHistory(
      String driverId) async {
    if (driverId.isEmpty) return [];
    final snap = await _db
        .collection('orders')
        .where('driver_id', isEqualTo: driverId)
        .where('financial_safe', isEqualTo: true)
        .where('status', isEqualTo: 'delivered')
        .orderBy('created_at', descending: true)
        .limit(100)
        .get(const GetOptions(source: Source.serverAndCache));
    final docs = snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
    docs.sort((a, b) {
      final dateA = AppDateParser.parse(a['delivered_at'] ?? a['created_at']);
      final dateB = AppDateParser.parse(b['delivered_at'] ?? b['created_at']);
      return dateB.compareTo(dateA);
    });
    return docs;
  }

  // ════════════════════════════════════════
  // جلب الطلبات حسب الحالة — فرز بالذاكرة لمنع FAILED_PRECONDITION
  // ════════════════════════════════════════
  static Future<List<Map<String, dynamic>>> getOrdersByStatus({
    required String merchantId,
    required String status,
  }) async {
    final snap = await _db
        .collection('orders')
        .where('merchant_id', isEqualTo: merchantId)
        .where('financial_safe', isEqualTo: true)
        .where('status', isEqualTo: status)
        .orderBy('created_at', descending: true)
        .limit(200)
        .get(const GetOptions(source: Source.serverAndCache));
    final list = snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
    list.sort((a, b) {
      final aDate = a['created_at'] is Timestamp
          ? (a['created_at'] as Timestamp).toDate()
          : DateTime(2000);
      final bDate = b['created_at'] is Timestamp
          ? (b['created_at'] as Timestamp).toDate()
          : DateTime(2000);
      return bDate.compareTo(aDate);
    });
    return list;
  }

  // ════════════════════════════════════════
  // جلب الطلبات متعددة الحالات دفعةً واحدة
  // ════════════════════════════════════════
  static Future<List<Map<String, dynamic>>> getOrdersByStatuses({
    required String merchantId,
    required List<String> statuses,
  }) async {
    if (statuses.isEmpty) return [];

    final statusGroups = <List<String>>[
      for (var i = 0; i < statuses.length; i += 30)
        statuses.skip(i).take(30).toList(),
    ];
    final snapshots = await Future.wait(statusGroups.map((group) {
      return _db
          .collection('orders')
          .where('merchant_id', isEqualTo: merchantId)
          .where('financial_safe', isEqualTo: true)
          .where('status', whereIn: group)
          .orderBy('created_at', descending: true)
          .limit(200)
          .get(const GetOptions(source: Source.serverAndCache));
    }));
    final docsById = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final snap in snapshots) {
      for (final doc in snap.docs) {
        docsById[doc.id] = doc;
      }
    }
    final list = docsById.values.map((d) => {...d.data(), 'id': d.id}).toList();
    list.sort((a, b) {
      final aDate = a['created_at'] is Timestamp
          ? (a['created_at'] as Timestamp).toDate()
          : DateTime(2000);
      final bDate = b['created_at'] is Timestamp
          ? (b['created_at'] as Timestamp).toDate()
          : DateTime(2000);
      return bDate.compareTo(aDate);
    });
    return list.take(200).toList();
  }

// ════════════════════════════════════════
  // إرسال طلب إرجاع (معالجة سحابية آمنة وموثقة 100%)
  // ════════════════════════════════════════
  static Future<void> submitReturns({
    required String orderId,
    required List<Map<String, dynamic>> itemsToReturn,
    required String merchantId,
    String? storeName,
    String? contact,
    double? latitude,
    double? longitude,
    required String reason,
  }) async {
    final cleanOrderId = orderId.trim();
    final cleanMerchantId = merchantId.trim();
    final cleanReason = reason.trim();

    if (cleanOrderId.isEmpty) {
      throw ArgumentError('معرّف الطلب غير صالح');
    }
    if (cleanMerchantId.isEmpty) {
      throw ArgumentError('معرّف التاجر غير صالح');
    }
    _assertMerchantSession(cleanMerchantId);

    if (itemsToReturn.isEmpty) {
      throw ArgumentError('يجب تحديد عنصر واحد على الأقل للإرجاع');
    }
    if (cleanReason.isEmpty) {
      throw ArgumentError('سبب الإرجاع مطلوب');
    }

    // 🚀 استدعاء الدالة السحابية الآمنة لمعالجة الطلب في السيرفر
    final callable =
        FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
      'submitReturnRequest',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 25)),
    );

    try {
      await callable.call({
        'orderId': cleanOrderId,
        'itemsToReturn': itemsToReturn,
        'storeName': storeName?.trim(),
        'contact': contact?.trim(),
        'latitude': latitude,
        'longitude': longitude,
        'reason': cleanReason,
      });
    } on FirebaseFunctionsException catch (e) {
      throw StateError(e.message ?? 'فشل تقديم طلب الإرجاع من الخادم');
    }
  }

// ════════════════════════════════════════
// إلغاء الطلب واسترجاع المخزون (عبر السيرفر حصراً)
// ════════════════════════════════════════
  static Future<void> cancelOrder(
    String orderId,
    String merchantId,
  ) async {
    final cleanOrderId = orderId.trim();
    _assertMerchantSession(merchantId.trim());

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('cancelOrder',
            options:
                HttpsCallableOptions(timeout: const Duration(seconds: 15)));

    await callable.call({'orderId': cleanOrderId});
    await AppCache.instance.invalidateProducts();
  }
}
