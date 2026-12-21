import 'package:wissal/core/services/pending_calls.dart';
import 'package:flutter/material.dart';
import 'package:wissal/core/utils/ledger_money.dart';

Future<bool> confirmCredit(
    BuildContext context, double amount, double balance) async {
  if (amount <= balance) return true;
  return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('تسجيل رصيد لصالح العميل؟'),
                  content: Text(
                      'بعد هذه الدفعة سيكون للعميل ${ledgerMoney(amount - balance)} ر.ي لدى المتجر.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('رجوع')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('تأكيد الاستلام'))
                  ])) ??
      false;
}

Future<bool> confirmSeparateEntry(BuildContext context, String customerId,
    String type, double amount, String localId) async {
  final waiting = await PendingCalls.ledgerQueue();
  if (!context.mounted) return false;
  final similar = waiting.any((row) {
    final data = row['data'] as Map;
    return data['transactionId'] != localId &&
        data['customerId'] == customerId &&
        data['type'] == type &&
        ((data['amount'] as num) * 100).round() == (amount * 100).round();
  });
  if (!similar) return true;
  return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('يوجد قيد مشابه في المزامنة'),
                content: Text(
                    'يوجد قيد لنفس العميل بمبلغ ${ledgerMoney(amount)} ر.ي ينتظر التأكيد. هل تريد تسجيل عملية ثانية بالمبلغ نفسه؟'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('تراجع')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('نعم، عملية مستقلة')),
                ],
              )) ??
      false;
}
