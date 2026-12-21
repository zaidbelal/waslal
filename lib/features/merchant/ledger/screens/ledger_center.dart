import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:wissal/core/services/pending_calls.dart';
import 'package:wissal/core/utils/ledger_money.dart';

class LedgerCenter extends StatefulWidget {
  final bool daily;
  const LedgerCenter({super.key, this.daily = false});
  @override
  State<LedgerCenter> createState() => _LedgerCenterState();
}

class _LedgerCenterState extends State<LedgerCenter> {
  bool busy = false;
  String? error;
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? daily;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool sync = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (sync) await PendingCalls.sync(includeRejected: true);
      rows = await PendingCalls.ledgerQueue();
      if (widget.daily) {
        final response =
            await FirebaseFunctions.instanceFor(region: 'us-central1')
                .httpsCallable('ledgerDaySummary')
                .call();
        daily = Map<String, dynamic>.from(response.data as Map);
      }
    } catch (_) {
      error = 'تعذّر تحديث المعلومات. راجع الاتصال ثم أعد المحاولة.';
    } finally {
      if (mounted)
        setState(() {
          busy = false;
        });
    }
  }

  Widget _stat(String title, String key) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(child: Text(title)),
        Flexible(
            child: Text('${ledgerMoney(daily![key] as num)} ر.ي',
                style: const TextStyle(fontWeight: FontWeight.bold)))
      ]));
  Future<void> _forget(String key) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('إزالة المحاولة المرفوضة؟'),
                content:
                    const Text('ستُزال النسخة المحلية فقط. لا يتغير الرصيد.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('رجوع')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('إزالة'))
                ]));
    if (yes == true && mounted) {
      await PendingCalls.clearRejected(key);
      if (mounted) await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        appBar: AppBar(
            title: Text(widget.daily ? 'ملخص اليوم' : 'مزامنة الدفتر'),
            actions: [
              IconButton(
                  onPressed: busy ? null : () => _load(),
                  icon: const Icon(Icons.refresh),
                  tooltip: 'تحديث')
            ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (widget.daily && daily != null && error == null) ...[
            Text('صنعاء · ${daily!["date"]}',
                style: Theme.of(context).textTheme.titleLarge),
            const Text(
                'صافي أرصدة العملاء، بما فيهم المؤرشفون. يشمل الحركات المؤكدة فقط.'),
            if (rows.isNotEmpty)
              Text('تنبيه، توجد ${rows.length} حركة محلية تحتاج المراجعة.'),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      _stat('رصيد البداية', 'opening'),
                      _stat('ديون مضافة', 'debt'),
                      _stat('دفعات مستلمة', 'payment'),
                      _stat('أثر الإلغاءات', 'reversals'),
                      const Divider(),
                      _stat('الصافي الحالي', 'closing'),
                      _stat('إجمالي ما عليهم', 'owed'),
                      _stat('إجمالي ما لهم', 'credit'),
                      _stat('فرق المطابقة', 'difference'),
                    ]))),
            Text((daily!['difference'] as num) == 0
                ? 'يتطابق صافي الحركات مع صافي الأرصدة.'
                : 'يوجد فرق في الأرصدة. راجع مطابقة العملاء قبل اعتماد الأرقام.'),
            const Text(
                'هذه معاينة يومية للدفتر. لا تقفل الحركات ولا تغيّر الخزينة.'),
            if (daily!['margin'] != null)
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('ربح المبيعات الآجلة',
                                style: Theme.of(context).textTheme.titleMedium),
                            _stat('مبيعات بتكلفة معلومة', 'coveredSales'),
                            _stat('مجمل الربح', 'margin'),
                            const Text(
                                'يشمل أصناف اليوم غير الملغاة التي أدخلت تكلفة شرائها فقط، قبل المصاريف. لا يشمل البيع النقدي.'),
                          ]))),
          ],
          if (!widget.daily) ...[
            const Text(
                'تُحفظ القيود هنا حتى يؤكدها الخادم. لا تُدخل العملية نفسها من جديد. ستُعاد المحاولة عند عودة الشبكة أو فتح التطبيق.'),
            const SizedBox(height: 12),
            if (!busy && rows.isEmpty && error == null)
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.cloud_done_outlined),
                      title: Text('لا توجد قيود محلية معلّقة'))),
            for (final row in rows)
              Card(
                  child: ListTile(
                      title: Text(
                          "${row['label'] ?? 'عميل'} · ${row['data']['type'] == 'debt' ? 'دين' : 'سداد'} · ${ledgerMoney(row['data']['amount'])} ر.ي"),
                      subtitle: Text(
                          "${row['error'] ?? 'بانتظار التأكيد'}\n${DateTime.parse(row['at']).toLocal().toString().substring(0, 16)}\n${row['data']['transactionId']}"),
                      trailing: row['error'] == null
                          ? null
                          : IconButton(
                              onPressed:
                                  busy ? null : () => _forget(row['key']),
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'إزالة المحاولة المرفوضة'))),
            FilledButton.icon(
                onPressed: busy ? null : () => _load(sync: true),
                icon: const Icon(Icons.sync),
                label: const Text('مزامنة ومراجعة النتائج')),
          ],
        ]));
  }
}
