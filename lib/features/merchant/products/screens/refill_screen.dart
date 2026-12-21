import '../services/favorites.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wissal/core/services/local_storage.dart';
import 'package:wissal/core/utils/ledger_money.dart';
import '../../cart/providers/cart_provider.dart';
import '../../cart/models/cart_item_model.dart';
import '../../cart/screens/cart_screen.dart';
import '../../orders/services/orders_service.dart';
import '../services/products_service.dart';
import '../widgets/product_card.dart';

class RefillScreen extends ConsumerStatefulWidget {
  final List<Map<String, dynamic>>? order;
  final bool favorites;
  const RefillScreen({super.key, this.order, this.favorites = false});
  @override
  ConsumerState<RefillScreen> createState() => _RefillState();
}

class _RefillState extends ConsumerState<RefillScreen> {
  final _choices = <CartItem>[];
  final _oldPrices = <String, double>{};
  final _unavailable = <String>[];
  final _selected = <String>{};
  final _products = <ProductModel>[];
  final _counts = <String, int>{};
  final _days = <String, Set<int>>{};
  int _day(DateTime date) {
    final y = date.toUtc().add(const Duration(hours: 3));
    return DateTime.utc(y.year, y.month, y.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  int? _remaining(String id) {
    final days = _days[id]?.toList();
    if (days == null || days.length < 3) return null;
    days.sort();
    final interval = ((days.last - days.first) / (days.length - 1)).round();
    return days.last + interval - _day(DateTime.now());
  }

  String _timing(String id) {
    final n = _remaining(id);
    if (n == null)
      return _counts[id] == 1
          ? 'ظهر في فاتورة واحدة'
          : _counts[id] == 2
              ? 'ظهر في فاتورتين من فواتيرك الأخيرة'
              : 'ظهر في ${_counts[id]} فواتير من فواتيرك الأخيرة';
    return n <= 0
        ? 'راجع حاجتك اليوم · تكرّر في ${_counts[id]} فواتير'
        : n == 1
            ? 'موعد شراء متوقّع غدًا'
            : n == 2
                ? 'موعد الشراء المتوقّع بعد يومين'
                : n <= 10
                    ? 'موعد الشراء المتوقّع بعد $n أيام'
                    : 'موعد الشراء المتوقّع بعد $n يومًا';
  }

  bool _loading = true, _error = false, _adding = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_adding || !mounted) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      _products.clear();
      _choices.clear();
      _selected.clear();
      _oldPrices.clear();
      _unavailable.clear();
      _counts.clear();
      _days.clear();
      final db = FirebaseFirestore.instance;
      final merchant = AppStorage.userId;
      if (merchant == null) throw StateError('سجّل الدخول');
      final lines = widget.order ?? <Map<String, dynamic>>[];
      if (widget.order == null && !widget.favorites) {
        final orders = await db
            .collection('orders')
            .where('merchant_id', isEqualTo: merchant)
            .where('financial_safe', isEqualTo: true)
            .orderBy('created_at', descending: true)
            .limit(30)
            .get(const GetOptions(source: Source.server));
        final recent =
            orders.docs.where((d) => d.data()['status'] == 'delivered').take(5);
        for (final order in recent) {
          final items = await OrdersService.getOrderItems(order.id);
          final seen = <String>{};
          for (final item in items) {
            if ((item['quantity'] as num? ?? 0) <=
                (item['returned_quantity'] as num? ?? 0)) continue;
            seen.add(item['product_id'].toString());
          }
          for (final id in seen) {
            _counts[id] = (_counts[id] ?? 0) + 1;
            final stamp = order.data()['delivered_at'];
            if (stamp is Timestamp && stamp.toDate().isBefore(DateTime.now())) {
              _days.putIfAbsent(id, () => <int>{}).add(_day(stamp.toDate()));
            }
          }
        }
      }
      final ids = widget.favorites
          ? favoriteIds().toList()
          : widget.order != null
              ? lines.map((l) => l['product_id'].toString()).toSet().toList()
              : _counts.keys.toList();
      if (!widget.favorites && widget.order == null)
        ids.sort((a, b) {
          final when =
              (_remaining(a) ?? 1000000).compareTo(_remaining(b) ?? 1000000);
          return when != 0 ? when : _counts[b]!.compareTo(_counts[a]!);
        });
      final live = <String, ProductModel>{};
      for (int i = 0; i < ids.length; i += 20) {
        final docs = await db
            .collection('products')
            .where('public_catalog_ready', isEqualTo: true)
            .where(FieldPath.documentId, whereIn: ids.skip(i).take(20).toList())
            .get(const GetOptions(source: Source.server));
        for (final d in docs.docs) {
          if (d.data()['is_deleted'] == true || d.data()['is_active'] == false)
            continue;
          live[d.id] = ProductModel.fromMap({...d.data(), 'id': d.id});
        }
      }
      if (merchant != AppStorage.userId) throw StateError('تغيّر المستخدم');
      if (widget.order == null) {
        for (final id in ids) {
          final p = live[id];
          if (p != null) _products.add(p);
        }
      } else {
        for (final line in lines) {
          final p = live[line['product_id']];
          final rawId = line['variant_id']?.toString() ?? '';
          final vid = rawId == 'base_default' ? '' : rawId;
          final v = p?.variants.where((v) => v.id == vid).firstOrNull;
          final unitLabel = line['unit_label']?.toString() ?? 'كرتون';
          final u = (v?.units ?? p?.units ?? [])
              .where((u) => u.label == unitLabel)
              .firstOrNull;
          final quantity = ((line['quantity'] as num?)?.toInt() ?? 0) -
              ((line['returned_quantity'] as num?)?.toInt() ?? 0);
          if (p == null ||
              u == null ||
              quantity <= 0 ||
              (vid.isNotEmpty && v == null) ||
              (v?.stock ?? p.baseStock) <= 0 ||
              (line['unit_qty'] != null && line['unit_qty'] != u.qty)) {
            _unavailable
                .add(line['product_name']?.toString() ?? 'صنف غير متاح');
            continue;
          }
          final item = CartItem(
              product: p,
              selectedUnit: u,
              selectedVariant: v,
              quantity: quantity);
          _choices.add(item);
          _oldPrices[item.cartKey] = (line['price'] as num?)?.toDouble() ?? 0;
          _selected.add(item.cartKey);
        }
      }
    } catch (_) {
      _error = true;
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
        });
    }
  }

  Future<void> _add() async {
    if (_adding) return;
    setState(() => _adding = true);
    try {
      final cart = ref.read(cartProvider.notifier);
      await cart.ready;
      if (!mounted) return;
      final partial = <String>[];
      for (final line in _choices.where((i) => _selected.contains(i.cartKey))) {
        final before = ref.read(cartProvider)[line.cartKey]?.quantity ?? 0;
        cart.addItem(line.product, line.quantity,
            variant: line.selectedVariant, unit: line.selectedUnit);
        final after = ref.read(cartProvider)[line.cartKey]?.quantity ?? 0;
        if (after - before < line.quantity) partial.add(line.displayName);
      }
      if (!mounted) return;
      if (partial.isNotEmpty) {
        await showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
                    title: const Text('تمت إضافة المتاح فقط'),
                    content: SingleChildScrollView(
                        child: Text('راجع كميات ${partial.join("، ")}')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('مراجعة السلة'))
                    ]));
      }
      if (mounted)
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const CartScreen()));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reorder = widget.order != null;
    return Scaffold(
        appBar: AppBar(
            title: Text(reorder
                ? 'إعادة الطلب'
                : widget.favorites
                    ? 'المفضلة'
                    : 'إعادة التموين'),
            actions: [
              IconButton(
                  tooltip: 'سلتي',
                  icon: const Icon(Icons.shopping_cart_outlined),
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const CartScreen())))
            ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error
                ? Center(
                    child: TextButton(
                        onPressed: _load,
                        child:
                            const Text('تعذّر تحديث الأسعار. إعادة المحاولة')))
                : RefreshIndicator(
                    onRefresh: _load,
                    child:
                        ListView(padding: const EdgeInsets.all(16), children: [
                      if (reorder) ...[
                        const Text(
                            'تُستبعد الكميات المرتجعة. اختر الأصناف بالأسعار الحالية ثم راجع الكميات في سلتك.'),
                        for (final i in _choices)
                          Card(
                              child: CheckboxListTile(
                                  value: _selected.contains(i.cartKey),
                                  title: Text(i.displayName),
                                  subtitle: Text(
                                      "${i.quantity} × ${ledgerMoney(i.unitPrice)} ر.ي${_oldPrices[i.cartKey] == i.unitPrice ? '' : ' · سابقًا ${ledgerMoney(_oldPrices[i.cartKey]!)} ر.ي'}"),
                                  onChanged: _adding
                                      ? null
                                      : (yes) => setState(() {
                                            if (yes == true) {
                                              _selected.add(i.cartKey);
                                            } else {
                                              _selected.remove(i.cartKey);
                                            }
                                          }))),
                        if (_unavailable.isNotEmpty)
                          Text(
                              'أصناف مرتجعة أو غير متاحة أو تغيّرت تعبئتها · ${_unavailable.join('، ')}'),
                      ] else ...[
                        Text(widget.favorites
                            ? 'منتجاتك المحفوظة على هذا الجهاز'
                            : 'نتوقع وقت الشراء من متوسط الفاصل بين 3 أيام تسليم مختلفة على الأقل ضمن آخر 5 فواتير مسلّمة من أحدث 30 طلبًا. راجع مخزونك قبل الشراء.'),
                        const SizedBox(height: 14),
                        if (_products.isEmpty)
                          Text(widget.favorites
                              ? 'اضغط على القلب بجانب اسم المنتج لحفظه.'
                              : 'لا توجد أصناف متاحة في طلباتك الأخيرة.'),
                        for (final product in _products) ...[
                          if (!widget.favorites)
                            Text(_timing(product.id),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                          ProductCard(
                              key: ValueKey(product.id), product: product),
                        ]
                      ],
                    ])),
        bottomNavigationBar: !reorder || _loading || _error
            ? null
            : SafeArea(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton(
                        onPressed: _adding || _selected.isEmpty ? null : _add,
                        child: Text(
                            'أضف المحدد إلى السلة (${_selected.length})')))));
  }
}
