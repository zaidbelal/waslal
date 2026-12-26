part of 'shop.dart';

String fieldMoney(dynamic n) => (val(n) / 100).toStringAsFixed(2);
int packSize(RowData i) => val(i['per'])>1?val(i['per']):math.max(1,val(i['salePer']));
String _packName(RowData i)=>val(i['per'])<=1?'كرتون':(i['pack']??'كرتون').toString();
int averageCost(RowData i) => val(i['qty']) > 0
    ? (val(i['value']) / val(i['qty'])).round() : val(i['purchase']);
String packBalance(RowData i, int n) {
  final per = packSize(i);
  if (per == 1) return '$n ${i['unit']}';
  final remainder=n%per;
  final boxes=n~/per;
  return '$n ${i["unit"]} • $boxes ${_packName(i)}${remainder>0?" و $remainder مفرد":""}';
}

bool _matchCode(RowData i,String raw){
  final code = _lensCode(raw);
  if (code.isEmpty) return false;
  if (_lensCode(i['barcode']?.toString() ?? '') == code) return true;
  final codes = i['codes'];
  return codes is List && codes.any((v) => _lensCode(v.toString()) == code);
}

Widget _photo(RowData item){
  final url=item['image']?.toString()??'';
  const fallback=Center(child:Icon(Icons.inventory_2_outlined,color:mint));
  return Container(width:52,height:52,clipBehavior:Clip.antiAlias,
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
      color:url.isEmpty?mint.withValues(alpha:.12):Colors.white),
    child:url.isEmpty?fallback:Image.network(url,fit:BoxFit.contain,cacheWidth:156,filterQuality:FilterQuality.low,
      frameBuilder:(_,child,frame,instant)=>instant || frame!=null?child:fallback,
      errorBuilder:(_,__,___)=>fallback));
}

class _IncomingOrders extends ConsumerWidget {
  final Shop shop;
  const _IncomingOrders(this.shop);
  @override
  Widget build(BuildContext c,WidgetRef ref){
    final orders=ref.watch(merchantOrdersProvider);
    final waiting=orders.where((o)=>const {'pending','confirmed','preparing','shipped','on_the_way'}.contains(o['status'])).toList();
    final review=shop.data['review'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(shop.data['syncing']==true) const LinearProgressIndicator(),
      if(review is List && review.isNotEmpty)
        tile(c,'فواتير تحتاج مراجعة','راجع الرصيد والمرتجعات • ${review.join("، ")}',Icons.warning_amber_rounded,
          color:gold,tap:()=>_inbound(c,shop)),
      if(waiting.isNotEmpty) pane(c,ExpansionTile(
        key: PageStorageKey('incoming:${shop.scope}'),
        tilePadding:EdgeInsets.zero,leading:const Icon(Icons.local_shipping_outlined,color:mint),
        title:Text('قيد الوصول • ${waiting.length}'),
        subtitle:const Text('تُضاف تلقائيًا عند التسليم، ولا تدخل في رصيد البيع الآن.'),
        children:[for(final order in waiting)
          ListTile(title:Text('طلب ${order["order_number"]??order["id"]}'),
            subtitle:Text(OrderStatusX.parse(order['status']?.toString()??'').label),
            onTap:() async {
              final g=shop.generation;
              try{
                final items=await OrdersService.getOrderItems(order['id'].toString());
                if(!c.mounted || !shop.valid(g) || !shop.own)return;
                await showDialog<void>(context:c,builder:(ctx)=>AlertDialog(scrollable:true,
                  title:const Text('وارد متوقع'),content:Column(mainAxisSize:MainAxisSize.min,
                  children:[for(final i in items) ListTile(contentPadding:EdgeInsets.zero,
                    title:Text(i['product_name']??'صنف'),
                    subtitle:Text('${i["quantity"]} ${i["unit_label"]??"عبوة"} • ${val(i["quantity"])*val(i["unit_qty"]??i["carton_capacity"]??1)} حبة'))]),
                  actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إغلاق'))]));
              }catch(_){if(c.mounted)toast(c,'تعذر تحميل الأصناف');}
            })
        ]))
    ]);
  }
}


Future<void> editStock(BuildContext c, Shop s,
    {RowData? item, String? barcode, int? proposedPrice}) async {
  final i = item ?? <String, dynamic>{};
  final fresh = item == null;
  final scope = s.scope;
  final external = i['product'] == null;
  final cost = averageCost(i);
  final data = await ask(
      c,
      fresh ? 'صنف من مورد خارجي' : proposedPrice==null?'تحديث الصنف':'مراجعة سعر البيع',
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
        fieldMoney(proposedPrice??(val(i['price'])>0 ? i['price'] : (cost*120+99)~/100)),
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
          '${proposedPrice!=null ? "البيع الحالي ${money(i['price'])} والمقترح ${money(proposedPrice)} ر.ي. لن يتغير السعر حتى تحفظ.\n" : ""}'
          '${proposedPrice==null && cost > 0 ? "متوسط التكلفة ${money(cost)} • اقتراح قابل للتعديل بإضافة 20% ${money((cost * 120 + 99) ~/ 100)} ر.ي\n" : ""}'
          'الرصيد الحالي ${val(i['qty'])} بالوحدة المفردة. أدخل الفرق فقط، وسالبًا للخصم. الصفر يُبقي الرصيد. حد السعر يخص عبوة وصال، و0 يلغي التنبيه.',
      validate: (v) {
    final code = digits(v[1]);
    if (code.isNotEmpty) {
      if (!RegExp(r'^[A-Za-z0-9_.-]{1,48}$').hasMatch(code)) return 'راجع باركود البيع';
      if (code != i['barcode'] && s.catalog.any((row) =>
          row['id'] != i['id'] && _matchCode(row, code))) {
        return 'الباركود مرتبط بصنف آخر في المخزون';
      }
    }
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
        _matchCode(v,search);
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

Future<void> _inbound(BuildContext c,Shop s) async {
  if(!s.own) return;
  final g=s.generation;
  await showModalBottomSheet<void>(context:c,isScrollControlled:true,useSafeArea:true,
    showDragHandle:true,builder:(sheet)=>Consumer(builder:(ctx,ref,_) {
      final live=ref.watch(shopProvider);
      if(!identical(live,s) || !s.valid(g) || !s.own) return const SizedBox.shrink();
      final orders=ref.watch(merchantOrdersProvider).where((o)=>
        (o['status']=='delivered'||o['status']=='returned') && o['id']!=null).toList();
      final failed=ref.watch(merchantOrdersFailureProvider)!=null;
      return SafeArea(child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(ctx).height*.76),
        child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(18,0,18,20),children:[
          heading('استلام من وصال'),
          const Text('اختر من الطلبات المحمّلة لمراجعة الحبات قبل التأكيد. قد تشمل القائمة طلبات سبق استلامها.'),
          const SizedBox(height:12),
          if(failed || orders.isEmpty) _empty(ctx,Icons.local_shipping_outlined,
            failed?'تعذّر تحميل الطلبات':'لا توجد طلبات مسلّمة ظاهرة',
            'راجع سجل طلبات وصال وتأكد من اكتمال التسليم والاتصال.'),
          if(!failed) for(final o in orders)
            tile(ctx,'طلب رقم ${o["order_number"]??o["id"]}',
              o['status']=='returned'?'مطابقة المرتجع':'مراجعة الاستلام',Icons.receipt_long_outlined,
              tap:s.busy?null:() async {
                final id=o['id'].toString();
                Navigator.pop(sheet);
                try {
                  final items=await OrdersService.getOrderItems(id,source:Source.server);
                  if(!c.mounted || !s.valid(g) || !s.own) return;
                  if(items.isEmpty){toast(c,'تعذر قراءة بنود الطلب');return;}
                  final details=items.map((i){
                    final count=val(i['quantity'])-val(i['returned_quantity']);
                    final size=val(i['unit_qty']??i['carton_capacity']??1);
                    return "${i['product_name']}\n$count × $size = ${count*size} حبة";
                  }).join('\n\n');
                  if(await confirm(c,'صافي طلب ${o["order_number"]??id}',
                    '$details\n\nهذه كميات الفاتورة بعد المرتجعات. يطبّق الخادم الفرق فقط عن أي استلام سابق. راجع الأصناف بلا سعر بعد الاستلام.',
                    action:'تأكيد المطابقة') && c.mounted && s.valid(g) && s.own && !s.busy) {
                    await commit(c,s,'receive',{'order':id});
                  }
                }catch(_){if(c.mounted) toast(c,'تعذر إكمال المراجعة. تحقق من سجل المتجر والاتصال.');}
              })
        ])));
    }));
}

List<Widget> stockTools(BuildContext c, Shop s, Widget search, String filter,
        ValueChanged<String> change) =>
    [
      if (s.own) ...[
        _summary(c,Icons.inventory_2_outlined,'رصيد المتجر',
          'قيمة المخزون بالتكلفة • ${money(s.catalog.fold<int>(0,(a,i)=>a+val(i["value"])))} ر.ي',
          stats:[('صنف','${s.catalog.length}'),('عند الحد','${s.low.length}'),
            ('بلا سعر','${s.catalog.where((i)=>val(i["price"])<=0).length}')]),
        _IncomingOrders(s),
        _ExpirySummary(s, change),
        _links(c,[
          ('الكاشير',Icons.point_of_sale_rounded,()=>go(c,'sale')),
          ('مورد آخر',Icons.add_rounded,()=>editStock(c,s)),
          ('النواقص',Icons.playlist_add_check_rounded,()=>go(c,'needs')),
          ('أسعار الجملة',Icons.price_change_outlined,()=>go(c,'prices')),
        ])
      ],
      search,
      _filters(['الكل','منخفض','بلا سعر',if(s.own)...['الصلاحية','بطيء','بخسارة']],filter,change),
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
      leading:_photo(v),color: low ? gold : null,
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
    return TextButton.icon(
        onPressed:s.busy?null:()=>go(c,'stock'),
        icon:const Icon(Icons.inventory_2_outlined),
        label:const Text('تحديث تلقائي عند التسليم • عرض المخزون'));
  }
}

Future<void> _shareSettings(BuildContext c,Shop s) async {
  final g=s.generation;
  String area=(s.data['area']??'').toString().trim();
  bool enabled=area.isNotEmpty;
  String? error;
  final result=await showModalBottomSheet<String>(context:c,showDragHandle:true,
    useSafeArea:true,isScrollControlled:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>
      SafeArea(child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,0,20,20+MediaQuery.viewInsetsOf(ctx).bottom),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          heading('مشاركة النواقص مع وصال'),
          SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,title:Text(enabled?'المشاركة مفعّلة':'المشاركة متوقفة'),
            subtitle:const Text('اختيارية لكل متجر'),value:enabled,onChanged:(v)=>update((){enabled=v;error=null;})),
          const Text('تُجمع أسماء الأصناف المطلوبة وعدد الطلبات الجديدة شهريًا حسب المديرية. لا تُشارك أسماء الزبائن أو المتجر. الإيقاف يوقف الإرسال القادم ويُبقي الإجماليات السابقة.'),
          const SizedBox(height:16),
          if(enabled) TextFormField(initialValue:area,maxLength:36,decoration:InputDecoration(
            labelText:'المديرية',hintText:'مثلاً معين',errorText:error,border:const OutlineInputBorder()),
            onChanged:(v)=>area=v.trim()),
          action('حفظ الإعداد',Icons.check_rounded,(){
            if(enabled && (area.isEmpty || !RegExp(r'^[\u0621-\u064a ]+$').hasMatch(area))){
              update(()=>error='أدخل اسم المديرية بالعربية');return;
            }
            Navigator.pop(ctx,enabled?area:'');
          }),
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء'))
        ])))));
  if(result!=null && c.mounted && s.own && s.valid(g) && result!=(s.data['area']??'')){
    await commit(c,s,'area',{'area':result});
  }
}

List<Widget> needView(BuildContext c, Shop s) => [
      _summary(c,Icons.playlist_add_check_rounded,'احتياجات المتجر',
        'تابع انخفاض الرصيد وطلبات الزبائن في مكان واحد.',
        stats:[('عند الحد','${s.low.length}'),('أصناف مطلوبة','${s.needs.length}'),
          ('مرات الطلب','${s.needs.fold<int>(0,(n,i)=>n+val(i["hits"]))}')]),
      _links(c,[('المخزون',Icons.inventory_2_outlined,()=>go(c,'stock')),
        if(s.own) ('أسعار الجملة',Icons.price_change_outlined,()=>go(c,'prices'))]),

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
            Icons.analytics_outlined,tap:s.busy?null:()=>_shareSettings(c,s)),
      if (s.own) _Replenish(s, key: ValueKey(s.scope)),
      heading('الأكثر طلبًا'),
      if(s.needs.isEmpty) _empty(c,Icons.shopping_basket_outlined,'لا توجد طلبات زبائن مفتوحة',
          'سجّل اسم الصنف المطلوب وحجمه هنا أو من بحث الكاشير عند عدم توفره.'),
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
      if(s.needs.isNotEmpty) const Text(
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
    int down=0, up=0, reached=0;
    final linked=s.catalog.where((i)=>i['product']!=null).length;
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
        if(diff<0) down++;
        if(diff>0) up++;
        if(target) reached++;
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
            trailing: PopupMenuButton<String>(tooltip:'خيارات السعر',
              onSelected:(choice){
                if(choice=='trend'){trend(c,i);return;}
                if(s.own && !s.busy) editStock(c,s,item:i,proposedPrice:choice=='apply'?suggested:null);
              },itemBuilder:(_)=>const [
                PopupMenuItem(value:'trend',child:Text('تاريخ السعر')),
                PopupMenuItem(value:'apply',child:Text('مراجعة المقترح للكاشير')),
                PopupMenuItem(value:'target',child:Text('تعديل تنبيه الشراء'))
              ]),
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
                      _summary(c,Icons.price_change_outlined,'أسعار وصال','العبوات المرتبطة • $linked   |   مقارنة بآخر استلام',
                        stats:loading||error!=null||linked==0?const []:[('انخفض','$down'),('ارتفع','$up'),('بلغ الهدف','$reached')]),
                      _links(c,[
                        ('المخزون',Icons.inventory_2_outlined,()=>go(c,'stock')),
                        ('التموين',Icons.shopping_bag_outlined,()=>go(c,'needs')),
                        if(linked>0) ('مراجعة الفواتير',Icons.move_to_inbox_outlined,() async {
                          await _inbound(c,s);
                          if(mounted) await load();
                        })
                      ]),
                      if(linked>0)...[
                      pane(c,Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                        line(c,'هامش البيع المقترح','$margin٪'),
                        Slider(min:5,max:50,divisions:9,value:margin.toDouble(),label:'$margin٪',
                          onChanged:(v)=>setState(()=>margin=v.round())),
                        Text('نسبة الربح من سعر البيع. تحريك المؤشر لا يغيّر أسعار الكاشير.',style:TextStyle(color:c.textSecondary,fontSize:12))
                      ])),
                      _filters(['الكل','انخفض','ارتفع','بلغ الهدف'],filter,(v)=>setState(()=>filter=v)),
                      ],
                      const SizedBox(height: 12),
                      if (loading)
                        const LinearProgressIndicator()
                      else if (linked==0)
                        _empty(c,Icons.move_to_inbox_outlined,'بانتظار تسليم طلب من وصال',
                          'تظهر المقارنة تلقائيًا بعد التسليم. أصناف الموردين الآخرين لا تدخل في المقارنة.',
                          label:'مراجعة الطلبات المسلّمة',tap:() async {
                            await _inbound(c,s);
                            if(mounted) await load();
                          })
                      else if (error != null)
                        _empty(c,Icons.cloud_off_rounded,'تعذر تحديث الأسعار',error!,label:'إعادة المحاولة',tap:load)
                      else if (cards.isEmpty)
                        _empty(c,Icons.filter_list_rounded,'لا توجد عبوات ضمن هذا الفلتر',
                          'يمكنك تعديل هدف سعر الشراء من المخزون.',label:'عرض كل الأسعار',tap:()=>setState(()=>filter='الكل'))
                      else
                        ...cards
                    ]))));
  }
}
