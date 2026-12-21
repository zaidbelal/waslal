import 'package:flutter/material.dart';
import 'package:wissal/core/widgets/work_panel.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';

class DriverShiftScreen extends StatefulWidget {
  const DriverShiftScreen({super.key});
  @override
  State<DriverShiftScreen> createState() => _DriverShiftScreenState();
}

class _DriverShiftScreenState extends State<DriverShiftScreen> {
  final drawer = TextEditingController();
  bool deduct = false;
  late Future<WorkData> request;
  @override
  void initState() {
    super.initState();
    request = operationRequest('driverShift', {});
  }

  @override
  void dispose() {
    drawer.dispose();
    super.dispose();
  }

  void refresh() {
    setState(() {
      request = operationRequest('driverShift', {});
      drawer.clear();
      deduct = false;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
          title: const Text('وردية التوصيل',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
                onPressed: refresh,
                tooltip: 'تحديث',
                icon: const Icon(Icons.refresh))
          ]),
      body: FutureBuilder<WorkData>(
          future: request,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done)
              return const Center(child: CircularProgressIndicator());
            if (!s.hasData)
              return Center(
                  child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(operationError(s.error ?? '')),
                        TextButton(
                            onPressed: refresh,
                            child: const Text('إعادة المحاولة'))
                      ])));
            final d = s.requireData;
            final expected = (((d['unpaid'] as num) * 100).round() -
                        (deduct ? ((d['fees'] as num) * 100).round() : 0))
                    .clamp(0, double.maxFinite) /
                100;
            final raw = ArabicNormalizer.normalizeDigits(drawer.text)
                .trim()
                .replaceAll('٫', '.');
            final actual = RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(raw)
                ? double.tryParse(raw)
                : null;
            final difference = actual == null
                ? null
                : ((actual * 100).round() - (expected * 100).round()) / 100;
            return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 44),
                children: [
                  WorkHero(
                      label: 'نقد غير مسوّى · جميع الأيام',
                      value: rial(d['unpaid']),
                      description:
                          'فواتير نقدية بانتظار التسوية · ${d["count"]}',
                      blue: true),
                  WorkBlock(title: 'اليوم في صنعاء · ${d["date"]}', children: [
                    infoLine('طلبات مسلّمة', d['today'].toString()),
                    infoLine('تحصيل نقدي', rial(d['cash'])),
                    infoLine('أجور التوصيل', rial(d['earnings']), bold: true)
                  ]),
                  WorkBlock(title: 'راجع نقد الوردية', children: [
                    SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: deduct,
                        onChanged: (v) => setState(() => deduct = v),
                        title: const Text('محاكاة خصم أجور العهدة',
                            style: TextStyle(fontSize: 14)),
                        subtitle: Text(rial(d['fees']))),
                    infoLine('متوقع تسليمه', rial(expected), bold: true),
                    const SizedBox(height: 10),
                    TextField(
                        controller: drawer,
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                            labelText: 'المبلغ الذي معك للتسليم',
                            suffixText: 'ر.ي',
                            border: const OutlineInputBorder(),
                            errorText: raw.isNotEmpty && actual == null
                                ? 'أدخل مبلغًا صحيحًا'
                                : null),
                        onChanged: (_) => setState(() {})),
                    if (difference != null)
                      infoLine(
                          'نتيجة العدّ',
                          difference == 0
                              ? 'مطابق'
                              : difference > 0
                                  ? 'زيادة ${rial(difference)}'
                                  : 'عجز ${rial(-difference)}',
                          bold: true),
                    const SizedBox(height: 8),
                    const Text(
                        'هذه حسبة شخصية لكل الفواتير النقدية المفتوحة. لا ترسل تسوية أو تخصم الأجور فعليًا. راجع طريقة الخصم مع المحاسب.',
                        style: TextStyle(fontSize: 12))
                  ]),
                  WorkBlock(title: 'العهدة من الأقدم إلى الأحدث', children: [
                    if (d['count'] == 0)
                      const Text('لا توجد عهدة نقدية معلّقة.'),
                    for (final row in workRows(d['orders'])) ...[
                      infoLine(row['store'].toString(), rial(row['value']),
                          bold: true),
                      Text('فاتورة ${row["number"]}  •  ${row["date"]}',
                          style: TextStyle(
                              fontSize: 12, color: context.textSecondary)),
                      const Divider()
                    ],
                    if (d['count'] > 100)
                      const Text(
                          'تظهر أقدم 100 فاتورة. الإجمالي يشمل جميع الفواتير المحتسبة.')
                  ])
                ]);
          }));
}
