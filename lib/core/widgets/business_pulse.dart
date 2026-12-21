import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'work_panel.dart';

class BusinessPulse extends StatefulWidget {
  final bool admin;
  const BusinessPulse({super.key, this.admin = false});
  static void open(BuildContext context, {bool admin = false}) {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => BusinessPulse(admin: admin)));
  }

  @override
  State<BusinessPulse> createState() => _BusinessPulseState();
}

class _BusinessPulseState extends State<BusinessPulse> {
  int days = 7;
  bool stock = false;
  int generation = 0;
  WorkData? report;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final serial = ++generation;
    setState(() {
      report = null;
      error = null;
    });
    try {
      final d = await operationRequest(
          'businessPulse', {'days': days, 'stock': stock});
      if (mounted && serial == generation) setState(() => report = d);
    } catch (e) {
      if (mounted && serial == generation)
        setState(() => error = operationError(e));
    }
  }

  void select(int d, bool s) {
    if (d == days && s == stock) return;
    days = d;
    stock = s;
    _load();
  }

  Future<void> _copy(WorkData d) async {
    final lines = [
      'وصال  •  ${d["from"]} — ${d["to"]}',
      'عدد الطلبات ${d["orders"]}',
      if (!stock) ...[
        'صافي مبيعات الفواتير ${rial(d["sales"])}',
        'مجمل الربح ${rial(d["gross"])}',
        'أجور التوصيل ${rial(d["delivery"])}',
        'المصروفات ${rial(d["expenses"])}',
        'النتيجة التقديرية ${rial(d["result"])}',
        'المبيعات محسوبة بتاريخ التسليم بعد المرتجعات المسجلة حتى الآن.'
      ] else ...[
        'متوفر بلا مبيعات ${d["idleCount"]}',
        'نافد ${d["emptyCount"]}',
        for (final r in workRows(d['best']))
          '${r["name"]} • ${rial(r["sales"])}'
      ]
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('نُسخ الملخص')));
  }

  @override
  Widget build(BuildContext context) {
    final d = report;
    return Scaffold(
        backgroundColor: context.bgPage,
        appBar: AppBar(
            title: Text(widget.admin ? 'تحليل النشاط' : 'الربح والخسارة',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            actions: [
              if (d != null)
                IconButton(
                    onPressed: () => _copy(d),
                    tooltip: 'نسخ الملخص',
                    icon: const Icon(Icons.copy_rounded)),
              IconButton(
                  onPressed: d == null && error == null ? null : _load,
                  tooltip: 'تحديث',
                  icon: const Icon(Icons.refresh))
            ]),
        body: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
                children: [
                  if (widget.admin)
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final v in [false, true])
                        ChoiceChip(
                            label: Text(v ? 'حركة الأصناف' : 'الربح والمبيعات'),
                            selected: v == stock,
                            selectedColor: const Color(0xff05674f),
                            checkmarkColor: Colors.white,
                            labelStyle: TextStyle(
                                color: v == stock
                                    ? Colors.white
                                    : context.textPrimary,
                                fontWeight: FontWeight.w700),
                            onSelected: (_) => select(days, v))
                    ]),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final n in [1, 7, 30])
                      ChoiceChip(
                          label: Text(n == 1
                              ? 'اليوم'
                              : n == 7
                                  ? '٧ أيام'
                                  : '٣٠ يومًا'),
                          selected: days == n,
                          selectedColor: const Color(0xff05674f),
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                              color: days == n
                                  ? Colors.white
                                  : context.textPrimary,
                              fontWeight: FontWeight.w700),
                          onSelected: (_) => select(n, stock))
                  ]),
                  const SizedBox(height: 12),
                  if (error != null) ...[
                    Text(error!),
                    TextButton(
                        onPressed: _load, child: const Text('إعادة المحاولة'))
                  ] else if (d == null)
                    const Padding(
                        padding: EdgeInsets.all(44),
                        child: Center(child: CircularProgressIndicator()))
                  else ...[
                    Text('${d["from"]}  —  ${d["to"]}  •  توقيت صنعاء',
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 12)),
                    const SizedBox(height: 10),
                    if (stock) ..._inventory(d) else ..._finance(d)
                  ]
                ])));
  }

  List<Widget> _finance(WorkData d) {
    final rows = workRows(d['trend']);
    final result = d['result'] as num?;
    return [
      WorkHero(
          label: result == null
              ? 'النتيجة التقديرية'
              : result < 0
                  ? 'خسارة تشغيلية تقديرية'
                  : 'ربح تشغيلي تقديري',
          value: rial(result),
          description:
              'الطلبات ${d["orders"]}  •  المبيعات ${rial(d["sales"])}',
          blue: result == null || result < 0),
      if (d['missing'] > 0)
        Text(
            'تعذّر حساب الربح لعدد ${d["missing"]} من الفواتير. راجع بيانات تكلفة البضاعة.'),
      if (rows.length > 1)
        WorkBlock(
            title: 'المبيعات حسب يوم التسليم',
            children: [_SalesBars(rows: rows)]),
      WorkBlock(title: 'تفصيل النتيجة', children: [
        infoLine('مبيعات نقدية', rial(d['cash'])),
        infoLine('مبيعات آجلة', rial(d['credit'])),
        if (d['other'] != 0) infoLine('طرق أخرى', rial(d['other'])),
        infoLine('صافي المبيعات', rial(d['sales']), bold: true),
        if (d['returns'] > 0)
          infoLine('مرتجعات حُسمت مسبقًا', rial(d['returns'])),
        const Divider(),
        infoLine('مجمل ربح البضاعة', rial(d['gross'])),
        infoLine('أجور السائقين المستحقة', rial(d['delivery'])),
        infoLine('مصروفات الفترة', rial(d['expenses'])),
        const Divider(),
        infoLine('النتيجة بعد الخصم', rial(result), bold: true)
      ]),
      if (workRows(d['categories']).isNotEmpty)
        WorkBlock(title: 'المصروفات حسب البند', children: [
          for (final e in workRows(d['categories']))
            infoLine(_category(e['name']), rial(e['amount']))
        ]),
      if (d['underReview'] > 0)
        Text('طلبات ذات مرتجعات قيد المراجعة · ${d["underReview"]}'),
      const Text(
          'يُحسب البيع حسب تاريخ التسليم بعد المرتجعات المعتمدة حتى الآن. تعتمد الأرباح على التكلفة المسجلة. تُخصم أجور السائقين لكل طلب مسند، والمصروفات بتاريخ تسجيلها. تجنّب إدخال الأجور نفسها كمصروف آخر. لا تشمل المصروفات التحويلات بين الحسابات أو إيداعات رأس المال.',
          style: TextStyle(fontSize: 12, height: 1.8)),
      WorkBlock(title: 'التفاصيل اليومية', children: [
        for (final r in rows.reversed)
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('${r["date"]}  ·  الطلبات ${r["orders"]}',
                  style: const TextStyle(fontSize: 13)),
              children: [
                infoLine('المبيعات', rial(r['sales'])),
                infoLine('المصروفات', rial(r['expenses'])),
                infoLine('النتيجة', rial(r['result']))
              ])
      ])
    ];
  }

  String _category(String name) =>
      const {
        'other': 'أخرى',
        'rent': 'إيجار',
        'fuel': 'وقود',
        'salary': 'رواتب',
        'salaries': 'رواتب',
        'maintenance': 'صيانة',
        'transport': 'نقل',
        'utilities': 'خدمات'
      }[name] ??
      name;
  List<Widget> _inventory(WorkData d) {
    final best = workRows(d['best']);
    return [
      WorkHero(
          label: 'أصناف متوفرة بلا مبيعات صافية',
          value: '${d["idleCount"]}',
          description:
              'أصناف نافدة ${d["emptyCount"]}  •  الطلبات ${d["orders"]}',
          blue: true),
      WorkBlock(title: 'الأعلى مبيعًا بالقيمة', children: [
        if (best.isEmpty) const Text('لا توجد مبيعات في الفترة.'),
        for (final e in best) ...[
          infoLine('${e["name"]}  ·  الطلبات ${e["orders"]}', rial(e['sales'])),
          LinearProgressIndicator(
              value: best.first['sales'] == 0
                  ? 0
                  : (e['sales'] / best.first['sales'])
                      .clamp(0.0, 1.0)
                      .toDouble(),
              color: const Color(0xff057754),
              backgroundColor: Colors.grey.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(5)),
          const SizedBox(height: 10)
        ]
      ]),
      for (final key in ['idle', 'empty'])
        WorkBlock(
            title: key == 'idle' ? 'متوفر بلا مبيعات' : 'بحاجة إلى تموين',
            children: [
              if (workRows(d[key]).isEmpty) const Text('لا توجد أصناف هنا.'),
              for (final e in workRows(d[key]))
                infoLine(
                    e['name'],
                    key == 'idle'
                        ? '${(e["stock"] as num).toStringAsFixed(2)} كرتون'
                        : 'نافد'),
              if (d['${key}Count'] > 50) const Text('تظهر أول 50 نتيجة فقط.')
            ]),
      Text(
          'يشمل التصنيف الأصناف النشطة حاليًا حتى لو أُضيفت حديثًا، ويستبعد الكميات المرتجعة. أصناف دون رقم مخزون صالح · ${d["unknown"]}.')
    ];
  }
}

class _SalesBars extends StatelessWidget {
  final List<WorkData> rows;
  const _SalesBars({required this.rows});
  @override
  Widget build(BuildContext context) {
    final peak = rows.fold<num>(0, (a, e) => a > e['sales'] ? a : e['sales']);
    return Column(children: [
      SizedBox(
          height: 118,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final r in rows)
              Expanded(
                  child: Tooltip(
                      triggerMode: TooltipTriggerMode.tap,
                      message: '${r["date"]} • ${rial(r["sales"])}',
                      child: Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: rows.length > 7 ? 1 : 4),
                          child: Container(
                              height: 3.0 +
                                  ((r['sales'] as num) / (peak == 0 ? 1 : peak))
                                          .clamp(0, 1) *
                                      110.0,
                              decoration: BoxDecoration(
                                  color: r['sales'] == 0
                                      ? context.borderColor
                                      : r['sales'] == peak
                                          ? const Color(0xffe5a333)
                                          : const Color(0xff119976),
                                  borderRadius: BorderRadius.circular(6))))))
          ])),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(rows.first['date'].toString().substring(5)),
        Text(rows.last['date'].toString().substring(5))
      ]),
      if (peak > 0)
        Text('أعلى مبيعات يومية · ${rial(peak)}',
            style: const TextStyle(fontSize: 12))
    ]);
  }
}
