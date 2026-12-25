part of 'shop.dart';

const pine = Color(0xff07574c),
    mint = Color(0xff35c58a),
    gold = Color(0xfff5b942);
const pages = <String, (String, IconData)>{
  'sale': ('الكاشير', Icons.point_of_sale_rounded),
  'ledger': ('الدفتر', Icons.auto_stories_outlined),
  'stock': ('المخزون', Icons.inventory_2_outlined),
  'needs': ('النواقص', Icons.playlist_add_check_circle_outlined),
  'reports': ('الأرباح', Icons.query_stats_rounded),
  'expense': ('مصروف', Icons.payments_outlined),
  'prices': ('أسعار الجملة', Icons.price_change_outlined),
  'team': ('الورديات', Icons.groups_2_outlined),
  'history': ('سجل المتجر', Icons.receipt_long_outlined),
  'sync': ('المزامنة', Icons.sync_rounded),
  'zaza': ('zaza', Icons.auto_awesome_rounded)
};
String kindTitle(dynamic kind) =>
    const {
      'open': 'فتح وردية',
      'close': 'إغلاق وردية',
      'staff': 'إدارة العامل',
      'area': 'مشاركة إحصائيات',
      'promise': 'وعد بالسداد',
      'sale': 'فاتورة بيع',
      'split': 'دفع مقسّم',
      'partial': 'مرتجع كاشير',
      'void': 'عكس فاتورة',
      'need': 'طلب زبون',
      'resolve': 'إكمال طلب',
      'receive': 'استلام',
      'expense': 'مصروف',
      'item': 'ضبط صنف'
    }[kind] ??
    'عملية';
void toast(BuildContext c, String message) {
  if (c.mounted)
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> commit(BuildContext c, Shop s, String kind, RowData body) async {
  final ok = await s.post(kind, body);
  if (c.mounted) toast(c, s.status);
  return ok;
}

Future<bool> confirm(BuildContext c, String title, String message,
        {String action = 'تأكيد'}) async =>
    await showDialog<bool>(
        context: c,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                content: SingleChildScrollView(child: Text(message)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('رجوع')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(action))
                ])) ??
    false;
class _Entry extends StatefulWidget {
  final String initial;
  final bool numeric, autofocus;
  final int? maxLength;
  final TextInputType keyboardType;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;
  final TextStyle? style;
  final List<TextInputFormatter>? inputFormatters;
  final TextAlign textAlign;
  const _Entry({super.key,required this.initial,this.numeric=true,
    this.autofocus=false,this.maxLength,required this.keyboardType,
    required this.decoration,required this.onChanged,this.style,
    this.inputFormatters,this.textAlign=TextAlign.start});
  @override
  State<_Entry> createState()=>_EntryState();
}
class _EntryState extends State<_Entry>{
  late final controller=TextEditingController(text:widget.initial);
  final focus=FocusNode();
  @override
  void initState(){
    super.initState();
    focus.addListener((){
      if(!focus.hasFocus || !widget.numeric)return;
      final value=controller.text;
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted && focus.hasFocus && value==controller.text){
          controller.selection=TextSelection(baseOffset:0,extentOffset:value.length);
        }
      });
    });
  }
  @override
  void dispose(){
    focus.dispose();
    controller.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>TextField(controller:controller,focusNode:focus,
    keyboardType:widget.keyboardType,autofocus:widget.autofocus,maxLength:widget.maxLength,
    decoration:widget.decoration,style:widget.style,textAlign:widget.textAlign,
    onChanged:widget.onChanged,inputFormatters:widget.inputFormatters);
}

Future<List<String>?> ask(BuildContext c, String title, List<String> labels,
    {List<String>? initial,
    Set<int> numeric = const {},
    Set<int> optional = const {},
    String? help,
    String action = 'حفظ',
    String? Function(List<String>)? validate}) async {
  final vals = List.generate(labels.length,
      (i) => initial != null && i < initial.length ? initial[i] : '');
  String? error;
  return showDialog<List<String>>(
      context: c,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
                  title: Text(title),
                  scrollable: true,
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (help != null)
                          Text(help, style: Theme.of(c).textTheme.bodySmall),
                        for (int i = 0; i < labels.length; i++)
                          Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: _Entry(
                                  numeric:numeric.contains(i),
                                  initial:vals[i],
                                  maxLength: numeric.contains(i) ? 13 : 90,
                                  keyboardType: numeric.contains(i)
                                      ? const TextInputType.numberWithOptions(
                                          decimal: true, signed: true)
                                      : TextInputType.text,
                                  decoration: InputDecoration(
                                      counterText: '',
                                      labelText: labels[i],
                                      border: const OutlineInputBorder()),
                                  onChanged: (x) => vals[i] = x.trim())),
                        if (error != null)
                          Text(error!,
                              style: TextStyle(
                                  color: Theme.of(c).colorScheme.error))
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () {
                          for (int i = 0; i < vals.length; i++) {
                            if (optional.contains(i) && vals[i].isEmpty)
                              continue;
                            if (vals[i].isEmpty ||
                                (numeric.contains(i) &&
                                    num.tryParse(digits(vals[i])) == null)) {
                              update(() => error = 'راجع خانة ${labels[i]}');
                              return;
                            }
                          }
                          final e = validate?.call(vals);
                          if (e != null) {
                            update(() => error = e);
                            return;
                          }
                          Navigator.pop(ctx, vals);
                        },
                        child: Text(action))
                  ])));
}

Widget pane(BuildContext c, Widget child,
        {Color? color, EdgeInsets? padding}) =>
    Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: padding ?? const EdgeInsets.all(15),
        decoration: BoxDecoration(
            color: color ?? c.bgCard,
            borderRadius: BorderRadius.circular(21),
            border: Border.all(color: c.textPrimary.withValues(alpha: .07))),
        child: child);
Widget _summary(BuildContext c,IconData icon,String title,String detail,
    {List<(String,String)> stats=const []}) {
  const muted=Color(0xffc4e6db);
  return Container(
    margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(23),
      gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,
        colors:[Color(0xff105c4c),Color(0xff103338)]),
      border:Border.all(color:mint.withValues(alpha:.25))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(
          color:mint.withValues(alpha:.16),borderRadius:BorderRadius.circular(14)),
          child:Icon(icon,color:const Color(0xff95f5cf),size:24)),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(title,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:18)),
          Text(detail,style:const TextStyle(color:muted,fontSize:12,height:1.6)),
        ]))
      ]),
      if(stats.isNotEmpty)...[
        const Divider(height:26,color:Colors.white24),
        Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(final item in stats) Expanded(child:Column(children:[
            Text(item.$2,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.w800)),
            Text(item.$1,textAlign:TextAlign.center,style:const TextStyle(color:muted,fontSize:12)),
          ]))
        ])
      ]
    ]));
}

Widget _links(BuildContext c,List<(String,IconData,VoidCallback)> links) =>
    Padding(padding:const EdgeInsets.only(bottom:10),child:Wrap(spacing:8,runSpacing:6,children:[
      for(final link in links) OutlinedButton.icon(
        style:OutlinedButton.styleFrom(minimumSize:const Size(0,44),
          padding:const EdgeInsets.symmetric(horizontal:13,vertical:10),
          foregroundColor:c.isDark?const Color(0xff8ee5c1):pine,
          side:BorderSide(color:(c.isDark?mint:pine).withValues(alpha:.35))),
        icon:Icon(link.$2,size:18),label:Text(link.$1),onPressed:link.$3)
    ]));

Widget _empty(BuildContext c,IconData icon,String title,String detail,
    {String? label,VoidCallback? tap}) => pane(c,Column(children:[
      const SizedBox(height:6),
      CircleAvatar(radius:26,backgroundColor:mint.withValues(alpha:.13),
        child:Icon(icon,color:c.isDark?mint:pine,size:26)),
      const SizedBox(height:10),
      Text(title,textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
      const SizedBox(height:6),
      Text(detail,textAlign:TextAlign.center,style:TextStyle(color:c.textSecondary,height:1.6)),
      if(label!=null && tap!=null) TextButton(onPressed:tap,child:Text(label)),
      const SizedBox(height:4)
    ]));

Widget _filters(List<String> names,String selected,ValueChanged<String> change) =>
    SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
      for(final name in names) Padding(padding:const EdgeInsetsDirectional.only(end:7),
        child:ChoiceChip(label:Text(name),selected:selected==name,onSelected:(_)=>change(name)))
    ]));

Widget heading(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
    child: Text(label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)));
Widget line(BuildContext c, String a, String b, {Color? accent}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(a)),
      const SizedBox(width: 7),
      Flexible(
          child: Text(b,
              textAlign: TextAlign.end,
              style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()])))
    ]));
Widget tile(BuildContext c, String title, String detail, IconData icon,
        {VoidCallback? tap, Widget? trailing, Color? color, Widget? leading}) =>
    Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Material(
            color: c.bgCard,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: tap,
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 14),
                    child: Row(children: [
                      leading ?? DecoratedBox(
                          decoration: BoxDecoration(
                              color: (color ?? mint).withValues(alpha: .13),
                              borderRadius: BorderRadius.circular(13)),
                          child: Padding(
                              padding: const EdgeInsets.all(9),
                              child: Icon(icon,
                                  size: 21,
                                  color: color ?? (c.isDark ? mint : pine)))),
                      const SizedBox(width: 11),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            if (detail.isNotEmpty)
                              Text(detail,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: c.textSecondary,
                                      height: 1.65))
                          ])),
                      const SizedBox(width: 6),
                      if (trailing != null)
                        trailing
                      else if (tap != null)
                        const Icon(Icons.chevron_left, size: 19)
                    ])))));
Widget action(String label, IconData icon, VoidCallback? tap) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: FilledButton.icon(
        onPressed: tap,
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 49),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16))),
        icon: Icon(icon, size: 20),
        label: Text(label, textAlign: TextAlign.center)));
void go(BuildContext c, String key) {
  if (!c.mounted) return;
  Navigator.push(
      c,
      MaterialPageRoute(
          builder: (_) =>
              key == 'ledger' ? const LedgerHomeScreen() : StorePage(key)));
}

Future<void> spend(BuildContext c, Shop s) async {
  if (!s.opened) {
    go(c, 'team');
    return;
  }
  final shift = s.shift['id'];
  final v = await ask(c, 'مصروف من الصندوق', ['البيان', 'المبلغ بالريال', 'التصنيف'],
      initial: ['', '', 'تشغيل'],
      numeric: {1},
      validate: (v) => v[2].length > 35 ? 'اختصر التصنيف' : (amount(v[1]) ?? 0) > 0 ? null : 'أدخل مبلغًا موجبًا');
  if (v != null && c.mounted && v[2].length <= 35)
    await commit(c, s, 'expense',
        {'title': v.first, 'amount': amount(v[1]), 'category': v[2], 'shift': shift});
}

List<Widget> notices(BuildContext c, Shop s) => [
      if (s.busy)
        const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(minHeight: 2)),
      if (s.warning.isNotEmpty)
        tile(
            c,
            s.warning,
            s.data.isEmpty
                ? 'اضغط لإعادة المحاولة'
                : 'نسخة محفوظة • ${stamp(s.data['fetched'])} • تحديث',
            Icons.cloud_off_rounded,
            tap: s.refresh,
            color: gold),
      if (s.own && !s.offline && s.savings.isNotEmpty)
        tile(
            c,
            'تحقق سعر الشراء المطلوب',
            'اضغط لمراجعة أسعار ${s.savings.length} أصناف',
            Icons.notifications_active,
            tap: () => go(c, 'prices')),
      if (s.queue.isNotEmpty)
        tile(c, '${s.queue.length} عملية غير مؤكدة',
            'عرض حالات المزامنة والمراجعة', Icons.pending_actions,
            color: gold, tap: () => go(c, 'sync'))
    ];

Widget _salesPanel(BuildContext c, Shop s) {
  final days={for(final d in s.days)d['id']:d};
  final day = days[s.today] ?? <String,dynamic>{};
  final end = DateTime.tryParse(s.today) ?? DateTime.now();
  final values = List.generate(7, (i) =>
      val(days[iso(end.subtract(Duration(days: 6-i)))]?['sales']));
  final high = values.fold<int>(0, (a,b) => math.max(a,b));
  final low = values.fold<int>(0, (a,b) => math.min(a,b));
  final range = math.max(high-low,1);
  const soft = Color(0xffbde3d3);
  Widget metric(String title, String value) => Expanded(child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:const TextStyle(color:soft,fontSize:12)),
      const SizedBox(height:4),
      FittedBox(fit:BoxFit.scaleDown,child:Text(value,
          style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w800)))
    ]));
  return Container(
    margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),
      border:Border.all(color:const Color(0xff276a53)),
      gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,
        colors:[Color(0xff12513e),Color(0xff102d28)])),
    child:Column(children:[
      Row(children:[
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(s.offline || s.queue.isNotEmpty || s.today!=dayNow() ? 'مبيعات ${s.today} • آخر مزامنة' : 'مبيعات اليوم',
            style:const TextStyle(color:soft,fontWeight:FontWeight.w600)),
          const SizedBox(height:6),
          FittedBox(fit:BoxFit.scaleDown,child:Text('${money(day["sales"])} ر.ي',
            style:const TextStyle(fontSize:29,fontWeight:FontWeight.w900,color:Colors.white)))
        ])),
        const SizedBox(width:14),
        Semantics(label:'المبيعات لآخر سبعة أيام',child:Column(children:[
          SizedBox(height:48,child:Row(textDirection:TextDirection.ltr,children:[
            for(int j=0;j<7;j++) Padding(padding:const EdgeInsets.symmetric(horizontal:2),
              child:Column(children:[
                SizedBox(height:44*(high-math.max(0,values[j]))/range),
                Container(
                  width:7,height:3+44*values[j].abs()/range,
                  decoration:BoxDecoration(borderRadius:BorderRadius.circular(5),
                    color:values[j]<0?gold:j==6?const Color(0xff92ffd1):mint.withValues(alpha:.55)))
              ]))
          ])),
          const Text('آخر ٧ أيام',style:TextStyle(color:soft,fontSize:11))
        ]))
      ]),
      const Divider(color:Color(0x33ffffff),height:32),
      Row(children:[
        metric('نقدًا',money(day['cash'])),metric('آجل',money(day['credit'])),
        metric('الصافي',money(net(day)))
      ])
    ]));
}

Widget _shopLoading(BuildContext c) => Semantics(label:'جارٍ تحميل المتجر',
  child:Container(height:144,margin:const EdgeInsets.only(bottom:14),
    decoration:BoxDecoration(color:c.bgCard,borderRadius:BorderRadius.circular(22)),
    padding:const EdgeInsets.all(20),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      for(final width in [96.0,182.0,128.0])
        Container(width:width,height:15,margin:const EdgeInsets.only(bottom:14),
          decoration:BoxDecoration(color:c.textSecondary.withValues(alpha:.14),
          borderRadius:BorderRadius.circular(8))),
      if(!MediaQuery.disableAnimationsOf(c))const LinearProgressIndicator(minHeight:2)
    ])));

Widget _shortcuts(BuildContext c, Shop s) {
  final shortcuts=['stock',if(s.own)'ledger','team'];
  return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    for(final key in shortcuts) Expanded(child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:3),
      child:Material(color:c.bgCard,borderRadius:BorderRadius.circular(18),
        child:InkWell(borderRadius:BorderRadius.circular(18),onTap:()=>go(c,key),
          child:Padding(padding:const EdgeInsets.symmetric(vertical:16,horizontal:3),
            child:Column(children:[
              Icon(pages[key]!.$2,color:c.isDark?mint:pine,size:25),
              const SizedBox(height:9),
              Text(pages[key]!.$1,textAlign:TextAlign.center,
                style:const TextStyle(fontWeight:FontWeight.w700))
            ]))))))
  ]);
}


class ShopHome extends ConsumerWidget {
  final VoidCallback onHistory;
  const ShopHome({required this.onHistory, super.key});

  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final s = ref.watch(shopProvider);
    final good = s.ready && s.data.isNotEmpty && s.warning.isEmpty &&
        !s.offline && s.queue.isEmpty && !s.busy;
    final accent = c.isDark ? mint : pine;
    Widget group(String label, String help, IconData symbol, List<String> keys) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: c.bgCard, borderRadius: BorderRadius.circular(19)),
        child: Theme(
          data: Theme.of(c).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('${s.scope}:$label'),
            shape: const Border(), collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            leading: CircleAvatar(backgroundColor: mint.withValues(alpha: .12),
                foregroundColor: accent, child: Icon(symbol, size: 22)),
            title: Text(label, style: TextStyle(color: c.textPrimary,
                fontSize: 16, fontWeight: FontWeight.w800)),
            subtitle: Text(help, style: TextStyle(color: c.textSecondary, fontSize: 12)),
            children: [
              for (final k in keys)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: Icon(pages[k]!.$2, size: 21),
                  title: Text(pages[k]!.$1),
                  trailing: const Icon(Icons.chevron_left, size: 18),
                  onTap: () => k == 'expense' ? spend(c, s) : go(c, k)),
            ],
          ),
        ),
      );
    }

    return SafeArea(child: RefreshIndicator(onRefresh: s.refresh, child: ListView(
      key: PageStorageKey('store-${s.scope}'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
      children: [
        Row(children: [
          Expanded(child: Text(s.own ? 'متجري' : 'ورديتي',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
          const PrivacyButton(),
          IconButton(onPressed: s.busy ? null : s.refresh,
              tooltip: 'تحديث', icon: const Icon(Icons.refresh_rounded)),
        ]),
        InkWell(onTap: () => go(c, 'sync'), child: Padding(
          padding: const EdgeInsets.only(top: 3, bottom: 18),
          child: Row(children: [
            Icon(good ? Icons.cloud_done_outlined : Icons.sync_rounded,
                size: 18, color: good ? accent : gold),
            const SizedBox(width: 7),
            Expanded(child: Text(s.busy ? 'جارٍ التحديث' : s.offline
                ? 'وضع غير متصل' : good ? 'تمت المزامنة' : 'مراجعة المزامنة',
                style: TextStyle(color: c.textSecondary, fontSize: 12))),
            if (s.opened) Text('وردية مفتوحة', style: TextStyle(color: accent)),
          ]),
        )),
        ...notices(c, s),
        if(s.busy && s.data.isEmpty) _shopLoading(c)
        else if(s.own && s.data.isNotEmpty) _salesPanel(c,s),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.isDark ? mint : pine,
              foregroundColor: c.isDark ? const Color(0xff032a21) : Colors.white,
              minimumSize: const Size(0, 58),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          onPressed: () => go(c, 'sale'), icon: const Icon(Icons.point_of_sale_rounded),
          label: Text(s.opened?'بيع جديد':'فتح الكاشير',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
        const SizedBox(height: 14),
        _shortcuts(c,s),
        const SizedBox(height:14),
        if (s.own) tile(c, 'سجل الطلبات', 'فواتير طلبات وصال والمرتجعات',
            Icons.receipt_long_outlined, tap: onHistory),
        heading('أدوات المتجر'),
        group('التموين', s.own ? 'النواقص وأسعار الجملة' : 'النواقص',
            Icons.inventory_2_outlined, ['needs', if (s.own) 'prices']),
        if (s.own)
          group('المالية', 'المصروفات والأرباح',
              Icons.account_balance_wallet_outlined, ['expense', 'reports']),
        group(s.own ? 'إدارة المتجر' : 'إدارة الوردية',
            s.own ? 'سجل العمليات والمزامنة' : 'المصاريف والمزامنة',
            Icons.groups_2_outlined,
            [if (s.own) 'history' else 'expense', 'sync']),
        if (s.own && s.data.isNotEmpty)
          _Today(s),
        if (s.own && (s.low.isNotEmpty || s.needs.isNotEmpty))
          OutlinedButton.icon(onPressed: () => go(c, 'needs'),
              icon: const Icon(Icons.checklist_rounded),
              label: const Text('مراجعة النواقص')),
      ],
    )));
  }
}

class StorePage extends ConsumerStatefulWidget {
  final String page;
  final String? productId;
  final int pieces, packs;
  const StorePage(this.page, {super.key, this.productId, this.pieces=0, this.packs=0});
  @override
  ConsumerState<StorePage> createState() => _Page();
}

class _Page extends ConsumerState<StorePage> {
  String query = '', filter = 'الكل';
  final _input=TextEditingController();
  @override
  void dispose(){ _input.dispose(); super.dispose(); }
  void _clear(){
    _input.clear();
    setState((){query=''; filter='الكل';});
  }
  Future<void> _scanStock(Shop s) async {
    final g=s.generation;
    final code=await scan(context);
    if(!mounted || code==null || !s.valid(g)) return;
    _input.text=code;
    setState((){query=code;filter='الكل';});
  }
  Widget search(String hint) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
          controller:_input,
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
              filled: true,
              fillColor: context.bgCard,
              hintText: hint,
              suffixIcon:query.isNotEmpty?IconButton(tooltip:'مسح البحث',onPressed:_clear,icon:const Icon(Icons.close)):
                  widget.page=='stock'?IconButton(tooltip:'مسح باركود',onPressed:()=>_scanStock(ref.read(shopProvider)),
                  icon:const Icon(Icons.qr_code_scanner_rounded)):null,
              prefixIcon: const Icon(Icons.search_rounded),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none))));
  @override
  Widget build(BuildContext c) {
    final s = ref.watch(shopProvider), k = widget.page;
    if (k == 'sale') return Register(s, key: ValueKey((s.scope,s.shift['id'])), productId:widget.productId,pieces:widget.pieces,packs:widget.packs);
    if (k == 'prices' && s.own) return PriceBoard(s,key:ValueKey(s.scope));
    final blocked =
        !s.own && {'reports', 'prices', 'history', 'zaza'}.contains(k);
    final parts = <Widget>[
      if (k != 'sync') ...notices(c, s),
      if (blocked)
        const Text('هذه الصفحة لصاحب المتجر فقط.')
      else if (k == 'team')
        ...team(c, s)
      else if (k == 'sync')
        ...syncView(c, s)
      else if (s.data.isEmpty)
        Center(
            child: Text(
                s.busy ? 'جاري تحميل المتجر…' : 'أعد الاتصال لتحديث المتجر'))
      else if (k == 'stock')
        ...stockTools(c, s, search('ابحث بالاسم أو الباركود'), filter,
            (x) => setState(() => filter = x))
      else if (k == 'needs')
        ...needView(c, s)
      else if (k == 'reports')
        ...report(c, s)
      else if (k == 'zaza')
        action('اسأل زازا', Icons.graphic_eq, () => openZaza(c, s))
      else if (k == 'history')
        ...activity(c,s,search('ابحث بالصنف أو العامل أو رقم الحركة'),query,filter,
            (v)=>setState(()=>filter=v),_clear)
    ];
    final found = k == 'stock' ? filteredStock(s, query, filter) : <RowData>[];
    return Scaffold(
        backgroundColor: c.bgPage,
        appBar: AppBar(title: Text(pages[k]!.$1), actions: [
          if(s.own && {'stock','history','team','needs'}.contains(k))
            IconButton(tooltip:'اسأل زازا',onPressed:()=>openZaza(c,s),icon:const Icon(Icons.auto_awesome_rounded)),
          IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: s.busy ? null : s.refresh)
        ]),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: s.refresh,
                child: ListView.builder(
                    key:PageStorageKey('${s.scope}:$k:$filter:${query.isEmpty}'),
                    keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 60),
                    itemCount: parts.length +
                        found.length +
                        (k == 'stock' && found.isEmpty && s.data.isNotEmpty
                            ? 1
                            : 0),
                    itemBuilder: (c, i) => i < parts.length
                        ? parts[i]
                        : found.isEmpty
                            ? s.catalog.isEmpty && query.isEmpty
                                ? _empty(c,Icons.inventory_2_outlined,'المخزون بانتظار أول صنف',
                                  s.own?'تُضاف الطلبات عند تسليمها تلقائيًا. حدّد سعر البيع لكل صنف جديد.':'اطلب من المالك إضافة الأصناف وتسعيرها.')
                                : _empty(c,Icons.search_off_rounded,'لا توجد نتائج','غيّر البحث أو أزل التصفية.',label:'عرض الكل',tap:_clear)
                            : stockTile(c, s, found[i - parts.length])))));
  }
}
