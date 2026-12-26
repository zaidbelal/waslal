part of 'shop.dart';

Future<void> _partial(BuildContext c, Shop s, RowData sale) async {
  if (!s.own || s.offline || s.busy || s.queue.isNotEmpty) {
    toast(c, 'حدّث المزامنة قبل إرجاع البضاعة.');
    return;
  }
  final g = s.generation;
  final item = await showModalBottomSheet<RowData>(
    context: c, showDragHandle: true, useSafeArea: true,
    builder: (ctx) => SafeArea(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16),
      children: [
        heading('الصنف المراد إرجاعه'),
        for (final line in rows(sale['lines']))
          if (val(line['qty']) > val(line['returned']))
            ListTile(title: Text(line['name']),
              subtitle: Text('قابل للإرجاع • ${val(line['qty']) - val(line['returned'])} ${line['unit']}'),
              onTap: () => Navigator.pop(ctx, line)),
      ])));
  if (item == null || !c.mounted || !s.valid(g)) return;
  final left = val(item['qty']) - val(item['returned']);
  final qty = await ask(c, 'إرجاع ${item['name']}', ['الكمية'], numeric: {0},
    initial: ['1'], action: 'مراجعة', validate: (v) {
      final n = int.tryParse(digits(v.first)) ?? 0;
      return n >= 1 && n <= left ? null : 'أدخل من ١ إلى $left';
    });
  if (!c.mounted || qty == null || !s.valid(g)) return;
  final n = int.parse(digits(qty.first));
  if (await confirm(c, 'تأكيد الاسترجاع',
      'أعد ${money(n*val(item['price']))} ر.ي نقدًا واستلم $n ${item['unit']} إلى المخزون. يُسجّل المرتجع في وردية البيع.',
      action: 'تأكيد الإرجاع') && c.mounted && s.valid(g)) {
    await commit(c, s, 'partial', {'sale':sale['id'], 'shift':sale['shift'], 'item':item['id'],
        'qty':n,'previously':val(item['returned'])});
  }
}

Future<void> _export(BuildContext c, String id, String title, List<String> entries) async {
  try {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      textDirection: pw.TextDirection.rtl,
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      build: (ctx) => [
        pw.Text('وصال    •    $title', style: pw.TextStyle(font: bold, fontSize: 21)),
        pw.Divider(),
        for (final row in entries)
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 5),
            child: pw.Text(row, style: pw.TextStyle(font: font, fontSize: 12))),
      ]));
    final bytes = await doc.save();
    if (c.mounted) await Printing.sharePdf(bytes: bytes, filename: 'Wissal-$id.pdf');
  } catch (_) { if (c.mounted) toast(c, 'تعذر تجهيز ملف PDF.'); }
}

Future<void> _receipt(BuildContext c, RowData sale) {
  final lines = rows(sale['lines']);
  final back = lines.fold<int>(0, (a,i) => a + val(i['returned'])*val(i['price']));
  return _export(c, sale['id'], sale['voided'] == true ? 'فاتورة ملغاة' : 'فاتورة بيع', [
    'رقم العملية  ${sale['id']}',
    '${stamp(sale['at'])}   •   ${sale['staff']}',
    for (final l in lines)
      '${l['name']}   •   ${l['qty']} ${l['unit']} × ${money(l['price'])} = ${money(val(l['qty'])*val(l['price']))} ر.ي'
        '${val(l['returned']) > 0 ? '    مرتجع ${l['returned']}' : ''}',
    'قيمة الفاتورة الأصلية    ${money(sale['amount'])} ر.ي',
    if (back > 0) 'المرتجعات   ${money(back)} ر.ي',
    if (sale['voided'] != true) ...[
      'نقدًا   ${money(val(sale['cashPart'] ?? (sale['method']=='cash' ? sale['amount'] : 0))-back)} ر.ي',
      'آجل   ${money(sale['creditPart'] ?? (sale['method']=='credit' ? sale['amount'] : 0))} ر.ي',
      'الصافي  ${money(val(sale['amount'])-back)} ر.ي',
    ],
  ]);
}

List<RowData> _expiring(Shop s, int within) {
  final now = DateTime.parse(dayNow());
  return s.catalog.where((i) {
    final exp = DateTime.tryParse(i['expiry'] ?? '');
    return s.available(i)>0 && exp != null && exp.difference(now).inDays <= within;
  }).toList()..sort((a,b) => a['expiry'].toString().compareTo(b['expiry'].toString()));
}

int? _daysLeft(Shop s, RowData item) {
  if (s.available(item) == 0) return 0;
  final days = DateTime.parse(s.today).difference(
      DateTime.parse(iso(sanaa(val(item['created']))))).inDays + 1;
  if (val(item['created']) == 0 || days < 7 || val(item['sold']) <= 0) return null;
  return (s.available(item)*days/val(item['sold'])).ceil();
}

int _suggest(Shop s, RowData i) {
  final days = DateTime.parse(s.today).difference(DateTime.parse(iso(sanaa(val(i['created']))))).inDays + 1;
  final units = days >= 7 && val(i['created']) > 0 ? (7*val(i['sold'])/days).ceil() : 0;
  final capacity = math.max(1, val(i['per']));
  final target = math.max(val(i['low']) + 1, units);
  return ((target-s.available(i))/capacity).ceil().clamp(1, 999).toInt();
}

class _Replenish extends StatefulWidget {
  final Shop shop;
  const _Replenish(this.shop,{super.key});
  @override
  State<_Replenish> createState() => _ReplenishState();
}

class _ReplenishState extends State<_Replenish> {
  final counts = <String,int>{};
  bool all = false;
  @override
  Widget build(BuildContext c) {
    final s = widget.shop;
    final items = s.catalog.where((i)=>s.available(i)<=val(i['low']) ||
        (_daysLeft(s,i) ?? 99) <= 2).toList()
      ..sort((a,b) => (_daysLeft(s,a) ?? 999).compareTo(_daysLeft(s,b) ?? 999));
    if (items.isEmpty) return const SizedBox.shrink();
    final links = items.where((i)=>i['product'] != null).toList();
    int count(RowData i) => counts[i['id']] ?? _suggest(s,i);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children:[
      heading('قارب النفاد • ${items.length}'),
      const Text('التقدير حسب متوسط البيع منذ إضافة الصنف بعد أسبوع من البيانات، وحد إعادة الطلب. راجع العبوات قبل الشراء.'),
      const SizedBox(height: 12),
      for (final i in items.take(all ? items.length : 4))
        pane(c, Column(crossAxisAlignment: CrossAxisAlignment.stretch,children:[
          Text(i['name'], style: const TextStyle(fontSize:16,fontWeight:FontWeight.w800)),
          line(c, 'المتبقي  ${s.available(i)} ${i['unit']}',
              _daysLeft(s,i) == null ? 'بلغ حد الطلب' : _daysLeft(s,i) == 0 ? 'نفد' :
              'نحو ${_daysLeft(s,i)} يوم',accent:gold),
          if (i['product']!=null)
            Row(children:[
              Expanded(child:Text('المقترح • ${i['pack']}')),
              IconButton(tooltip:'إنقاص', icon:const Icon(Icons.remove_circle_outline),
                  onPressed:count(i)==0?null:()=>setState(()=>counts[i['id']]=count(i)-1)),
              Text('${count(i)}', style: const TextStyle(fontWeight:FontWeight.bold)),
              IconButton(tooltip:'زيادة',icon:const Icon(Icons.add_circle_outline),
                  onPressed:count(i)>=999?null:()=>setState(()=>counts[i['id']]=count(i)+1)),
            ])
          else TextButton(onPressed: ()=>Navigator.push(c,MaterialPageRoute(
              builder:(_)=>NeedSearch(i['name']))), child:const Text('ابحث عن بديل في وصال')),
        ])),
      if (items.length > 4) TextButton(onPressed:()=>setState(()=>all=!all),
          child:Text(all?'عرض أقل':'عرض بقية النواقص')),
      if (links.isNotEmpty)
        action('مراجعة سلة التموين',Icons.shopping_bag_outlined,(){
          final chosen = links.where((i)=>count(i)>0).map((i)=><String,dynamic>{...i,'suggestion':count(i)}).toList();
          if (chosen.isEmpty) { toast(c,'اختر عبوة واحدة على الأقل'); return; }
          refill(c,chosen);
        }),
      const Divider(),
      heading('طلبات الزبائن والعمال'),
    ]);
  }
}

Future<void> _countStock(BuildContext c, Shop s, RowData item) async {
  final generation = s.generation;
  if (s.queue.isNotEmpty || s.offline) { toast(c,'أكمل المزامنة قبل الجرد'); return; }
  final count = await ask(c, 'جرد ${item['name']}', ['الرصيد الفعلي'],
      numeric:{0}, action:'مراجعة', help:'المسجّل ${item['qty']} ${item['unit']}',
      validate:(v) => (int.tryParse(digits(v.first)) ?? -1) < 0 ? 'أدخل عددًا صحيحًا' : null);
  if (count==null || !c.mounted || !s.valid(generation)) return;
  final diff = int.parse(digits(count.first))-val(item['qty']);
  if (diff==0) { toast(c,'الرصيد مطابق'); return; }
  final cost = diff > 0 ? await ask(c, 'زيادة في الجرد', ['تكلفة الوحدة بالريال'],
      numeric:{0},initial:[fieldMoney(item['purchase'])],validate:(v)=> (amount(v.first)??0)>0?null:'أدخل تكلفة صحيحة') : null;
  if (!c.mounted || !s.valid(generation) || (diff>0 && cost==null)) return;
  if (!await confirm(c,'تسوية المخزون','فرق الجرد $diff ${item['unit']}. هل تعتمد الرصيد الفعلي؟')
      || !c.mounted || !s.valid(generation)) return;
  await commit(c,s,'item',{
    'item': item['id'], 'name':item['name'], 'revision':item['revision'],
    'barcode':item['barcode']??'', 'unit':item['unit'], 'price':val(item['price']),
    'add':diff, 'cost': cost == null ? 0 : amount(cost.first),
    'low':val(item['low']), 'expiry':item['expiry']??'', 'target':val(item['target']),
    'audit':true,
  });
}

class _ExpirySummary extends StatelessWidget {
  final Shop shop;
  final ValueChanged<String> filter;
  const _ExpirySummary(this.shop,this.filter);
  @override
  Widget build(BuildContext c) {
    final list = _expiring(shop,30);
    if (list.isEmpty) return const SizedBox.shrink();
    final now = DateTime.parse(dayNow());
    int count(int a,int b) => list.where((i) {
      final d = DateTime.parse(i['expiry']).difference(now).inDays;
      return d>=a && d<=b;
    }).length;
    return tile(c, 'تنبيه الصلاحية • ${list.length}',
      'منتهي ${count(-9999999,-1)}   •   حتى ٧ أيام ${count(0,7)}\n٨–١٥ يومًا ${count(8,15)}   •   ١٦–٣٠ يومًا ${count(16,30)}',
      Icons.event_busy_outlined,color:gold,tap:()=>filter('الصلاحية'));
  }
}

Future<void> _annual(BuildContext c,Shop s) async {
  if (!s.own || s.offline || s.busy) return;
  final g = s.generation;
  final now = DateTime.parse(s.today).year;
  final y = await showModalBottomSheet<int>(context:c,showDragHandle:true,builder:(ctx)=>
    SafeArea(child:ListView(shrinkWrap:true,children:[
      for (int k=now;k>=now-4;k--)
        ListTile(title:Text('سنة $k'),leading:const Icon(Icons.calendar_month_outlined),
          onTap:()=>Navigator.pop(ctx,k)),
    ])));
  if (y==null || !c.mounted || !s.valid(g)) return;
  try {
    final data=await request({'kind':'annual','year':y,'owner':s.owner});
    if (!s.valid(g) || !c.mounted || !s.own) return;
    final months = rows(data['months']);
    final result = months.fold<int>(0,(n,v)=>n+net(v));
    await showModalBottomSheet<void>(context:c,showDragHandle:true,isScrollControlled:true,
      useSafeArea:true,builder:(ctx)=>FractionallySizedBox(heightFactor:.82,
        child:SafeArea(child:ListView(padding:const EdgeInsets.all(18),children:[
          heading('سنة $y • من العمليات المؤكدة فقط'),
          line(ctx,'بعد المصاريف','${money(result)} ر.ي',accent:result>=0?mint:gold),
          for(final m in months)
            if(y<now || val(m['month'])<=DateTime.parse(s.today).month)
              ExpansionTile(
                key: PageStorageKey('month:${s.scope}:$y:${m["month"]}'),
                title:Text('شهر ${m['month']}'),trailing:Text('${money(net(m))} ر.ي'),
                children:[
                  line(ctx,'المبيعات',money(m['sales'])),
                  line(ctx,'تكلفة البضاعة',money(m['cost'])),
                  line(ctx,'المصروفات',money(m['expense'])),
                ]),
          action('تصدير التقرير',Icons.picture_as_pdf_outlined,()=>_export(ctx,'report-$y','تقرير $y',[
            'بعد المصاريف  ${money(result)} ر.ي',
            for(final m in months)
              if(y<now || val(m['month'])<=DateTime.parse(s.today).month)
                'شهر ${m['month']}    المبيعات ${money(m['sales'])}   التكلفة ${money(m['cost'])}   المصاريف ${money(m['expense'])}   النتيجة ${money(net(m))}',
          ])),
        ]))));
  }catch(e){if(c.mounted)toast(c,explain(e));}
}

class _ProfitPanel extends StatefulWidget {
  final Shop shop;
  const _ProfitPanel(this.shop,{super.key});
  @override
  State<_ProfitPanel> createState()=>_ProfitPanelState();
}
class _ProfitPanelState extends State<_ProfitPanel> {
  int period = 1;
  @override
  Widget build(BuildContext c) {
    final s=widget.shop;
    final current=sumDays(s,'net',period);
    final past=sumDays(s,'net',period,skip:period);
    final diff=current-past;
    final figures = <String,String>{
      'إجمالي المبيعات':money(sumDays(s,'sales',period)),
      'تكلفة المبيعات':money(sumDays(s,'cost',period)),
      'المصروفات':money(sumDays(s,'expense',period)),
      'بعد المصاريف':money(current),
    };
    final value=s.catalog.fold<int>(0,(n,i)=>n+val(i['value']));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:7,children:[
        for(final i in [1,7,30])
          ChoiceChip(label:Text(i==1?'اليوم':(i==7?'آخر 7 أيام':'آخر 30 يومًا')),
            selected:period==i,onSelected:(_)=>setState(()=>period=i)),
      ]),
      const SizedBox(height:10),
      Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(23),gradient:const LinearGradient(
            colors:[Color(0xff064532),Color(0xff102e29)])),
        child:DefaultTextStyle.merge(style:const TextStyle(color:Colors.white),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('بعد المصاريف المسجلة'),
            Text('${money(current)} ر.ي',style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),
            Text(diff==0?'لم تتغير النتيجة عن الفترة السابقة':
                '${diff>0?'زيادة':'انخفاض'} ${money(diff.abs())} ر.ي عن الفترة السابقة'),
          ]))),
      const SizedBox(height:10),
      pane(c,Column(children:[
        for(final e in figures.entries)
          InkWell(onTap:()=>go(c,'history'),child:line(c,e.key,e.value)),
        const Divider(),
        line(c,'المخزون المؤكد بالتكلفة','${money(value)} ر.ي'),
        const Text('اضغط مبلغًا لمراجعة العمليات. التقرير يستند لحركات الكاشير المؤكدة فقط.'),
      ])),
      Wrap(spacing:6,children:[
        ActionChip(label:const Text('تصدير PDF'),avatar:const Icon(Icons.picture_as_pdf_outlined),
          onPressed:()=>_export(c,'report-${s.today}-$period','نتائج $period يوم حتى ${s.today}',
            [for(final e in figures.entries)'${e.key}    ${e.value} ر.ي','قيمة المخزون الحالي   ${money(value)} ر.ي'])),
        if(val(s.data['deskVersion'])>=2)
          ActionChip(label:const Text('التقرير السنوي'),onPressed:s.offline?null:()=>_annual(c,s)),
      ]),
      const SizedBox(height:14),
    ]);
  }
}

class _Today extends StatelessWidget {
  final Shop s;
  const _Today(this.s);
  @override
  Widget build(BuildContext c) {
    final items = hints(s);
    return ExpansionTile(
      // Never read the enclosing list's scroll offset as an expanded flag.
      key: PageStorageKey('today:${s.scope}'),
      leading: const Icon(Icons.insights_outlined), title: const Text('ملخص اليوم'),
      subtitle: const Text('المبيعات وتنبيهات متجرك'),
      children: [for(final x in items) tile(c,x.title,x.text,x.icon,tap:()=>go(c,x.page))],
    );
  }
}
