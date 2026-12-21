import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/utils/ledger_money.dart';

typedef WorkData = Map<String, dynamic>;
List<WorkData> workRows(dynamic data) =>
    (data as List).map((e) => WorkData.from(e as Map)).toList();
String rial(dynamic v) => v is num ? '${ledgerMoney(v)} ر.ي' : 'غير مكتمل';
Future<WorkData> operationRequest(String name, WorkData args) async {
  final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
      .httpsCallable(name,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 65)))
      .call(args);
  return WorkData.from(result.data as Map);
}

String operationError(Object e) {
  if (e is FirebaseFunctionsException &&
      {
        'failed-precondition',
        'already-exists',
        'invalid-argument',
        'permission-denied',
        'resource-exhausted'
      }.contains(e.code)) {
    return e.message ?? 'تعذرت قراءة البيانات';
  }
  return 'لم يصل تأكيد الخادم. تحقق من الاتصال وتحديث الخدمات ثم حدّث الصفحة.';
}

class WorkShortcut extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback open;
  final bool blue;
  const WorkShortcut(
      {super.key,
      required this.icon,
      required this.title,
      required this.subtitle,
      required this.open,
      this.blue = false});
  @override
  Widget build(BuildContext context) => Material(
      color: context.bgCard,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: context.borderColor)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: open,
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                        color: blue
                            ? const Color(0xff214672)
                            : const Color(0xff05674f),
                        borderRadius: BorderRadius.circular(14)),
                    child: Icon(icon, color: Colors.white, size: 23)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(title,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: context.textPrimary)),
                      Text(subtitle,
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 12))
                    ])),
                const SizedBox(width: 6),
                Icon(Icons.arrow_forward_ios_rounded,
                    size: 16, color: context.textSecondary)
              ]))));
}

class WorkHero extends StatelessWidget {
  final String label, value, description;
  final bool blue;
  const WorkHero(
      {super.key,
      required this.label,
      required this.value,
      required this.description,
      this.blue = false});
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: blue
                  ? const [Color(0xff214672), Color(0xff142942)]
                  : const [Color(0xff00664f), Color(0xff073636)])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: Colors.white))),
        const SizedBox(height: 10),
        Text(description,
            style:
                const TextStyle(color: Colors.white, height: 1.7, fontSize: 13))
      ]));
}

class WorkBlock extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const WorkBlock({super.key, required this.title, required this.children});
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: context.bgCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.borderColor)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: context.textPrimary)),
        const SizedBox(height: 12),
        ...children
      ]));
}

Widget infoLine(String name, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Expanded(
          flex: 6,
          child: Text(name,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  fontSize: 13))),
      const SizedBox(width: 8),
      Flexible(
          flex: 5,
          child: Text(value,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
                  fontSize: 14)))
    ]));
