import 'package:wissal/core/utils/firestore_feedback.dart';
import 'package:wissal/core/utils/ledger_money.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_radius.dart';
import '../../../../../core/services/local_storage.dart';
import '../../../orders/models/order_model.dart';
import '../../../orders/services/orders_service.dart';
import '../../../invoice/invoice_screen.dart';
import '../../../invoice/return_invoice_screen.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';

class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({super.key});

  @override
  ConsumerState<HistoryTab> createState() => _HistoryTabState();
}

typedef _HistoryDoc = DocumentSnapshot<Map<String, dynamic>>;
typedef _HistoryPage<T> = ({List<T> rows, _HistoryDoc? last});

class _HistoryTabState extends ConsumerState<HistoryTab> {
  static const _ordersLimit = 200;
  static const _returnsLimit = 100;
  static const _pageSize = 50;
  int _generation = 0;
  String? _uid;
  late Stream<_HistoryPage<OrderModel>> _orders;
  late Stream<_HistoryPage<ReturnInvoiceModel>> _returns;
  _HistoryDoc? _olderOrderCursor;
  _HistoryDoc? _olderReturnCursor;
  final _olderOrders = <String, OrderModel>{};
  final _olderReturns = <String, ReturnInvoiceModel>{};
  bool _hasMoreOrders = true, _hasMoreReturns = true;
  bool _isLoadingMore = false;
  String? _loadMoreError;

  _HistoryPage<T> _decode<T>(
    QuerySnapshot<Map<String, dynamic>> page,
    T Function(Map<String, dynamic>) parse,
  ) {
    return (
      rows: [
        for (final d in page.docs) parse({...d.data(), 'id': d.id})
      ],
      last: page.docs.lastOrNull,
    );
  }

  void _subscribe(String uid) {
    _uid = uid;
    _generation++;
    _olderOrders.clear();
    _olderReturns.clear();
    _olderOrderCursor = null;
    _olderReturnCursor = null;
    _hasMoreOrders = _hasMoreReturns = true;
    _isLoadingMore = false;
    _loadMoreError = null;
    _orders = OrdersService.merchantHistoryQuery(uid)
        .limit(_ordersLimit)
        .snapshots()
        .map((page) => _decode(page, OrderModel.fromJson));
    _returns = OrdersService.merchantReturnsQuery(uid)
        .limit(_returnsLimit)
        .snapshots()
        .map((page) => _decode(page, ReturnInvoiceModel.fromMap));
  }

  void _refresh() => setState(() => _uid = null);

  Future<_HistoryPage<T>> _next<T>(
    Query<Map<String, dynamic>> query,
    _HistoryDoc cursor,
    T Function(Map<String, dynamic>) parse,
  ) async {
    final page = await query
        .startAfterDocument(cursor)
        .limit(_pageSize)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    return _decode(page, parse);
  }

  Future<void> _loadMore(
      String uid, _HistoryDoc? ordersAfter, _HistoryDoc? returnsAfter) async {
    if (_isLoadingMore || (ordersAfter == null && returnsAfter == null)) return;
    final generation = _generation;
    bool current() =>
        mounted && _generation == generation && AppStorage.userId == uid;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });
    // Only advance a cursor after that page was decoded and added.
    Future<void> moreOrders(_HistoryDoc cursor) async {
      final page = await _next(
          OrdersService.merchantHistoryQuery(uid), cursor, OrderModel.fromJson);
      if (!current()) return;
      for (final row in page.rows) {
        _olderOrders[row.id] = row;
      }
      _olderOrderCursor = page.last;
      _hasMoreOrders = page.rows.length == _pageSize;
    }

    Future<void> moreReturns(_HistoryDoc cursor) async {
      final page = await _next(OrdersService.merchantReturnsQuery(uid), cursor,
          ReturnInvoiceModel.fromMap);
      if (!current()) return;
      for (final row in page.rows) {
        _olderReturns[row.id] = row;
      }
      _olderReturnCursor = page.last;
      _hasMoreReturns = page.rows.length == _pageSize;
    }

    try {
      await Future.wait([
        if (ordersAfter != null) moreOrders(ordersAfter),
        if (returnsAfter != null) moreReturns(returnsAfter),
      ]);
    } catch (error) {
      if (current()) _loadMoreError = readFailure(error, 'السجل الأقدم');
    } finally {
      if (current()) setState(() => _isLoadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppStorage.userId ?? '';
    if (uid.isEmpty) {
      _uid = null;
      return const Center(child: Text('سجّل الدخول لعرض السجل.'));
    }
    if (_uid != uid) _subscribe(uid);
    return StreamBuilder<_HistoryPage<OrderModel>>(
      key: ValueKey(_generation),
      stream: _orders,
      builder: (context, orderSnap) {
        final ordersById = <String, OrderModel>{
          if (!orderSnap.hasError) ..._olderOrders,
          for (final order in orderSnap.data?.rows ?? const <OrderModel>[])
            order.id: order,
        };
        final orders = ordersById.values.toList();
        return StreamBuilder<_HistoryPage<ReturnInvoiceModel>>(
          stream: _returns,
          builder: (context, returnSnap) {
            final waiting =
                orderSnap.connectionState == ConnectionState.waiting ||
                    returnSnap.connectionState == ConnectionState.waiting;
            final error = orderSnap.error ?? returnSnap.error;
            final ordersAfter = _hasMoreOrders && !orderSnap.hasError
                ? _olderOrderCursor ??
                    (orderSnap.data?.rows.length == _ordersLimit
                        ? orderSnap.data?.last
                        : null)
                : null;
            final returnsAfter = _hasMoreReturns && !returnSnap.hasError
                ? _olderReturnCursor ??
                    (returnSnap.data?.rows.length == _returnsLimit
                        ? returnSnap.data?.last
                        : null)
                : null;
            final returnsById = <String, ReturnInvoiceModel>{
              if (!returnSnap.hasError) ..._olderReturns,
              for (final item
                  in returnSnap.data?.rows ?? const <ReturnInvoiceModel>[])
                item.id: item,
            };
            final returnInvoices = returnsById.values
                .where((r) =>
                    r.status == 'accepted' ||
                    r.status == 'rejected' ||
                    r.status == 'pending')
                .toList();

            // دمج الفواتير العادية مع فواتير الإرجاع وترتيبها تنازلياً حسب التاريخ
            final combinedItems = <dynamic>[...orders, ...returnInvoices]
              ..sort((a, b) {
                final DateTime dateA = a is OrderModel
                    ? a.createdAt
                    : (a as ReturnInvoiceModel).createdAt;
                final DateTime dateB = b is OrderModel
                    ? b.createdAt
                    : (b as ReturnInvoiceModel).createdAt;
                return dateB.compareTo(dateA);
              });

            return Scaffold(
              appBar: Navigator.canPop(context)
                  ? AppBar(title: const Text('السجل')) : null,
              backgroundColor: context.bgPage,
              body: SafeArea(
                child: Column(
                  children: [
                    if (waiting)
                      const LinearProgressIndicator()
                    else if (error == null)
                      _HistoryHeader.from(orders, returnInvoices),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(children: [
                          Text(
                              readFailure(
                                  error,
                                  orderSnap.hasError
                                      ? 'سجل الطلبات'
                                      : 'فواتير المرتجعات'),
                              textAlign: TextAlign.center),
                          TextButton.icon(
                            onPressed: _refresh,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('تحديث البيانات'),
                          ),
                        ]),
                      ),
                    if (combinedItems.isEmpty && !waiting && error == null)
                      const Expanded(child: _EmptyHistory())
                    else if (combinedItems.isNotEmpty)
                      Expanded(
                        child: RefreshIndicator(
                          color: AppColors.primary,
                          onRefresh: () async => _refresh(),
                          child: _OrdersList(
                            items: combinedItems,
                            hasMore:
                                ordersAfter != null || returnsAfter != null,
                            isLoadingMore: _isLoadingMore,
                            loadMoreError: _loadMoreError,
                            onLoadMore: () =>
                                _loadMore(uid, ordersAfter, returnsAfter),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ══════════════════════════════════════════
// Header + إحصائيات
// ══════════════════════════════════════════
class _HistoryHeader extends StatelessWidget {
  final int thisMonthCount;
  final int returnedCount;
  final double totalSpent;

  factory _HistoryHeader.from(
      List<OrderModel> orders, List<ReturnInvoiceModel> returnInvoices) {
    final now = DateTime.now();
    int thisMonth = 0;
    double spent = 0;

    for (final o in orders) {
      if (o.createdAt.year == now.year && o.createdAt.month == now.month) {
        thisMonth++;
      }
      if (o.status == OrderStatus.delivered) spent += o.total;
    }

    return _HistoryHeader._(
      thisMonthCount: thisMonth,
      returnedCount: returnInvoices.length,
      totalSpent: spent,
    );
  }

  const _HistoryHeader._({
    required this.thisMonthCount,
    required this.returnedCount,
    required this.totalSpent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.bgHeader,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'سجل الطلبات',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: context.textPrimary,
                    ),
                  ),
                  Text(
                    'الفواتير المكتملة وفواتير المرتجعات',
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: context.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'طلبات الشهر',
                  value: '$thisMonthCount',
                  icon: Icons.receipt_long_rounded,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatCard(
                  label: 'إجمالي المصروف',
                  value: '${ledgerMoney(totalSpent)} ر.ي',
                  icon: Icons.payments_rounded,
                  color: const Color(0xFF8B5CF6),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatCard(
                  label: 'فواتير المرتجع',
                  value: '$returnedCount',
                  icon: Icons.assignment_return_rounded,
                  color: const Color(0xFFEA580C),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _StatCard(
      {required this.label,
      required this.value,
      required this.icon,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: AppRadius.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value,
                maxLines: 1,
                style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: color)),
          ),
          Text(label,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: context.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// تجميع كل الفواتير (طلبات + مرتجعات) بالتاريخ
// ══════════════════════════════════════════
Map<String, List<dynamic>> _groupItems(List<dynamic> items) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final groups = <String, List<dynamic>>{};

  for (final item in items) {
    final DateTime createdAt = item is OrderModel
        ? item.createdAt
        : (item as ReturnInvoiceModel).createdAt;
    final d = DateTime(createdAt.year, createdAt.month, createdAt.day);
    final diff = today.difference(d).inDays;
    final label = diff == 0
        ? 'اليوم'
        : diff == 1
            ? 'أمس'
            : diff <= 7
                ? 'هذا الأسبوع'
                : diff <= 30
                    ? 'هذا الشهر'
                    : 'أقدم';
    groups.putIfAbsent(label, () => []).add(item);
  }
  return groups;
}

class _OrdersList extends StatelessWidget {
  final List<dynamic> items;
  final bool hasMore;
  final bool isLoadingMore;
  final String? loadMoreError;
  final VoidCallback onLoadMore;
  final Map<String, List<dynamic>> groups;
  final List<dynamic> _flattenedData = [];

  _OrdersList({
    required this.items,
    required this.hasMore,
    required this.isLoadingMore,
    required this.loadMoreError,
    required this.onLoadMore,
  }) : groups = _groupItems(items) {
    const groupOrder = ['اليوم', 'أمس', 'هذا الأسبوع', 'هذا الشهر', 'أقدم'];
    for (final group in groupOrder) {
      if (groups.containsKey(group)) {
        _flattenedData.add(group);
        _flattenedData.addAll(groups[group]!);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: _flattenedData.length + (hasMore ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == _flattenedData.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: isLoadingMore
                  ? const CircularProgressIndicator()
                  : TextButton.icon(
                      onPressed: onLoadMore,
                      icon: const Icon(Icons.expand_more_rounded),
                      label: Text(
                        loadMoreError ?? 'تحميل السجل الأقدم',
                      ),
                    ),
            ),
          );
        }
        final item = _flattenedData[i];
        if (item is String) {
          return _GroupLabel(label: item);
        } else if (item is OrderModel) {
          return _OrderCard(order: item);
        } else if (item is ReturnInvoiceModel) {
          return _ReturnInvoiceCard(returnItem: item);
        }
        return const SizedBox.shrink();
      },
    );
  }
}

// ══════════════════════════════════════════
// بطاقة فاتورة الإرجاع الجديدة في السجل
// ══════════════════════════════════════════
class _ReturnInvoiceCard extends StatelessWidget {
  final ReturnInvoiceModel returnItem;
  const _ReturnInvoiceCard({required this.returnItem});

  @override
  Widget build(BuildContext context) {
    final time =
        '${returnItem.createdAt.hour.toString().padLeft(2, '0')}:${returnItem.createdAt.minute.toString().padLeft(2, '0')}';
    final date =
        '${returnItem.createdAt.day}/${returnItem.createdAt.month}/${returnItem.createdAt.year}';
    // إظهار الرقم المتسلسل الرقمي للفاتورة
    final displayReturnId =
        (returnItem.returnNumber != null && returnItem.returnNumber!.isNotEmpty)
            ? returnItem.returnNumber!
            : (returnItem.id.length >= 6
                ? returnItem.id.substring(0, 6).toUpperCase()
                : returnItem.id.toUpperCase());
    final isAccepted = returnItem.status == 'accepted';
    final isRejected = returnItem.status == 'rejected';
    final statusColor = isAccepted
        ? const Color(0xFFEA580C)
        : isRejected
            ? Colors.red
            : Colors.amber.shade800;
    final statusText = isAccepted
        ? 'مرتجع مقبول ✓'
        : isRejected
            ? 'تم الرفض'
            : 'قيد المراجعة ⏳';

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ReturnInvoiceScreen(returnItem: returnItem),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: statusColor.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color: statusColor.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isRejected
                    ? Icons.cancel_rounded
                    : Icons.assignment_return_rounded,
                size: 22,
                color: statusColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'فاتورة إرجاع',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: context.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: AppRadius.circleAll,
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '#$displayReturnId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: context.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${returnItem.productName} • ${returnItem.quantity} ${returnItem.unitLabel}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            isRejected ? Colors.red : const Color(0xFFEA580C)),
                  ),
                  if (isRejected &&
                      returnItem.rejectionReason != null &&
                      returnItem.rejectionReason!.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(Icons.info_outline_rounded,
                              size: 13, color: Colors.red),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'سبب الرفض: ${returnItem.rejectionReason}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: Colors.red,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded,
                          size: 12, color: context.iconSecondary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '$time • $date',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: context.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isRejected
                            ? 'مرفوض'
                            : '-${ledgerMoney(returnItem.refundAmount)} ر.ي',
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color:
                              isRejected ? Colors.red : const Color(0xFFEA580C),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String label;
  const _GroupLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: context.textSecondary)),
          const SizedBox(width: 8),
          Expanded(child: Divider(color: context.borderColor)),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════
// كارت الطلب
// ══════════════════════════════════════════
class _OrderCard extends StatelessWidget {
  final OrderModel order;
  const _OrderCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final statusColor = order.status.color;
    final statusLabel = order.status == OrderStatus.delivered
        ? 'تم التوصيل ✓'
        : order.status.label;
    final time =
        '${order.createdAt.hour.toString().padLeft(2, '0')}:${order.createdAt.minute.toString().padLeft(2, '0')}';
    final date =
        '${order.createdAt.day}/${order.createdAt.month}/${order.createdAt.year}';
    final shortOrderId = order.invoiceNumber ??
        order.orderNumber ??
        (order.id.length >= 6
            ? order.id.substring(0, 6).toUpperCase()
            : order.id.toUpperCase());

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => InvoiceScreen(order: order),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: statusColor.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color: statusColor.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.done_all_rounded, size: 22, color: statusColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'فاتورة طلب',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: AppRadius.circleAll,
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '#$shortOrderId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: context.textSecondary,
                    ),
                  ),
                  if (order.storeName != null &&
                      order.storeName!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      order.storeName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded,
                          size: 12, color: context.iconSecondary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '$time • $date',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: context.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${ledgerMoney(order.total)} ر.ي',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatusInfo {
  final Color color;
  final IconData icon;
  final String label;
  const StatusInfo(
      {required this.color, required this.icon, required this.label});
}

// ══════════════════════════════════════════
// حالة فارغة
// ══════════════════════════════════════════
class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 90,
            height: 90,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.history_rounded,
                size: 44, color: AppColors.primary.withValues(alpha: 0.4)),
          ),
          const SizedBox(height: 16),
          const Text('لا توجد طلبات مكتملة بعد',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15,
                  color: Color(0xFFAAAAAA),
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('ستظهر طلباتك هنا بعد اكتمال التوصيل',
              style: TextStyle(
                  fontFamily: 'Cairo', fontSize: 12, color: Color(0xFFAAAAAA))),
        ],
      ),
    );
  }
}
