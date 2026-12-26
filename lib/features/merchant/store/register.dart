part of 'shop.dart';

Future<String?> scan(BuildContext context) async {
  bool read = false;
  return Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (c) => Scaffold(
        appBar: AppBar(title: const Text('مسح باركود الصنف')),
        body: SafeArea(child: Padding(
          padding: const EdgeInsets.all(16),
          child: _LensCamera(onRead: (code) {
            if (read || !c.mounted || ModalRoute.of(c)?.isCurrent != true) return;
            read = true;
            unawaited(HapticFeedback.selectionClick());
            Navigator.pop(c, code);
          }),
        )),
      ),
    ),
  );
}

class Register extends StatefulWidget {
  final Shop shop;
  final String? productId;
  final int pieces, packs;
  final bool lens;
  const Register(this.shop, {super.key, this.productId, this.pieces=0, this.packs=0, this.lens=false});
  @override
  State<Register> createState() => _RegisterState();
}

class _RegisterState extends State<Register> {
  Shop get s => widget.shop;
  final basket = <String, int>{};
  final search = TextEditingController();
  Timer? _scanDelay;
  String query = '';
  bool saving = false;
  bool get launchedInLens => widget.lens;
  late bool inLens = widget.lens;
  bool continuous = false;

  void showLens(bool visible, {bool batch = false}) {
    if (saving || !mounted) return;
    _scanDelay?.cancel();
    FocusScope.of(context).unfocus();
    setState(() {
      inLens = visible;
      continuous = batch;
      query = '';
      search.clear();
    });
  }

  // Share the exact same basket, confirmations and ledger path with the POS.
  Future<void> quickSale(RowData item, int qty, {required bool credit}) async {
    if (basket.isNotEmpty || (credit && s.roles['credit'] != true)) return;
    if (!add(item, qty)) return;
    showLens(false);
    await checkout([item], val(item['price']) * qty, credit);
  }
  @override
  void dispose() {
    _scanDelay?.cancel();
    search.dispose();
    super.dispose();
  }

  bool add(RowData item, int delta) {
    final key = item['id'] as String;
    if (saving || s.busy || !s.opened) return false;
    if (delta > 0 && !basket.containsKey(key) && basket.length >= 60) {
      toast(context, 'الحد الأقصى ٦٠ صنفًا للفاتورة. راجعها أولًا.');
      return false;
    }
    final n = (basket[key] ?? 0) + delta;
    if (n>100000) {toast(context,'الحد الأقصى 100,000 وحدة للصنف');return false;}
    if (delta > 0 && (_expiryDays(item) ?? 0) < 0) {
      toast(context, 'راجع صلاحية ${item["name"]} قبل البيع');
      return false;
    }
    if (delta > 0 && val(item['price']) <= 0) {
      toast(context, 'حدّد سعر بيع الصنف في المخزون أولًا');
      return false;
    }
    if (delta > 0 && n > s.available(item)) {
      toast(context, 'المتاح ${s.available(item)} وحدة فقط');
      return false;
    }
    setState(() {
      if (n <= 0) {
        basket.remove(key);
      } else {
        basket[key] = n;
      }
    });
    return true;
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

  Future<void> pickUnits(RowData item, {int pieces=0, int packs=0, bool editing=false, String? scannedCode}) async {
    if (saving || !s.opened || s.busy) return;
    final g=s.generation, shift=s.shift['id'], id=item['id'];
    final per=packSize(item), price=val(item['price']);
    final options = _saleSizes(item);
    final scanned = scannedCode == null ? null : _scannedUnits(item, scannedCode);
    final reserved=editing?0:(basket[id]??0);
    final left=s.available(item)-reserved;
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
    final qty=await showModalBottomSheet<int>(
      context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      builder:(ctx){
        final ambiguous = scannedCode != null && scanned == null && options.length > 1;
        int factor=scanned ?? (ambiguous ? 0 : packs>0?per:1);
        String text=scanned != null ? '1' : packs>0?'$packs':pieces>0?'$pieces':'';
        int extra=packs>0?pieces:0;
        int revision=0;
        return StatefulBuilder(builder:(ctx,update){
          final count=int.tryParse(digits(text))??0;
          final n=count*factor+extra;
          final allowed=math.min(left,100000-reserved);
          final ok=factor>0 && count>0 && n<=allowed;
          final value=val(item['value']), stock=val(item['qty']);
          final estimated=stock>0 && ok?
              ((BigInt.from(value)*BigInt.from(n)+BigInt.from(stock~/2))~/BigInt.from(stock)).toInt():cost*n;
          void setCount(int next)=>update((){
            text=next<1?'':'$next';
            revision++;
          });
          void unit(int size)=>update((){
            if(size==factor)return;
            factor=size;
            text='';extra=0;revision++;
          });
          return SafeArea(child:SingleChildScrollView(
            padding:EdgeInsets.fromLTRB(18,0,18,14+MediaQuery.viewInsetsOf(ctx).bottom),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
              Row(children:[
                _photo(item),
                const SizedBox(width:12),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(item['name'],style:const TextStyle(fontWeight:FontWeight.w800,fontSize:18)),
                  Text('المتاح • ${packBalance(item,left)}'),
                ])),
                IconButton(tooltip:'إلغاء',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close))
              ]),
              const SizedBox(height:12),
              if (factor == 0) const Text('اختر وحدة البيع لهذا الرمز أولًا'),
              Wrap(spacing:10,children:[
                for (final option in options.entries)
                  ChoiceChip(
                    label: Text('${option.value} • ${money(price * option.key)} ر.ي'),
                    selected: factor == option.key,
                    onSelected: (_) => unit(option.key),
                  ),
              ]),
              if(s.own) Text('متوسط شراء الوحدة ${money(cost)} ر.ي',style:TextStyle(color:ctx.textSecondary)),
              const SizedBox(height:12),
              if (factor > 0) ...[
              Row(children:[
                IconButton.filled(tooltip:'زيادة',onPressed:n+factor<=allowed?()=>setCount(count+1):null,
                  icon:const Icon(Icons.add_rounded)),
                Expanded(child:_Entry(key:ValueKey(revision),initial:text,
                  keyboardType:TextInputType.number,textAlign:TextAlign.center,
                  style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold),
                  inputFormatters:[FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹]')),LengthLimitingTextInputFormatter(6)],
                  decoration:InputDecoration(hintText:'الكمية',labelText:factor==1?'عدد الوحدات':'عدد العبوات',
                    border:OutlineInputBorder(borderRadius:BorderRadius.circular(16))),
                  onChanged:(v)=>update(()=>text=v))),
                IconButton.filledTonal(tooltip:'إنقاص',onPressed:count>0?()=>setCount(count-1):null,
                  icon:const Icon(Icons.remove_rounded))
              ]),
              Wrap(alignment:WrapAlignment.center,spacing:9,children:[
                for(final x in [1,2,5,10]) ActionChip(label:Text('$x'),
                  onPressed:x*factor+extra<=allowed?()=>setCount(x):null)
              ]),
              if(extra>0) TextButton(onPressed:()=>update(()=>extra=0),child:Text('مع $extra حبات إضافية • إزالة الحبات')),
              if(ok)...[
                line(ctx,'$n ${item["unit"]} • الإجمالي','${money(n*price)} ر.ي'),
                if(s.own) line(ctx,'التكلفة التقديرية',money(estimated)),
                if(s.own) line(ctx,'إجمالي الربح التقديري','${money(n*price-estimated)} ر.ي',
                  accent:n*price<estimated?gold:ctx.isDark?mint:pine),
                Text('المتبقي بعد الفاتورة • ${packBalance(item,left-n)}'),
              ] else if(text.isNotEmpty)
                Text(count==0?'أدخل كمية أكبر من صفر':'الكمية تتجاوز المتاح أو حد الفاتورة',style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
              const SizedBox(height:14),
              action(editing?'حفظ الكمية':'إضافة إلى الفاتورة',editing?Icons.check:Icons.add_shopping_cart_rounded,ok?()=>Navigator.pop(ctx,n):null),
              ],
              if(s.own) TextButton(onPressed:()=>Navigator.pop(ctx,-1),child:const Text('تعديل سعر البيع')),
            ])));
        });
      });

    if(!mounted || qty==null || !s.valid(g) || !s.opened || s.shift['id']!=shift) return;
    final current=s.catalog.where((i)=>i['id']==id).firstOrNull;
    if(current==null || val(current['price'])!=price || packSize(current)!=per ||
        (scannedCode != null && (!_matchCode(current, scannedCode) ||
            _scannedUnits(current, scannedCode) != scanned))) {
      toast(context,'تغير الصنف، راجع السعر والعبوة مجددًا');
      return;
    }
    if(qty==-1 && s.own) {
      await editStock(context,s,item:current);
    } else if(qty>0) {
      add(current,editing?qty-(basket[id]??0):qty);
    }
  }

  bool finding=false;
  Future<void> _lookup(String raw,{bool canLink=false}) async {
    if(finding || saving || !mounted || !s.opened)return;
    final code=digits(raw),g=s.generation;
    if(code.isEmpty)return;
    finding=true;
    try{
      final matches=s.catalog.where((i)=>_matchCode(i,code)).toList();
      if(matches.isNotEmpty){
        final item=matches.length==1?matches.single:await _chooseProduct(matches,'اختر العبوة الصحيحة');
        if(item!=null && mounted && s.valid(g)){
          search.clear();
          setState(()=>query='');
          await pickUnits(item, scannedCode: code);
        }
        return;
      }
      if(!canLink)return;
      if(!s.own){toast(context,'اطلب من المالك ربط الباركود بالصنف');return;}
      final choice=await showModalBottomSheet<int>(context:context,showDragHandle:true,
        builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
          heading('باركود غير مرتبط • $code'),
          if(s.catalog.isNotEmpty)ListTile(leading:const Icon(Icons.link),title:const Text('ربطه بصنف موجود'),onTap:()=>Navigator.pop(ctx,1)),
          ListTile(leading:const Icon(Icons.add_box_outlined),title:const Text('إضافة صنف جديد'),onTap:()=>Navigator.pop(ctx,2))
        ])));
      if(!mounted || choice==null || !s.valid(g) || !s.own)return;
      final item=choice==1?await _chooseProduct(s.catalog,'اختر الصنف لربطه بالباركود'):null;
      if(!mounted || !s.valid(g) || (choice==1 && item==null))return;
      if(item!=null && (item['barcode']??'').toString().isNotEmpty){
        if(!await confirm(context,'استبدال الباركود اليدوي؟','سيحل $code محل ${item["barcode"]} لهذا الصنف.') || !mounted || !s.valid(g))return;
      }
      await editStock(context,s,item:item,barcode:code);
    }finally{finding=false;}
  }

  Future<RowData?> _chooseProduct(List<RowData> list,String title){
    String term='';
    return showModalBottomSheet<RowData>(context:context,useSafeArea:true,isScrollControlled:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
        final visible=list.where((i)=>ArabicNormalizer.normalize(i['name']).contains(ArabicNormalizer.normalize(term)) || _matchCode(i, term)).toList();
        return FractionallySizedBox(heightFactor:.82,child:Padding(
          padding:EdgeInsets.fromLTRB(16,8,16,MediaQuery.viewInsetsOf(ctx).bottom),
          child:Column(children:[heading(title),
            TextField(decoration:const InputDecoration(hintText:'ابحث باسم المنتج'),onChanged:(v)=>update(()=>term=v)),
            Expanded(child:ListView.builder(itemCount:visible.length,itemBuilder:(_,index){
              final i=visible[index];
              final pack = packSize(i);
              final hint = pack > 1 ? '${_packName(i)} × $pack • ' : '';
              return ListTile(leading:_photo(i),title:Text(i['name']),
                subtitle:Text('$hint${packBalance(i,s.available(i))} • ${money(i["price"])} ر.ي'),
                onTap:()=>Navigator.pop(ctx,i));
            }))
          ])));
      }));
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
    if (credit && s.roles['credit'] != true) return;
    final shift = s.shift['id'];
    final store = s.scope;
    if (items.any((i) => (_expiryDays(i) ?? 0) < 0)) {
      toast(context, 'تحتوي الفاتورة على صنف منتهي الصلاحية. راجع الأصناف قبل الدفع.');
      return;
    }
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
                        _Entry(
                            initial: input,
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
      if (!mounted || store != s.scope || shift != s.shift['id'] ||
          (credit && s.roles['credit'] != true)) return;
      final live={for(final i in s.catalog)i['id']:i};
      for(final item in items){
        final latest=live[item['id']];
        if (latest != null && (_expiryDays(latest) ?? 0) < 0) {
          toast(context, 'راجع صلاحية ${latest["name"]} قبل البيع');
          return;
        }
        if(latest==null || latest['price']!=item['price'] ||
            basket[item['id']]!>s.available(latest) || !s.opened){
          toast(context,'تغيّر السعر أو الرصيد. راجع الفاتورة قبل التأكيد.');
          return;
        }
      }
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
    if (inLens) return _LensView(this);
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
                _matchCode(i,query)))
        .toList();
    if (query.trim().isEmpty && s.own) {
      final best = rows(s.data['best']).map((e) => e['id']).toSet();
      final hits = {for (final i in found) if (best.contains(i['id'])) i['id']: i};
      found.removeWhere((i) => hits.containsKey(i['id']));
      found.insertAll(0, best.map((id) => hits[id]).whereType<RowData>());
    }
    final list = [...selected, ...found];
    final total =
        selected.fold<int>(0, (n, i) => n + val(i['price']) * basket[i['id']]!);
    final missing=key.isNotEmpty && found.isEmpty && !selected.any((i)=>
        ArabicNormalizer.normalize(i['name']).contains(key) || _matchCode(i,query));
    final units=basket.values.fold<int>(0,(a,b)=>a+b);
    final disabled = total <= 0 || saving || s.busy;
    return PopScope(
        canPop: basket.isEmpty && !saving,
        onPopInvokedWithResult: (didPop, _) async {
          if(didPop || saving)return;
          final g=s.generation, sid=s.shift['id'];
          final keep=await showDialog<bool>(context:c,builder:(ctx)=>AlertDialog(
            title:const Text('الفاتورة لم تُعتمد'),
            content:Text(s.drafts.length>=12?'قائمة المعلّقات ممتلئة. عد للفاتورة أو احذفها.':
              'يمكن استكمالها من المعلّقات خلال هذه الجلسة، قبل إغلاق الوردية.'),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('رجوع')),
              TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('حذف الفاتورة')),
              if(s.drafts.length<12)FilledButton(onPressed:()=>Navigator.pop(ctx,true),
                child:const Text('تعليق وخروج'))
            ]));
          if(!c.mounted || keep==null || !s.valid(g) || s.shift['id']!=sid || saving)return;
          if(keep){park();if(basket.isNotEmpty)return;}
          Navigator.of(c).pop();
        },
        child: Scaffold(
            backgroundColor: c.bgPage,
            appBar: AppBar(title: const Text('الكاشير'), actions: [
              if (basket.isNotEmpty)
                IconButton(tooltip: 'تعليق الفاتورة', onPressed: saving ? null : park,
                    icon: const Icon(Icons.pause_circle_outline)),
              IconButton(
                  tooltip: 'المسح المستمر',
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  onPressed: saving ? null : () => showLens(true, batch: true)),
              if (s.own)
                IconButton(
                    tooltip: 'صنف جديد',
                    onPressed: saving ? null : () => editStock(c, s),
                    icon: const Icon(Icons.add_box_outlined))
            ]),
            body: SafeArea(
                child: ListView.builder(
                    keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
                    key:PageStorageKey('sale:${s.scope}:${key.isEmpty}'),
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
                                  '${s.shift["openedByName"]??s.roles["name"]??""} • ${val(s.shift["count"])} فاتورة في هذه الوردية'),
                                action('مسح متواصل للبيع', Icons.qr_code_scanner_rounded,
                                    saving ? null : () => showLens(true, batch: true)),
                                _links(c,[
                                  ('المخزون',Icons.inventory_2_outlined,()=>go(c,'stock')),
                                  ('النواقص',Icons.playlist_add_check_rounded,()=>go(c,'needs')),
                                  if(s.own && all.isEmpty) ('تحديث الرصيد',Icons.sync,()=>s.refresh())
                                ])
                              ],
                              if (s.drafts.isNotEmpty)
                                tile(c, 'المعلّقة • ${s.drafts.length}', 'استكمال فاتورة أو تبديلها',
                                    Icons.pending_actions, tap: saving ? null : restore),
                              TextField(
                                  controller: search,
                                  textInputAction:TextInputAction.search,
                                  onSubmitted:(v){
                                    _scanDelay?.cancel();
                                    _lookup(v,canLink:RegExp(r'^[0-9]{6,48}$').hasMatch(digits(v)));
                                  },
                                  onChanged:(t){
                                    _scanDelay?.cancel();
                                    setState(()=>query=t);
                                    if(RegExp(r'^[0-9]{6,48}$').hasMatch(digits(t))){
                                      _scanDelay=Timer(const Duration(milliseconds:300),(){
                                        if(mounted && query==t && ModalRoute.of(context)?.isCurrent==true) _lookup(t);
                                      });
                                    }
                                  },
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
                                  s.own?'تُضاف طلبات وصال عند التسليم. يمكنك أيضًا إضافة بضاعة مورد آخر.':'اطلب من المالك إضافة الأصناف.',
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
                                '${money(i['price'])} ر.ي / ${i['unit']}  •  ${packBalance(i,s.available(i))}' +
                                    ((_expiryDays(i) ?? 0) < 0 ? '\nانتهت الصلاحية' : '') +
                                    (qty > 0
                                        ? '\nالمجموع ${money(qty * val(i['price']))} ر.ي'
                                        : ''),
                                qty > 0
                                    ? Icons.check_circle_outline
                                    : Icons.inventory_2_outlined,
                                leading:_photo(i),tap: () => pickUnits(i,pieces:qty,editing:qty>0),
                                trailing: qty == 0
                                    ? IconButton.filledTonal(tooltip:'إضافة وحدة',
                                        onPressed:saving || s.busy?null:(){
                                          if(val(i['price'])>0 && s.available(i)>0){
                                            add(i,1);
                                            unawaited(HapticFeedback.selectionClick());
                                          }else{pickUnits(i);}
                                        },icon:const Icon(Icons.add_rounded))
                                    : Flex(
                                        direction: MediaQuery.sizeOf(c).width<380 || qty>=1000 ||
                                            MediaQuery.textScalerOf(c).scale(14)>17 ? Axis.vertical : Axis.horizontal,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                            IconButton(
                                                tooltip: 'إنقاص',
                                                onPressed: () => add(i, -1),
                                                icon: const Icon(Icons
                                                    .remove_circle_outline)),
                                            Text('$qty',style:const TextStyle(fontWeight:FontWeight.w800)),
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
                      Row(children:[
                        Expanded(child:Text('الإجمالي • $units وحدة')),
                        Expanded(child:AnimatedSwitcher(
                          duration:MediaQuery.disableAnimationsOf(c)?Duration.zero:const Duration(milliseconds:140),
                          child:FittedBox(key:ValueKey(total),fit:BoxFit.scaleDown,
                            child:Text('${money(total)} ر.ي',style:TextStyle(fontSize:24,
                              color:c.isDark?mint:pine,fontWeight:FontWeight.w900)))))
                      ]),
                      if(saving)const LinearProgressIndicator(minHeight:2),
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
