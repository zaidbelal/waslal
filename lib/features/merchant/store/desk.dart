part of 'shop.dart';

const pine = Color(0xff07574c),
    mint = Color(0xff17bf91),
    gold = Color(0xffe5af57);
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
                              child: TextFormField(
                                  initialValue: vals[i],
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
        {VoidCallback? tap, Widget? trailing, Color? color}) =>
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
                      DecoratedBox(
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
  final v = await ask(c, 'مصروف من الصندوق', ['البيان', 'المبلغ بالريال'],
      numeric: {1},
      validate: (v) => (amount(v[1]) ?? 0) > 0 ? null : 'أدخل مبلغًا موجبًا');
  if (v != null && c.mounted)
    await commit(c, s, 'expense',
        {'title': v.first, 'amount': amount(v.last), 'shift': shift});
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

class ShopHome extends ConsumerWidget {
  const ShopHome({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final s = ref.watch(shopProvider);
    final d = s.day(s.today), active = s.data.isNotEmpty;
    final tabs = s.own
        ? [
            'sale',
            'ledger',
            'stock',
            'needs',
            'reports',
            'expense',
            'prices',
            'team',
            'history'
          ]
        : ['sale', 'stock', 'needs', 'team', 'expense', 'sync'];
    Widget stat(String text, String val) => Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text,
              style: const TextStyle(color: Color(0xffbce7d9), fontSize: 12)),
          const SizedBox(height: 5),
          Text(val,
              style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  color: Colors.white,
                  height: 1.25))
        ]));
    return Padding(
        padding: const EdgeInsets.fromLTRB(17, 14, 17, 0),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(25),
                  gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [Color(0xff083934), Color(0xff087b5d)])),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(
                              s.own
                                  ? 'متجري اليوم'
                                  : 'وردية • ${s.roles['name'] ?? 'العامل'}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold))),
                      IconButton(
                          onPressed: s.busy ? null : s.refresh,
                          tooltip: 'تحديث',
                          icon: const Icon(Icons.refresh_rounded,
                              color: Colors.white70))
                    ]),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          stat(
                              s.own ? 'المبيعات • ر.ي' : 'نقدي • ر.ي',
                              active
                                  ? money(s.own ? d['sales'] : s.shift['cash'])
                                  : '—'),
                          const SizedBox(width: 12),
                          stat(
                              s.own ? 'بعد المصاريف • ر.ي' : 'آجل • ر.ي',
                              active
                                  ? money(s.own
                                      ? val(d['sales']) -
                                          val(d['cost']) -
                                          val(d['expense'])
                                      : s.shift['credit'])
                                  : '—')
                        ]),
                    const Divider(height: 26, color: Colors.white24),
                    Text(
                        !active
                            ? 'في انتظار بيانات المتجر'
                            : s.offline
                                ? 'دون اتصال • بيانات محفوظة'
                                : s.own
                                    ? '${s.low.length} أصناف منخفضة   •   ${s.due.length}${s.data['morePeople'] == true ? '+' : ''} للتحصيل   •   ${s.today}'
                                    : (s.opened
                                        ? 'الوردية مفتوحة'
                                        : 'افتح وردية للبدء'),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12)),
                  ])),
          const SizedBox(height: 10),
          ...notices(c, s),
          pane(c, LayoutBuilder(builder: (ctx, size) {
            final n = size.maxWidth >= 570
                ? 6
                : size.maxWidth < 245 ||
                        MediaQuery.textScalerOf(ctx).scale(13) > 20
                    ? 2
                    : 3;
            return Wrap(runSpacing: 8, children: [
              for (final k in tabs)
                SizedBox(
                    width: size.maxWidth / n,
                    child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                            borderRadius: BorderRadius.circular(15),
                            onTap: () =>
                                k == 'expense' ? spend(c, s) : go(c, k),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 7, horizontal: 2),
                                child: Column(children: [
                                  Container(
                                      padding: const EdgeInsets.all(11),
                                      decoration: BoxDecoration(
                                          color: k == 'sale'
                                              ? pine
                                              : mint.withValues(alpha: .11),
                                          borderRadius:
                                              BorderRadius.circular(16)),
                                      child: Icon(pages[k]!.$2,
                                          color: k == 'sale'
                                              ? Colors.white
                                              : c.isDark
                                                  ? mint
                                                  : pine,
                                          size: 24)),
                                  const SizedBox(height: 6),
                                  Text(pages[k]!.$1,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700),
                                      textAlign: TextAlign.center)
                                ])))))
            ]);
          }), padding: const EdgeInsets.all(9)),
          if (s.own)
            tile(c, 'zaza  •  مساعد متجرك', hints(s).first.text,
                Icons.auto_awesome_rounded,
                tap: () => go(c, 'zaza'), color: gold),
        ]));
  }
}

class StorePage extends ConsumerStatefulWidget {
  final String page;
  const StorePage(this.page, {super.key});
  @override
  ConsumerState<StorePage> createState() => _Page();
}

class _Page extends ConsumerState<StorePage> {
  String query = '', filter = 'الكل';
  Widget search(String hint) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
              filled: true,
              fillColor: context.bgCard,
              hintText: hint,
              prefixIcon: const Icon(Icons.search_rounded),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none))));
  @override
  Widget build(BuildContext c) {
    final s = ref.watch(shopProvider), k = widget.page;
    if (k == 'sale') return Register(s, key: ValueKey(s.scope));
    if (k == 'prices') return PriceBoard(s);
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
        ...assistantView(c, s)
      else if (k == 'history')
        ...activity(c, s)
    ];
    final found = k == 'stock' ? filteredStock(s, query, filter) : <RowData>[];
    return Scaffold(
        backgroundColor: c.bgPage,
        appBar: AppBar(title: Text(pages[k]!.$1), actions: [
          IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: s.busy ? null : s.refresh)
        ]),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: s.refresh,
                child: ListView.builder(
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
                            ? const Center(child: Text('لا توجد أصناف مطابقة'))
                            : stockTile(c, s, found[i - parts.length])))));
  }
}
