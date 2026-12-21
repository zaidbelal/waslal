import 'package:flutter/material.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/arabic_normalizer.dart';
import 'package:wissal/core/widgets/work_panel.dart';

class TreasuryCountScreen extends StatefulWidget {
  const TreasuryCountScreen({super.key});
  @override
  State<TreasuryCountScreen> createState() => _TreasuryCountScreenState();
}

class _TreasuryCountScreenState extends State<TreasuryCountScreen> {
  final cash = TextEditingController(),
      bank = TextEditingController(),
      note = TextEditingController();
  WorkData? data;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    cash.dispose();
    bank.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final fresh = await operationRequest('treasuryCount', {'action': 'read'});
      if (!mounted) return;
      if (data?['revision'] != fresh['revision'] || fresh['closed'] == true) {
        cash.clear();
        bank.clear();
        note.clear();
      }
      data = fresh;
    } catch (e) {
      error = operationError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  double? value(TextEditingController c) {
    final s =
        ArabicNormalizer.normalizeDigits(c.text).trim().replaceAll('٫', '.');
    if (!RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(s)) return null;
    return double.tryParse(s);
  }

  num delta(num a, num b) => ((a * 100).round() - (b * 100).round()) / 100;
  String compare(num n) => n == 0
      ? 'مطابق'
      : n < 0
          ? 'عجز ${rial(n.abs())}'
          : 'زيادة ${rial(n)}';
  Future<void> close() async {
    final d = data, a = value(cash), b = value(bank);
    if (d == null || busy || a == null || b == null) return;
    FocusScope.of(context).unfocus();
    final reason = note.text.trim();
    final c = delta(a, d['cash']), k = delta(b, d['bank']);
    if ((c != 0 || k != 0) && reason.length < 3) {
      setState(() => error = 'اكتب سبب فرق الصندوق أو البنك قبل الاعتماد.');
      return;
    }
    final agree = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('اعتماد جرد الوردية؟'),
                content: SingleChildScrollView(
                    child: Text(
                        'النقد الفعلي ${rial(a)} · ${compare(c)}\nالبنك الفعلي ${rial(b)} · ${compare(k)}\n\nسيُحفظ محضر دائم للمراجعة. لن تُعدّل الأرصدة، وتبقى الحركات اللاحقة متاحة.')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('مراجعة')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('اعتماد'))
                ]));
    if (!mounted || agree != true || busy || d != data) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operationRequest('treasuryCount', {
        'action': 'close',
        'revision': d['revision'],
        'cash': a,
        'bank': b,
        'reason': reason
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تأكيد حفظ محضر الجرد')));
      setState(() {
        busy = false;
        data = null;
      });
      await load();
    } catch (e) {
      if (mounted)
        setState(() {
          error = operationError(e);
          busy = false;
        });
    }
  }

  Widget input(String label, TextEditingController c, num book) {
    final n = value(c);
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
            enabled: !busy,
            controller: c,
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => error = null),
            decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
                suffixText: 'ر.ي',
                helperMaxLines: 3,
                helperText:
                    'الدفتر ${rial(book)}${n == null ? "" : " · ${compare(delta(n, book))}"}',
                errorText: c.text.isNotEmpty && n == null
                    ? 'أدخل أرقامًا دون فواصل الآلاف'
                    : null)));
  }

  Widget history(WorkData h) {
    final at = DateTime.fromMillisecondsSinceEpoch((h['at'] as num).toInt(),
            isUtc: true)
        .add(const Duration(hours: 3))
        .toIso8601String()
        .substring(11, 16);
    final okay = h['cashDiff'] == 0 && h['bankDiff'] == 0;
    return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: Icon(okay ? Icons.check_circle_outline : Icons.error_outline,
            color: okay ? const Color(0xff13986b) : Colors.orange),
        title: Text('${h["date"]}  •  $at',
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 14)),
        subtitle: Text('${h["name"]} · ${okay ? "مطابق" : "يوجد فرق"}'),
        children: [
          infoLine('نقد الدفتر', rial(h['cash'])),
          infoLine('النقد الفعلي', rial(h['countedCash'])),
          infoLine('فرق الصندوق', compare(h['cashDiff'])),
          infoLine('رصيد البنك المسجّل', rial(h['bank'])),
          infoLine('رصيد الكشف', rial(h['countedBank'])),
          infoLine('فرق البنك', compare(h['bankDiff'])),
          if (h['reason'] != '') Text('ملاحظة · ${h["reason"]}')
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Scaffold(
        backgroundColor: context.bgPage,
        appBar: AppBar(
            title: const Text('جرد وإقفال الوردية',
                style: TextStyle(fontSize: 17)),
            actions: [
              IconButton(
                  tooltip: 'تحديث',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh))
            ]),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 45),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (d != null) ...[
                WorkHero(
                    label: 'رصيد الدفتر · ${d["date"]}',
                    value: rial(d['cash'] + d['bank']),
                    description:
                        'يحفظ الجرد ما تم عدّه فعليًا مع الفروقات. لا يولّد تسوية مالية.'),
                if (d['closed'] == true)
                  const WorkBlock(title: 'تم إقفال هذه الوردية', children: [
                    Text(
                        'يمكن إجراء جرد جديد بعد حركة أخرى في الخزينة أو عند بداية يوم جديد بتوقيت صنعاء.')
                  ])
                else
                  WorkBlock(title: 'طابق كل حساب على حدة', children: [
                    input('النقد المعدود', cash, d['cash']),
                    input('الرصيد في كشف البنك', bank, d['bank']),
                    TextField(
                        enabled: !busy,
                        controller: note,
                        maxLength: 240,
                        maxLines: 2,
                        onChanged: (_) => setState(() => error = null),
                        decoration: const InputDecoration(
                            labelText: 'ملاحظة أو سبب الفرق',
                            border: OutlineInputBorder())),
                    FilledButton.icon(
                        onPressed:
                            busy || value(cash) == null || value(bank) == null
                                ? null
                                : close,
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('مراجعة واعتماد الجرد'))
                  ])
              ],
              if (error != null) ...[
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
                TextButton(
                    onPressed: busy ? null : load,
                    child: const Text('تحديث من الخادم'))
              ],
              if (d != null)
                WorkBlock(title: 'آخر 15 محضرًا', children: [
                  if ((d['history'] as List).isEmpty)
                    const Text('لم يتم تسجيل جرد بعد.'),
                  for (final r in workRows(d['history'])) history(r)
                ])
            ]));
  }
}
