part of 'shop.dart';

String fieldMoney(dynamic n) => (val(n) / 100).toStringAsFixed(2);
int packSize(RowData i) => math.max(1,val(i['per']));
int averageCost(RowData i) => val(i['qty']) > 0
    ? (val(i['value']) / val(i['qty'])).round() : val(i['purchase']);
String packBalance(RowData i, int n) {
  final per = packSize(i);
  if (per == 1) return '$n ${i['unit']}';
  return '$n ${i['unit']} • ${n ~/ per} ${i['pack']} و${n % per} مفرد';
}

Future<void> editStock(BuildContext c, Shop s,
    {RowData? item, String? barcode}) async {
  final i = item ?? <String, dynamic>{};
  final fresh = item == null;
  final scope = s.scope;
  final external = i['product'] == null;
  final cost = averageCost(i);
  final data = await ask(
      c,
      fresh ? 'صنف من مورد خارجي' : 'تحديث الصنف',
      [
        'اسم الصنف',
        'باركود البيع • اختياري',
        'وحدة البيع',
        'سعر بيع الوحدة',
        'الكمية المضافة أو المخصومة',
        'تكلفة الوحدة المضافة',
        'حد إعادة الطلب',
        'أقرب انتهاء • YYYY-MM-DD',
        'تنبيه سعر شراء العبوة',
        if (external) 'عدد الوحدات بالكرتون • 1 للمفرد'
      ],
      initial: [
        i['name'] ?? '',
        barcode ?? i['barcode'] ?? '',
        i['unit'] ?? 'حبة',
        fieldMoney(val(i['price'])>0 ? i['price'] : (cost*120+99)~/100),
        '0',
        fieldMoney(i['purchase']),
        '${i['low'] ?? 3}',
        i['expiry'] ?? '',
        fieldMoney(i['target']),
        if (external) '${packSize(i)}'
      ],
      numeric: {3, 4, 5, 6, 8, 9},
      optional: {1, 7},
      help:
          '${cost > 0 ? "متوسط التكلفة ${money(cost)} • اقتراح قابل للتعديل بإضافة 20% ${money((cost * 120 + 99) ~/ 100)} ر.ي\n" : ""}'
          'الرصيد الحالي ${val(i['qty'])} بالوحدة المفردة. أدخل الفرق فقط، وسالبًا للخصم. الصفر يُبقي الرصيد. حد السعر يخص عبوة وصال، و0 يلغي التنبيه.',
      validate: (v) {
    if (external) {
      final per = int.tryParse(digits(v[9])) ?? 0;
      if (per < 1 || per > 100000) return 'راجع سعة الكرتون';
    }
    final delta = int.tryParse(digits(v[4])), low = int.tryParse(digits(v[6]));
    final exp = DateTime.tryParse(digits(v[7]));
    if (v[7].isNotEmpty && (exp == null || iso(exp) != digits(v[7])))
      return 'أدخل تاريخًا صحيحًا مثل 2027-06-30';
    if ((amount(v[3]) ?? 0) <= 0 ||
        amount(v[5]) == null ||
        amount(v[8]) == null)
      return 'راجع الأسعار، يجب أن يكون سعر البيع موجبًا';
    if (delta == null || low == null || low < 0 || delta + val(i['qty']) < 0)
      return 'الكمية والحد أعداد صحيحة ولا يجوز رصيد سالب';
    if (delta > 0 && amount(v[5]) == 0)
      return 'سجّل التكلفة حتى لا يتضخم الربح';
    return null;
  });
  if (data == null || !c.mounted || scope != s.scope) return;
  await commit(c, s, 'item', {
    'item': i['id'] ?? newId(),
    'name': data[0],
    'barcode': digits(data[1]),
    'unit': data[2],
    if (external) 'per': int.parse(digits(data[9])),
    'price': amount(data[3]),
    'add': int.parse(digits(data[4])),
    'cost': amount(data[5]),
    'low': int.parse(digits(data[6])),
    'expiry': digits(data[7]),
    'target': amount(data[8]),
    if (!fresh) 'revision': i['revision']
  });
}

List<RowData> filteredStock(Shop s, String search, String filter) {
  final key = ArabicNormalizer.normalize(search);
  return s.catalog.where((v) {
    if (filter == 'منخفض' && s.available(v) > val(v['low'])) return false;
    if (filter == 'بلا سعر' && val(v['price']) > 0) return false;
    if (filter == 'بطيء' && (s.available(v)==0 || DateTime.parse(s.today)
        .difference(sanaa(val(v['lastSale'] ?? v['created']))).inDays < 30)) return false;
    if (filter == 'بخسارة' && (val(v['qty'])==0 || val(v['price'])*val(v['qty'])>=val(v['value']))) return false;
    if (filter == 'الصلاحية') {
      final exp = DateTime.tryParse(v['expiry'] ?? '');
      if (s.available(v)==0 || exp==null || exp.difference(DateTime.parse(dayNow())).inDays>30) return false;
    }
    return key.isEmpty ||
        ArabicNormalizer.normalize(v['name']).contains(key) ||
        v['barcode'] == digits(search);
  }).toList()
    ..sort((a, b) => (a['name'] as String).compareTo(b['name']));
}

void refill(BuildContext c, Iterable<RowData> items) {
  final order = <RowData>[
    for (final i in items)
      if (i['product'] != null)
        {
          'product_id': i['product'],
          'product_name': i['name'],
          'unit_label': i['pack'],
          'unit_qty': i['per'],
          'price': val(i['purchasePack']) / 100,
          'variant_id': i['variant'],
          'quantity': i['suggestion'] ?? 1
        }
  ];
  if (order.isEmpty) {
    toast(c, 'لا توجد أصناف مرتبطة بطلبات وصال في هذه القائمة');
    return;
  }
  Navigator.push(
      c, MaterialPageRoute(builder: (_) => RefillScreen(order: order)));
}

List<Widget> stockTools(BuildContext c, Shop s, Widget search, String filter,
        ValueChanged<String> change) =>
    [
      if (s.own) ...[
        _ExpirySummary(s, change),
        action(
            'إضافة صنف من مورد آخر', Icons.add_rounded, () => editStock(c, s)),
        action(
            'مراجعة طلب النواقص من وصال',
            Icons.shopping_bag_outlined,
            s.low.any((i) => i['product'] != null)
                ? () => refill(c, s.low)
                : null),
        const Text(
            'أضف وارد وصال من تفاصيل الطلب المسلّم. راجع العبوات والأسعار قبل تأكيد الشراء.'),
        const SizedBox(height: 12)
      ],
      search,
      Wrap(spacing: 7, children: [
        for (final k in ['الكل', 'منخفض', 'بلا سعر', if(s.own) ...['الصلاحية','بطيء','بخسارة']])
          ChoiceChip(
              label: Text(k),
              selected: filter == k,
              onSelected: (_) => change(k))
      ]),
      heading('المخزون • ${s.catalog.length} صنف')
    ];
Widget stockTile(BuildContext c, Shop s, RowData v) {
  final q = s.available(v), low = q <= val(v['low']);
  final cost = val(v['qty']) <= 0
      ? val(v['purchase'])
      : (val(v['value']) / val(v['qty'])).round();
  return tile(
      c,
      v['name'],
      '${packBalance(v,q)}   •   ${val(v['price']) > 0 ? money(v['price']) + ' ر.ي' : 'حدّد سعر البيع'}' +
          (s.own
              ? '\nمتوسط التكلفة ${money(cost)} ر.ي' +
                  ((v['expiry'] ?? '') != '' ? '  •  ينتهي ${v['expiry']}' : '')
              : ''),
      q == 0 ? Icons.remove_shopping_cart_outlined : Icons.inventory_2_outlined,
      color: low ? gold : null,
      tap: !s.own ? null : () => editStock(c, s, item: v),
      trailing: s.own ? IconButton(tooltip:'جرد الصنف', icon: const Icon(Icons.fact_check_outlined),
          onPressed: () => _countStock(c,s,v))
          : s.roles['order'] == true
          ? IconButton(
              tooltip: 'طلب تموين من المالك',
              icon: const Icon(Icons.add_shopping_cart),
              onPressed: () async {
                if (await confirm(c, 'طلب تموين', v['name']) && c.mounted)
                  await commit(
                      c, s, 'need', {'item': v['id'], 'title': v['name']});
              })
          : null);
}

class ReceiveButton extends ConsumerWidget {
  final String order;
  const ReceiveButton(this.order, {super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final s = ref.watch(shopProvider);
    if (!s.own) return const SizedBox.shrink();
    return OutlinedButton.icon(
        onPressed: s.busy
            ? null
            : () async {
                if (await confirm(c, 'استلام أو مطابقة مرتجع',
                        'سنضيف صافي الحبات المسلّمة من هذه الفاتورة إلى مخزونك، أو نخصم المرتجعات الجديدة فقط. أدخل سعر البيع لكل صنف جديد من المخزون. ارجع هنا بعد اعتماد أي مرتجع.') &&
                    c.mounted &&
                    s.own) {
                  await commit(c, s, 'receive', {'order': order});
                }
              },
        icon: const Icon(Icons.move_to_inbox_outlined),
        label: const Text('استلام في مخزوني أو مطابقة المرتجع'));
  }
}

List<Widget> needView(BuildContext c, Shop s) => [
      if (s.own) _Replenish(s, key: ValueKey(s.scope)),
      action(
          'طلبه زبون',
          Icons.playlist_add_rounded,
          s.busy
              ? null
              : () async {
                  final v = await ask(
                      c, 'سجّل الصنف الناقص', ['اسم المنتج وحجمه'],
                      help: 'اكتب اسم المنتج فقط، دون أي بيانات للزبون.');
                  if (v != null && c.mounted)
                    await commit(c, s, 'need', {'title': v.first});
                }),
      if (s.own)
        tile(
            c,
            'مشاركة إحصائيات النواقص',
            s.data['area'] == ''
                ? 'متوقفة • اختيارية'
                : 'مفعّلة في ${s.data['area']}',
            Icons.analytics_outlined, tap: () async {
          final v = await ask(
              c, 'المشاركة مع إدارة وصال', ['المديرية • اتركها فارغة للإيقاف'],
              initial: [s.data['area'] ?? ''],
              optional: {0},
              help:
                  'عند التفعيل تُجمع أسماء المنتجات المطلوبة لاحقًا وعددها شهريًا حسب المديرية دون اسم متجرك أو بيانات الزبائن. الإيقاف لا يمحو الإجماليات السابقة.');
          if (v != null && c.mounted)
            await commit(c, s, 'area', {'area': v.first});
        }),
      heading('الأكثر طلبًا'),
      if (s.needs.isEmpty) const Text('لا توجد طلبات مسجّلة حتى الآن.'),
      for (final i in s.needs)
        tile(
            c,
            i['name'],
            '${i['hits']} مرة  •  ${i['requested'] == true ? 'طلب من العامل' : 'طلب زبون'}',
            Icons.shopping_basket_outlined,
            tap: () => commit(c, s, 'need', {'title': i['name']}),
            trailing: Wrap(children: [
              if (s.own)
                IconButton(
                    tooltip: 'البحث والطلب',
                    icon: const Icon(Icons.add_shopping_cart),
                    onPressed: () {
                      final item = s.catalog.where(
                          (p) => p['id'] == i['item'] && p['product'] != null);
                      if (item.isNotEmpty) {
                        refill(c, item);
                      } else {
                        Navigator.push(
                            c,
                            MaterialPageRoute(
                                builder: (_) => NeedSearch(i['name'])));
                      }
                    }),
              if (s.own)
                IconButton(
                    tooltip: 'تم توفير الصنف',
                    icon: const Icon(Icons.done),
                    onPressed: () async {
                      if (await confirm(c, 'تم توفير الصنف؟',
                              'سيُزال من قائمة النواقص بعد التأكيد.') &&
                          c.mounted)
                        await commit(c, s, 'resolve',
                            {'need': i['id'], 'hits': i['hits']});
                    })
            ])),
      if (s.data['moreNeeds'] == true)
        TextButton(
            onPressed: () => s.more('needs'), child: const Text('عرض المزيد')),
      const Text(
          'اضغط على اسم الصنف لإضافة طلب آخر. العداد يسجّل مرات الطلب حتى توفير الصنف.')
    ];

class NeedSearch extends StatefulWidget {
  final String title;
  const NeedSearch(this.title, {super.key});
  @override
  State<NeedSearch> createState() => _NeedSearchState();
}

class _NeedSearchState extends State<NeedSearch> {
  late final controller = TextEditingController(text: widget.title);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: const Text('ابحث في وصال')),
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                controller: controller,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), labelText: 'اسم المنتج'))),
        Expanded(
            child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
              child: SearchResultsView(query: controller.text.trim()))
        ]))
      ])));
}

class PriceBoard extends StatefulWidget {
  final Shop shop;
  const PriceBoard(this.shop, {super.key});
  @override
  State<PriceBoard> createState() => _PriceBoardState();
}

class _PriceBoardState extends State<PriceBoard> {
  Shop get s => widget.shop;
  final quotes = <String, ProductModel>{};
  RowData observations = {};
  int margin = 15;

  Future<void> track(int generation) async {
    final key = 'quote_log_${s.scope}';
    try {
      final saved = await _safe.read(key:key);
      if (!mounted || !s.valid(generation) || !s.own) return;
      final old = saved == null ? <String,dynamic>{} : obj(jsonDecode(saved));
      final updated = <String,dynamic>{};
      for (final item in s.catalog) {
        final p = quotes[item['product']];
        if (p==null) continue;
        final vid = item['variant'];
        final v = p.variants.where((v)=>v.id==vid).firstOrNull;
        if (v==null && vid!='' && vid!='base_default') continue;
        final u = (v?.units??p.units).where((u)=>u.label==item['pack'] && u.qty==item['per']).firstOrNull;
        if(u==null || u.qty<=0) continue;
        final id = item['id'].toString();
        final prev = rows(old[id]).where((v)=>v['date']!=dayNow()).toList();
        updated[id] = [{'date':dayNow(),'price':(u.price*100).round()}, ...prev.take(13)];
      }
      observations = updated;
      await _safe.write(key:key,value:jsonEncode(updated));
    } catch (_) { /* A live quote is still usable when history is unavailable. */ }
  }

  void trend(BuildContext c,RowData item) {
    final list = rows(observations[item['id']]);
    final peak = list.fold<int>(1,(n,v)=>math.max(n,val(v['price'])));
    showModalBottomSheet<void>(context:c,showDragHandle:true,builder:(ctx)=>SafeArea(
      child: ListView(shrinkWrap:true,padding:const EdgeInsets.all(17),children:[
        heading('تاريخ السعر • ${item['name']}'),
        const Text('آخر ١٤ يومًا رصدت فيها سعر هذه العبوة عند فتح الأسعار على هذا الجهاز.'),
        if(list.isEmpty)const Text('لا يوجد رصد محفوظ بعد.'),
        for(final q in list)...[
          line(ctx,q['date'],'${money(q['price'])} ر.ي'),
          LinearProgressIndicator(value:(val(q['price'])/peak).clamp(0.0,1.0).toDouble(),
            color:mint,backgroundColor:mint.withValues(alpha:.1)),
        ],
      ])));
  }

  String? error;
  bool loading = false;
  String filter = 'الكل';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading || !s.own) return;
    final generation = s.generation;
    setState(() {
      error = null;
      loading = true;
    });
    try {
      final raw = await readLiveCatalog(
          s.catalog.map((i) => i['product']).whereType<String>());
      if (!mounted || !s.valid(generation)) return;
      quotes.clear();
      for (final row in raw) {
        if (row['is_deleted'] == true || row['is_active'] == false) continue;
        final p = ProductModel.fromMap(row);
        quotes[p.id] = p;
      }
      await track(generation);
    } catch (_) {
      error = 'تعذّر جلب أسعار اليوم. أعد المحاولة.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final cards = <Widget>[];
    if (s.own)
      for (final i in s.catalog.where((i) => i['product'] != null)) {
        final p = quotes[i['product']], vid = i['variant'];
        final v = p?.variants.where((e) => e.id == vid).firstOrNull;
        final u = (v?.units ?? p?.units ?? [])
            .where((e) => e.label == i['pack'] && e.qty == i['per'])
            .firstOrNull;
        if (p == null ||
            u == null ||
            (vid != '' && vid != 'base_default' && v == null)) {
          if (filter == 'الكل')
            cards.add(tile(c, i['name'], 'تغيرت العبوة أو لم تعد متاحة',
                Icons.info_outline));
          continue;
        }
        final price = (u.price * 100).round(),
            diff = price - val(i['purchasePack']);
        final target = val(i['target']) > 0 && price <= val(i['target']);
        if ((filter == 'انخفض' && diff >= 0) ||
            (filter == 'ارتفع' && diff <= 0) ||
            (filter == 'بلغ الهدف' && !target)) continue;
        if(u.qty<=0)continue;
        final cost = (price / u.qty).round(), retail = val(i['price']);
        final suggested = (price / u.qty * 100 / (100-margin)).ceil();
        cards.add(tile(
            c,
            i['name'],
            '${u.label} • ${money(price)} ر.ي  |  آخر شراء ${money(i['purchasePack'])}\nالحبة ${money(cost)} ر.ي' +
                (retail > 0
                    ? '  •  هامش ${((retail - cost) * 100 / retail).toStringAsFixed(1)}%'
                    : '') +
                '\nسعر بيع مقترح ${money(suggested)} ر.ي • هامش $margin٪' +
                (diff < 0 ? '\nالتوفير ${money(-diff)} ر.ي للعبوة' : '') +
                (target ? '\nبلغ سعر الشراء الذي حددته' : '') +
                ((v?.stock ?? p.baseStock) <= 0 ? '\nغير متوفر الآن' : ''),
            target
                ? Icons.notifications_active_outlined
                : diff == 0
                    ? Icons.horizontal_rule
                    : diff < 0
                        ? Icons.trending_down
                        : Icons.trending_up,
            color: diff > 0 ? gold : null,
            trailing: IconButton(tooltip:'تاريخ السعر',icon:const Icon(Icons.show_chart_rounded),
                onPressed:()=>trend(c,i)),
            tap: () => showModalBottomSheet(
                context: c,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => ProductDetailsSheet(
                    product: p, initialUnit: u, initialVariant: v))));
      }
    return Scaffold(
        backgroundColor: c.bgPage,
        appBar: AppBar(title: const Text('أسعار الجملة'), actions: [
          IconButton(onPressed: load, icon: const Icon(Icons.refresh))
        ]),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: load,
                child: ListView(
                    padding: const EdgeInsets.all(16),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      pane(
                          c,
                          const Text(
                              'أسعار وصال الحالية مقابل آخر عبوة استلمتها. حدّد سعر التنبيه من المخزون، وراجع الهدف عند تحديث هذه الصفحة.')),
                      Text('هامش البيع المقترح • $margin٪'),
                      Slider(min:5,max:50,divisions:9,value:margin.toDouble(),label:'$margin٪',
                        onChanged:(v)=>setState(()=>margin=v.round())),
                      Wrap(spacing: 5, children: [
                        for (final k in ['الكل', 'انخفض', 'ارتفع', 'بلغ الهدف'])
                          ChoiceChip(
                              label: Text(k),
                              selected: filter == k,
                              onSelected: (_) => setState(() => filter = k))
                      ]),
                      const SizedBox(height: 12),
                      if (loading)
                        const LinearProgressIndicator()
                      else if (error != null)
                        Text(error!)
                      else if (cards.isEmpty)
                        const Text(
                            'لا توجد عبوات مطابقة. استلم فاتورة من تفاصيل الطلب أولًا.')
                      else
                        ...cards
                    ]))));
  }
}
