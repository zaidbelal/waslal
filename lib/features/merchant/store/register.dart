part of 'shop.dart';

Future<String?> scan(BuildContext context) async {
  bool read = false;
  return Navigator.push<String>(
      context,
      MaterialPageRoute(
          builder: (c) => Scaffold(
              appBar: AppBar(title: const Text('مسح باركود الصنف')),
              body: Stack(fit: StackFit.expand, children: [
                MobileScanner(
                    errorBuilder: (_, e, child) => const Center(
                        child: Text(
                            'تعذر فتح الكاميرا. تحقق من الإذن أو اكتب الباركود يدويًا.')),
                    onDetect: (event) {
                      final code = event.barcodes.firstOrNull?.rawValue?.trim();
                      if (!read &&
                          code != null &&
                          code.isNotEmpty &&
                          c.mounted &&
                          ModalRoute.of(c)?.isCurrent == true) {
                        read = true;
                        Navigator.pop(c, code);
                      }
                    }),
                Center(
                    child: IgnorePointer(
                        child: Container(
                            width: 255,
                            height: 148,
                            decoration: BoxDecoration(
                                border: Border.all(color: mint, width: 3),
                                borderRadius: BorderRadius.circular(16))))),
              ]))));
}

class Register extends StatefulWidget {
  final Shop shop;
  final String? productId;
  final int pieces, packs;
  const Register(this.shop, {super.key, this.productId, this.pieces=0, this.packs=0});
  @override
  State<Register> createState() => _RegisterState();
}

class _RegisterState extends State<Register> {
  Shop get s => widget.shop;
  final basket = <String, int>{};
  final search = TextEditingController();
  String query = '';
  bool saving = false;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void add(RowData item, int delta) {
    final key = item['id'] as String;
    if (saving) return;
    final n = (basket[key] ?? 0) + delta;
    if (delta > 0 && val(item['price']) <= 0) {
      toast(context, 'حدّد سعر بيع الصنف في المخزون أولًا');
      return;
    }
    if (delta > 0 && n > s.available(item)) {
      toast(context, 'لا تكفي الكمية المتاحة');
      return;
    }
    setState(() {
      if (n <= 0) {
        basket.remove(key);
      } else {
        basket[key] = n;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.productId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !s.opened) return;
        final item = s.catalog.where((i)=>i['id']==widget.productId).firstOrNull;
        if (item != null) pickUnits(item, pieces:widget.pieces, packs:widget.packs);
      });
    }
  }

  Future<void> pickUnits(RowData item, {int pieces=0, int packs=0}) async {
    if (saving || !s.opened || s.busy) return;
    final g=s.generation, shift=s.shift['id'], id=item['id'];
    final per=packSize(item), price=val(item['price']);
    final left=s.available(item)-(basket[id]??0);
    if (price<=0) {
      if (s.own) {
        await editStock(context,s,item:item);
        if (mounted && s.valid(g)) toast(context,'بعد حفظ السعر، اختر الصنف مرة أخرى');
      } else {
        toast(context,'اطلب من المالك تحديد سعر البيع');
      }
      return;
    }
    if (left<=0) {
      if(s.available(item)==0 && !s.offline && s.queue.isEmpty){
        if(await confirm(context,'نفد الصنف','هل سجّل زبون طلبًا على ${item["name"]}؟',action:'إضافة للنواقص') &&
            mounted && s.valid(g)){
          await commit(context,s,'need',{'title':item['name']});
        }
      } else {
        toast(context,'لا توجد كمية إضافية متاحة');
      }
      return;
    }
    if (packs>0 && per==1) { toast(context,'سعة الكرتون غير محددة'); return; }
    final cost=averageCost(item);
    final qty=await showDialog<int>(context:context,builder:(ctx) {
      String single='$pieces', box='$packs';
      return StatefulBuilder(builder:(ctx,update) {
        int parse(String v)=>v.trim().isEmpty ? 0 : int.tryParse(digits(v))??-1;
        final a=parse(single), b=parse(box), n=a+b*per;
        final ok=a>=0 && b>=0 && n>0 && n<=left && n+(basket[id]??0)<=100000;
        Widget amountField(String label,String initial,ValueChanged<String> change) =>
            Padding(padding:const EdgeInsets.only(top:12),child:TextFormField(
              initialValue:initial, keyboardType:TextInputType.number,maxLength:6,
              decoration:InputDecoration(counterText:'',labelText:label,border:const OutlineInputBorder()),
              onChanged:(v)=>update(()=>change(v))));
        return AlertDialog(scrollable:true,title:Text(item['name']),content:Column(
          crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text('متاح للإضافة • ${packBalance(item,left)}'),
          Text('بيع الوحدة ${money(price)} ر.ي'),
          if(s.own) Text('آخر شراء للوحدة ${money(item['purchase'])} • المتوسط ${money(cost)} ر.ي'),
          if(per>1) amountField('${item['pack']} × $per • ${money(price*per)} ر.ي',box,(v)=>box=v),
          amountField('${item['unit']} مفردة',single,(v)=>single=v),
          const SizedBox(height:12),
          Text(ok?'$n ${item['unit']} • ${money(n*price)} ر.ي':'راجع الكمية والرصيد المتاح'),
          if(s.own && price<cost) const Text('تنبيه • سعر البيع أقل من التكلفة'),
        ]),actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')),
          if(s.own) TextButton(onPressed:()=>Navigator.pop(ctx,-1),child:const Text('تعديل السعر')),
          FilledButton(onPressed:ok?()=>Navigator.pop(ctx,n):null,child:const Text('إضافة للفاتورة'))
        ]);
      });
    });
    if(!mounted || qty==null || !s.valid(g) || !s.opened || s.shift['id']!=shift) return;
    final current=s.catalog.where((i)=>i['id']==id).firstOrNull;
    if(current==null || val(current['price'])!=price || packSize(current)!=per) {
      toast(context,'تغير الصنف، راجع السعر والعبوة مجددًا');
      return;
    }
    if(qty==-1 && s.own) {
      await editStock(context,s,item:current);
    } else if(qty>0) {
      add(current,qty);
    }
  }

  Future<void> barcode() async {
    final code = await scan(context);
    if (!mounted || code == null) return;
    final match = s.catalog.where((p) => p['barcode'] == code).firstOrNull;
    if (match != null) {
      await pickUnits(match);
      return;
    }
    if (s.own &&
        await confirm(
            context, 'باركود جديد', 'إضافة صنف خاص بمتجرك بهذا الباركود؟',
            action: 'إضافة صنف')) {
      if (mounted) await editStock(context, s, barcode: code);
    } else if (mounted) {
      toast(context, 'الباركود غير موجود في المخزون');
    }
  }

  Future<RowData?> pickCustomer() async {
    String text = '';
    return showModalBottomSheet<RowData>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => FractionallySizedBox(
            heightFactor: .84,
            child: StatefulBuilder(builder: (c, update) {
              final list = s.people
                  .where((v) => ArabicNormalizer.normalize(v['name'])
                      .contains(ArabicNormalizer.normalize(text)))
                  .toList();
              return Padding(
                  padding: EdgeInsets.fromLTRB(
                      16, 12, 16, MediaQuery.viewInsetsOf(c).bottom),
                  child: Column(children: [
                    TextField(
                        decoration: const InputDecoration(
                            labelText: 'اسم عميل الدفتر',
                            prefixIcon: Icon(Icons.search)),
                        onChanged: (v) => update(() => text = v)),
                    if (list.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              'لم نجد عميلًا. أضفه من دفتر الديون أولًا.')),
                    Expanded(
                        child: ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (ctx, i) => ListTile(
                                title: Text(list[i]['name']),
                                subtitle: Text(
                                    'رقم الحساب • ${list[i]['id'].toString().split('').reversed.take(6).toList().reversed.join()}'),
                                onTap: () => Navigator.pop(c, list[i])))),
                    if (s.data['morePeople'] == true)
                      TextButton(
                          onPressed: () async {
                            await s.more('people');
                            if (c.mounted) update(() {});
                          },
                          child: const Text('المزيد من العملاء'))
                  ]));
            })));
  }

  void park() {
    if (saving || basket.isEmpty) return;
    if (s.drafts.length >= 12) {
      toast(context, 'استكمل إحدى الفواتير المعلّقة أولًا');
      return;
    }
    setState(() {
      s.drafts.add(Map.of(basket));
      basket.clear();
      query = '';
      search.clear();
    });
    toast(context, 'عُلّقت مؤقتًا لهذه الجلسة فقط، دون خصم أي مخزون.');
  }

  Future<void> restore() async {
    final generation = s.generation;
    final index = await showModalBottomSheet<int>(context: context, showDragHandle: true,
      builder: (ctx) => SafeArea(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(15),
        children: [
          heading('الفواتير المعلّقة لهذه الجلسة'),
          const Text('لا يُحجز المخزون. ستُراجع الكميات بأسعار الكاشير الحالية.'),
          for (int k = 0; k < s.drafts.length; k++)
            ListTile(title: Text('فاتورة ${k+1} • ${s.drafts[k].length} أصناف'),
              subtitle: Text(s.catalog.where((i) => s.drafts[k].containsKey(i['id']))
                  .take(3).map((v) => v['name']).join('، ')),
              onTap: () => Navigator.pop(ctx, k)),
        ])));
    if (!mounted || !s.valid(generation) || index == null || index >= s.drafts.length) return;
    setState(() {
      final resumed = s.drafts.removeAt(index);
      if (basket.isNotEmpty) s.drafts.add(Map.of(basket));
      basket..clear()..addAll(resumed);
      query = '';
      search.clear();
    });
  }

  Future<void> checkout(List<RowData> items, int total, bool credit, {bool split = false}) async {
    if (saving || s.busy || !s.opened || items.isEmpty) return;
    final shift = s.shift['id'];
    final store = s.scope;
    if (items.length != basket.length ||
        items.any((i) => basket[i['id']]! > s.available(i))) {
      toast(context, 'راجع الكميات المتوفرة أولًا');
      return;
    }
    setState(() => saving = true);
    try {
      RowData? customer;
      int paid = total;
      if (credit) {
        customer = await pickCustomer();
        if (customer == null || !mounted) return;
        if (split) {
          final result = await ask(context, 'تقسيم المبلغ', ['المقبوض نقدًا بالريال'],
            help: 'الإجمالي ${money(total)} ر.ي • الباقي سيُسجّل على الدفتر.',
            numeric: {0}, action: 'مراجعة',
            validate: (v) {
              final cash = amount(v.first) ?? 0;
              return cash > 0 && cash < total ? null : 'أدخل مبلغًا موجبًا أقل من الإجمالي';
            });
          if (!mounted || result == null) return;
          paid = amount(result.first)!;
        }
        if (!await confirm(context, split ? 'مراجعة الدفع المقسّم' : 'تسجيل بيع آجل',
            '${split ? 'نقدًا ${money(paid)} ر.ي\n' : ''}إضافة ${money(split ? total-paid : total)} ر.ي إلى حساب ${customer['name']} وخصم البضاعة من المخزون؟',
            action: 'تسجيل الدين')) return;
      } else {
        String input = (total / 100).toStringAsFixed(2);
        final result = await showDialog<int>(
            context: context,
            builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
                  final value = amount(input);
                  final ok = value != null && value >= total;
                  return AlertDialog(
                      scrollable: true,
                      title: const Text('الدفع النقدي'),
                      content:
                          Column(mainAxisSize: MainAxisSize.min, children: [
                        line(ctx, 'المطلوب', '${money(total)} ر.ي'),
                        const SizedBox(height: 14),
                        TextFormField(
                            initialValue: input,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'المبلغ المستلم',
                                border: OutlineInputBorder()),
                            onChanged: (v) => update(() => input = v)),
                        line(
                            ctx,
                            'الباقي',
                            ok
                                ? '${money(value - total)} ر.ي'
                                : 'المبلغ غير كافٍ',
                            accent: ok ? mint : gold),
                        if (s.offline)
                          const Text(
                              'دون اتصال. ستبقى الفاتورة معلّقة حتى تأكيد الخادم.')
                      ]),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('رجوع')),
                        FilledButton(
                            onPressed:
                                ok ? () => Navigator.pop(ctx, value) : null,
                            child: const Text('تأكيد القبض'))
                      ]);
                }));
        if (result == null) return;
        paid = result;
      }
      if (!mounted || store != s.scope || shift != s.shift['id']) return;
      final body = {
        'shift': shift,
        'customer': customer?['id'] ?? '',
        'paid': paid,
        'lines': [
          for (final i in items)
            {'id': i['id'], 'qty': basket[i['id']], 'price': i['price']}
        ]
      };
      if (await commit(context, s, split ? 'split' : 'sale', body) && mounted) {
        setState(() {
          basket.clear();
          query = '';
          search.clear();
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (!s.opened)
      return Scaffold(
          appBar: AppBar(title: const Text('الكاشير')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            ...notices(c, s),
            _summary(c,Icons.point_of_sale_rounded,'قبل أول عملية بيع',
                'أدخل رصيد الدرج الافتتاحي لمطابقته مع النقد الفعلي عند إغلاق الوردية.'),
            _links(c,[('الورديات',Icons.schedule_rounded,()=>go(c,'team')),
              ('المخزون',Icons.inventory_2_outlined,()=>go(c,'stock'))]),
            action('فتح الوردية', Icons.lock_open_rounded,
                s.busy || s.data.isEmpty ? null : () => openShift(c, s))
          ]));
    final all = s.catalog,
        selected = all.where((i) => basket.containsKey(i['id'])).toList();
    final key = ArabicNormalizer.normalize(query);
    final found = all
        .where((i) =>
            !basket.containsKey(i['id']) &&
            (key.isEmpty ||
                ArabicNormalizer.normalize(i['name']).contains(key) ||
                i['barcode'] == digits(query)))
        .toList();
    if (query.trim().isEmpty && s.own) {
      final best = rows(s.data['best']).map((e) => e['id']).toList();
      final hits = {for (final i in found) if (best.contains(i['id'])) i['id']: i};
      found.removeWhere((i) => hits.containsKey(i['id']));
      found.insertAll(0, best.map((id) => hits[id]).whereType<RowData>());
    }
    final list = [...selected, ...found];
    final total =
        selected.fold<int>(0, (n, i) => n + val(i['price']) * basket[i['id']]!);
    final missing=key.isNotEmpty && found.isEmpty && !selected.any((i)=>
        ArabicNormalizer.normalize(i['name']).contains(key) || i['barcode']==digits(query));
    final units=basket.values.fold<int>(0,(a,b)=>a+b);
    final disabled = total <= 0 || saving || s.busy;
    return PopScope(
        canPop: basket.isEmpty && !saving,
        onPopInvokedWithResult: (didPop, _) async {
          if (!didPop &&
              !saving &&
              await confirm(c, 'مغادرة الكاشير',
                  'سيُحذف محتوى الفاتورة غير المؤكدة فقط.') &&
              c.mounted) {
            Navigator.of(c).pop();
          }
        },
        child: Scaffold(
            backgroundColor: c.bgPage,
            appBar: AppBar(title: const Text('الكاشير'), actions: [
              if (basket.isNotEmpty)
                IconButton(tooltip: 'تعليق الفاتورة', onPressed: saving ? null : park,
                    icon: const Icon(Icons.pause_circle_outline)),
              IconButton(
                  tooltip: 'مسح الباركود',
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  onPressed: saving ? null : barcode),
              if (s.own)
                IconButton(
                    tooltip: 'صنف جديد',
                    onPressed: saving ? null : () => editStock(c, s),
                    icon: const Icon(Icons.add_box_outlined))
            ]),
            body: SafeArea(
                child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: list.length + 1,
                    itemBuilder: (ctx, index) {
                      if (index == 0)
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...notices(c, s),
                              if(basket.isEmpty && key.isEmpty)...[
                                _summary(c,Icons.point_of_sale_rounded,'الوردية مفتوحة',
                                  '${s.roles["name"]??""} • ${val(s.shift["count"])} فاتورة في هذه الوردية'),
                                action('مسح باركود للبيع',Icons.qr_code_scanner_rounded,saving?null:barcode),
                                _links(c,[
                                  ('المخزون',Icons.inventory_2_outlined,()=>go(c,'stock')),
                                  ('النواقص',Icons.playlist_add_check_rounded,()=>go(c,'needs')),
                                  if(s.own && all.isEmpty) ('استلام وصال',Icons.move_to_inbox_outlined,()=>_inbound(c,s))
                                ])
                              ],
                              if (s.drafts.isNotEmpty)
                                tile(c, 'المعلّقة • ${s.drafts.length}', 'استكمال فاتورة أو تبديلها',
                                    Icons.pending_actions, tap: saving ? null : restore),
                              TextField(
                                  controller: search,
                                  onChanged: (t) => setState(() => query = t),
                                  decoration: InputDecoration(
                                      hintText: 'اسم الصنف أو الباركود',
                                      suffixIcon:query.isEmpty?null:IconButton(tooltip:'مسح البحث',
                                        onPressed:()=>setState((){search.clear();query='';}),icon:const Icon(Icons.close)),
                                      prefixIcon: const Icon(Icons.search_rounded))),
                              const SizedBox(height:12),
                              if(missing)
                                _empty(c,Icons.search_off_rounded,'لم نجد الصنف',
                                  'تأكد من الاسم أو سجّل طلب الزبون ضمن النواقص.',
                                  label:'تسجيل طلب زبون',tap:s.busy||saving?null:() async {
                                    final g=s.generation;
                                    final value=await ask(c,'إضافة إلى النواقص',['اسم الصنف وحجمه'],
                                      initial:[RegExp(r'^\d+$').hasMatch(digits(query))?'':query.trim()],
                                      help:'اكتب اسم المنتج فقط، دون أي بيانات للزبون.',action:'تسجيل الطلب');
                                    if(value==null || !mounted || !s.valid(g)) return;
                                    if(await commit(context,s,'need',{'title':value.first}) && mounted){
                                      setState((){search.clear();query='';});
                                    }
                                  })
                              else if(all.isEmpty)
                                _empty(c,Icons.inventory_2_outlined,'أضف أول صنف للبيع',
                                  s.own?'استلم طلبًا من وصال أو أضف بضاعة المورد وحدد سعر البيع.':'اطلب من المالك إضافة الأصناف.',
                                  label:s.own?'إضافة صنف من مورد':null,tap:s.own?()=>editStock(c,s):null),
                              if(list.isNotEmpty) heading(selected.isEmpty?'اختر أصناف البيع':'الفاتورة • ${selected.length} أصناف')
                            ]);
                      final i = list[index - 1], qty = basket[i['id']] ?? 0;
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (index == selected.length + 1 &&
                                selected.isNotEmpty)
                              heading('باقي المخزون'),
                            tile(
                                c,
                                i['name'],
                                '${money(i['price'])} ر.ي / ${i['unit']}  •  متاح ${s.available(i)}' +
                                    (qty > 0
                                        ? '\nالمجموع ${money(qty * val(i['price']))} ر.ي'
                                        : ''),
                                qty > 0
                                    ? Icons.check_circle_outline
                                    : Icons.inventory_2_outlined,
                                tap: () => pickUnits(i),
                                trailing: qty == 0
                                    ? const Icon(Icons.add_circle_outline)
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                            IconButton(
                                                tooltip: 'إنقاص',
                                                onPressed: () => add(i, -1),
                                                icon: const Icon(Icons
                                                    .remove_circle_outline)),
                                            Text('$qty'),
                                            IconButton(
                                                tooltip: 'إضافة',
                                                onPressed: () => add(i, 1),
                                                icon: const Icon(
                                                    Icons.add_circle_rounded,
                                                    color: mint))
                                          ]))
                          ]);
                    })),
            bottomNavigationBar: basket.isEmpty?null:SafeArea(
                child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                    color: c.bgCard,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      line(c,'الإجمالي • $units وحدة', '${money(total)} ر.ي',accent:c.isDark?mint:pine),
                      if(s.offline || s.queue.isNotEmpty)
                        const Text('تنتظر المبيعات تأكيد الخادم بعد المزامنة.',style:TextStyle(fontSize:12)),
                      if (s.roles['credit'] == true && val(s.data['deskVersion']) >= 2)
                        TextButton.icon(onPressed: disabled || s.offline || s.queue.isNotEmpty
                            ? null : () => checkout(selected, total, true, split: true),
                          icon: const Icon(Icons.call_split_rounded), label: const Text('تقسيم بين النقد والدفتر')),
                      Row(children: [
                        Expanded(
                            child: action(
                                'نقدًا',
                                Icons.payments,
                                disabled
                                    ? null
                                    : () => checkout(selected, total, false))),
                        if (s.roles['credit'] == true) ...[
                          const SizedBox(width: 9),
                          Expanded(
                              child: action(
                                  'آجل',
                                  Icons.auto_stories,
                                  disabled
                                      ? null
                                      : () => checkout(selected, total, true)))
                        ]
                      ])
                    ])))));
  }
}
