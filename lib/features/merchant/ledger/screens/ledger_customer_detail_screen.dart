import 'package:wissal/features/merchant/store/shop.dart';
import 'package:wissal/core/utils/ledger_money.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_adaptive_colors.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/utils/arabic_normalizer.dart';
import '../models/ledger_customer.dart';
import '../models/ledger_entry.dart';
import '../services/ledger_pdf_service.dart';
import '../services/ledger_service.dart';
import '../widgets/cash_payment_dialog.dart';
import '../widgets/credit_limit_indicator.dart';
import 'ledger_record_entry_screen.dart';

class LedgerCustomerDetailScreen extends StatefulWidget {
  final LedgerCustomer customer;

  const LedgerCustomerDetailScreen({
    super.key,
    required this.customer,
  });

  @override
  State<LedgerCustomerDetailScreen> createState() =>
      _LedgerCustomerDetailScreenState();
}

class _LedgerCustomerDetailScreenState
    extends State<LedgerCustomerDetailScreen> {
  late LedgerCustomer _customer;
  bool _isLoadingPdf = false;
  late final String _merchantId;
  late final Stream<LedgerCustomer?> _customerStream;
  late final Stream<List<LedgerEntry>> _entriesStream;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _merchantId = AppStorage.userId ?? '';
    _customerStream = LedgerService.streamCustomer(_customer.id);
    _entriesStream =
        LedgerService.streamCustomerEntries(_merchantId, _customer.id);
  }

  void _openRecordEntry({required String type}) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => LedgerRecordEntryScreen(
          customer: _customer,
          initialType: type,
        ),
      ),
    );
  }

  void _openCashPayment() {
    CashPaymentDialog.show(
      context,
      customer: _customer,
      onPaymentSuccess: () {},
    );
  }

  String get _displayStoreName {
    final store = AppStorage.storeName?.trim() ?? '';
    if (store.isNotEmpty) return store;
    final user = AppStorage.userName?.trim() ?? '';
    return user.isNotEmpty ? user : 'المتجر';
  }

  Future<void> _exportPdf(
      LedgerCustomer customer, List<LedgerEntry> entries) async {
    setState(() => _isLoadingPdf = true);
    try {
      HapticFeedback.lightImpact();
      await LedgerPdfService.printOrShareStatement(
        customer: customer,
        entries: entries,
        storeName: _displayStoreName,
        storePhone: AppStorage.userPhone,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'تعذر إصدار كشف الحساب PDF حالياً، يرجى المحاولة لاحقاً',
                style: TextStyle(fontFamily: 'Cairo')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingPdf = false);
    }
  }

  String _formatWhatsAppPhone(String rawPhone) {
    var digits = ArabicNormalizer.normalizeDigits(rawPhone)
        .replaceAll(RegExp(r'[^\d]'), '');
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }
    if (digits.startsWith('0') && digits.length == 10) {
      return '967${digits.substring(1)}';
    }
    if (digits.length == 9 && digits.startsWith('7')) {
      return '967$digits';
    }
    return digits;
  }

  Future<void> _sendWhatsAppReminder(LedgerCustomer customer) async {
    if (customer.currentBalance <= 0) return;
    if (customer.phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('العميل ليس لديه رقم هاتف مسجل',
              style: TextStyle(fontFamily: 'Cairo')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final storeName = _displayStoreName;
    final now = DateTime.now();
    final dateStr = LedgerPdfService.formatFullDateTime(now);

    final message = '''
السلام عليكم أخي ${customer.name} 🌸
تحية طيبة من $storeName،

نود تذكيركم بكشف الحساب الآجل حتى $dateStr:
▪️ إجمالي المبلغ المستحق: ${ledgerMoney(customer.currentBalance)} ريال.

شاكرين لكم حسن تعاونكم وتفضلكم بالسداد.
''';

    if (!await confirm(context, 'مراجعة رسالة التحصيل', message,
            action: 'فتح واتساب') ||
        !mounted) return;
    final waPhone = _formatWhatsAppPhone(customer.phone);
    final uri = Uri.parse(
        'https://wa.me/$waPhone?text=${Uri.encodeComponent(message)}');

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw Exception('whatsapp_unavailable');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح تطبيق واتساب، تأكد من تثبيته على جهازك',
                style: TextStyle(fontFamily: 'Cairo')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _reconcileBalance() async {
    try {
      final newBal = await LedgerService.reconcileCustomer(_customer.id);
      if (mounted) {
        setState(() {
          _customer = _customer.copyWith(currentBalance: newBal);
        });
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تمت مطابقة الحساب وتحديث الملخص')));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تعذّرت المطابقة، أعد المحاولة لاحقًا')));
    }
  }

  void _showEditCustomerDialog() {
    showDialog(
      context: context,
      builder: (_) => _EditCustomerDialog(
        customer: _customer,
        hostContext: context,
        onUpdated: (updated) {
          if (!mounted) return;
          setState(() => _customer = updated);
        },
      ),
    );
  }

  Future<void> _due({bool clear = false}) async {
    String? day;
    if (!clear) {
      final today = DateTime.now().toUtc().add(const Duration(hours: 3));
      final selected = await showDatePicker(
          context: context,
          firstDate: DateTime(today.year - 1),
          lastDate: DateTime(today.year + 5),
          initialDate: DateTime(today.year, today.month, today.day),
          helpText: 'حدّد موعد التحصيل',
          confirmText: 'حفظ',
          cancelText: 'إلغاء',
          textDirection: TextDirection.rtl);
      if (selected == null || !mounted) return;
      day = selected.toIso8601String().substring(0, 10);
    }
    try {
      await LedgerService.manageCustomer(_customer.id, 'due', dueOn: day);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذّر تغيير موعد التحصيل')));
    }
  }

  void _confirmDeleteCustomer() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('أرشفة العميل',
            style: TextStyle(fontFamily: 'Cairo', color: ctx.textPrimary)),
        content: Text(
          'سيُنقل حساب ${_customer.name} إلى الأرشيف ويُفصل عن إجمالي النشطين. الرصيد · ${accountBalance(_customer.currentBalance)}. يمكنك استعادته من الأرشيف.',
          style: TextStyle(fontFamily: 'Cairo', color: ctx.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await LedgerService.deleteCustomer(_customer.id);
                if (mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تمت الأرشفة مع حفظ الرصيد'),
                      backgroundColor: Colors.black,
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تعذرت الأرشفة، حاول لاحقًا',
                          style: TextStyle(fontFamily: 'Cairo')),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            child: const Text('أرشفة', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _confirmVoidEntry(LedgerEntry entry) {
    if (entry.isVoided) return;
    if (entry.id.startsWith('pos_')) {
      toast(context, 'افتح سجل المتجر لعكس فاتورة الكاشير مع مخزونها.');
      return;
    }
    String reason = '';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('إلغاء القيد المالي',
            style: TextStyle(fontFamily: 'Cairo', color: ctx.textPrimary)),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              'سيُعكس أثر قيد (${entry.typeLabel}) بمبلغ ${ledgerMoney(entry.amount)} ر.ي. وسيبقى سجل الإلغاء في الدفتر.'),
          const SizedBox(height: 12),
          TextField(
              maxLength: 200,
              maxLines: 2,
              onChanged: (value) => reason = value,
              decoration: const InputDecoration(
                  labelText: 'سبب الإلغاء (اختياري)',
                  border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('تراجع', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await LedgerService.voidTransaction(
                  customerId: _customer.id,
                  entryId: entry.id,
                  reason: reason,
                );

                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('✅ تم إلغاء القيد وعكس الرصيد بنجاح',
                          style: TextStyle(fontFamily: 'Cairo')),
                      backgroundColor: Colors.black,
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'تعذر إلغاء القيد حالياً، يرجى المحاولة مجدداً',
                          style: TextStyle(fontFamily: 'Cairo')),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            child: const Text('تأكيد الإلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        title: Text(
          _customer.name,
          style:
              const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.bgHeader,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تدقيق ومطابقة الرصيد',
            onPressed: _reconcileBalance,
          ),
          IconButton(
              tooltip: 'سجل الوعود',
              icon: const Icon(Icons.handshake_outlined),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => Promises(_customer.id, _customer.name)))),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'edit') _showEditCustomerDialog();
              if (val == 'delete') _confirmDeleteCustomer();
              if (val == 'due') _due();
              if (val == 'clearDue') _due(clear: true);
            },
            itemBuilder: (_) => [
              if (_customer.currentBalance > 0)
                const PopupMenuItem(
                    value: 'due', child: Text('تحديد موعد السداد')),
              if (_customer.dueOn != null)
                const PopupMenuItem(
                    value: 'clearDue', child: Text('إزالة موعد السداد')),
              const PopupMenuItem(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_rounded, size: 20),
                    SizedBox(width: 8),
                    Text('تعديل البيانات والسقف',
                        style: TextStyle(fontFamily: 'Cairo')),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded,
                        size: 20, color: Colors.red),
                    SizedBox(width: 8),
                    Text('أرشفة العميل', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: StreamBuilder<LedgerCustomer?>(
        stream: _customerStream,
        builder: (context, custSnap) {
          if (custSnap.hasError)
            return const Center(child: Text('تعذر تحميل الرصيد'));
          if (custSnap.data?.isDeleted == true)
            return const Center(child: Text('هذا العميل مؤرشف'));
          final liveCustomer = custSnap.data ?? _customer;
          _customer = liveCustomer;

          return StreamBuilder<List<LedgerEntry>>(
            stream: _entriesStream,
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return const Center(
                    child: Text('تعذر تحميل الحركات. أعد فتح الحساب.'));
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final entries = snapshot.data!;
              final matches = entries.where((e) => !e.isVoided).fold<int>(
                      0,
                      (s, e) =>
                          s + (e.isDebt ? 1 : -1) * (e.amount * 100).round()) ==
                  (liveCustomer.currentBalance * 100).round();

              return CustomScrollView(
                slivers: [
                  // ══ بطاقة رأس العميل والرصيد ══
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.all(16),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: context.bgCard,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      liveCustomer.currentBalance < 0
                                          ? 'رصيد لصالح العميل'
                                          : liveCustomer.currentBalance == 0
                                              ? 'الحساب مسوّى'
                                              : 'المبلغ المستحق على العميل',
                                      style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 12,
                                          color: Colors.grey),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${ledgerMoney(liveCustomer.currentBalance.abs())} ريال',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 26,
                                        color: liveCustomer.currentBalance <= 0
                                            ? const Color(0xFF159963)
                                            : const Color(0xFFE74C3C),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (liveCustomer.phone.isNotEmpty)
                                IconButton.filledTonal(
                                  icon: const Icon(Icons.phone_rounded,
                                      color: AppColors.primary),
                                  onPressed: () {
                                    final uri =
                                        Uri.parse('tel:${liveCustomer.phone}');
                                    launchUrl(uri);
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (liveCustomer.currentBalance > 0)
                            TextButton.icon(
                                onPressed: _due,
                                icon: const Icon(Icons.event_outlined),
                                label: Text(liveCustomer.dueOn == null
                                    ? 'موعد التحصيل'
                                    : "التحصيل · ${liveCustomer.dueOn}")),
                          if (!matches)
                            const Text(
                                'الرصيد والحركات غير متطابقين. انتظر المزامنة أو اختر المطابقة.'),
                          CreditLimitIndicator(customer: liveCustomer),
                        ],
                      ),
                    ),
                  ),

                  // ══ أزرار العمليات الأربعة السريعة ══
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        mainAxisExtent: 92,
                        children: [
                          // 1. تسجيل دين بالباركود أو يدوي
                          _buildQuickActionCard(
                            icon: Icons.add_shopping_cart_rounded,
                            title: 'دين',
                            subtitle: 'باركود أو يدوي',
                            color: const Color(0xFFE74C3C),
                            onTap: () => _openRecordEntry(type: 'debt'),
                          ),
                          // 2. سداد دفعة نقدية
                          _buildQuickActionCard(
                            icon: Icons.payments_rounded,
                            title: 'سداد',
                            subtitle: 'قبض كاش فوري',
                            color: const Color(0xFF27AE60),
                            onTap: _openCashPayment,
                          ),
                          // 3. تصدير كشف حساب PDF
                          _buildQuickActionCard(
                            icon: _isLoadingPdf
                                ? Icons.hourglass_top_rounded
                                : Icons.picture_as_pdf_rounded,
                            title: 'كشف PDF',
                            subtitle: 'كشف تفصيلي',
                            color: const Color(0xFF2980B9),
                            onTap: _isLoadingPdf || !matches
                                ? null
                                : () => _exportPdf(liveCustomer, entries),
                          ),
                          // 4. تذكير واتساب
                          _buildQuickActionCard(
                            icon: Icons.chat_rounded,
                            title: liveCustomer.currentBalance > 0
                                ? 'تذكير'
                                : 'لا مستحقات',
                            subtitle:
                                liveCustomer.currentBalance > 0 ? 'واتساب' : '',
                            color: const Color(0xFF16A085),
                            onTap: liveCustomer.currentBalance > 0 && matches
                                ? () => _sendWhatsAppReminder(liveCustomer)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ══ شريط عنوان سجل الحركات ══
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'سجل الحركات المالية:',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            '(${entries.length} حركة)',
                            style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                color: Colors.grey[600]),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ══ قائمة الحركات ══
                  if (entries.isEmpty)
                    SliverToBoxAdapter(
                      child: Container(
                        margin: const EdgeInsets.all(20),
                        padding: const EdgeInsets.all(30),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.bgCard,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            Icon(Icons.history_rounded,
                                size: 40, color: Colors.grey[400]),
                            const SizedBox(height: 8),
                            const Text(
                              'لا توجد حركات مسجلة لهذا العميل بعد\nابدأ بتسجيل أول دين مشتريات أو سداد نقدي',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Colors.grey,
                                  fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final entry = entries[index];
                          final dateStr = entry.createdAt != null
                              ? LedgerPdfService.formatFullDateTime(
                                  entry.createdAt!)
                              : '-';

                          return Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.bgCard,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: entry.isVoided
                                    ? Colors.grey.withValues(alpha: 0.2)
                                    : (entry.isDebt
                                        ? const Color(0xFFE74C3C)
                                            .withValues(alpha: 0.15)
                                        : const Color(0xFF27AE60)
                                            .withValues(alpha: 0.15)),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          entry.isDebt
                                              ? Icons.arrow_upward_rounded
                                              : Icons.arrow_downward_rounded,
                                          size: 18,
                                          color: entry.isVoided
                                              ? Colors.grey
                                              : (entry.isDebt
                                                  ? const Color(0xFFE74C3C)
                                                  : const Color(0xFF27AE60)),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          entry.typeLabel,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: entry.isVoided
                                                ? Colors.grey
                                                : null,
                                            decoration: entry.isVoided
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                        if (entry.isVoided) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: Colors.red
                                                  .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'ملغى',
                                              style: TextStyle(
                                                  fontFamily: 'Cairo',
                                                  fontSize: 10,
                                                  color: Colors.red),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      '${ledgerMoney(entry.amount)} ريال',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: entry.isVoided
                                            ? Colors.grey
                                            : (entry.isDebt
                                                ? const Color(0xFFE74C3C)
                                                : const Color(0xFF27AE60)),
                                        decoration: entry.isVoided
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),

                                // تفاصيل الأصناف المشتراة
                                if (entry.items.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  ...entry.items.map(
                                    (item) => Text(
                                      '• ${item.name} (${ledgerMoney(item.quantity)} ${item.unitLabel} × ${ledgerMoney(item.unitPrice)} ريال)',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                        color: entry.isVoided
                                            ? Colors.grey[400]
                                            : Colors.grey[700],
                                      ),
                                    ),
                                  ),
                                ],

                                if (entry.isVoided && entry.voidedAt != null)
                                  Text(
                                      'تاريخ الإلغاء ${entry.voidedAt!.toLocal().toString().substring(0, 16)}'),
                                if (entry.isVoided &&
                                    entry.voidReason.isNotEmpty)
                                  Text('سبب الإلغاء · ${entry.voidReason}'),
                                if (entry.creator.isNotEmpty)
                                  Text('سجّلها ' + entry.creator,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                if (entry.isVoided && entry.voidedBy.isNotEmpty)
                                  Text('ألغيت بواسطة ' + entry.voidedBy,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                if (entry.notes.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'ملاحظة: ${entry.notes}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                      color: Colors.grey[600],
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ],

                                const SizedBox(height: 8),
                                const Divider(height: 1),
                                const SizedBox(height: 6),

                                Wrap(
                                  spacing: 10,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      dateStr,
                                      style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 10,
                                          color: Colors.grey[500]),
                                    ),
                                    if (!entry.isVoided)
                                      InkWell(
                                        onTap: () => _confirmVoidEntry(entry),
                                        child: const Text(
                                          'إلغاء القيد',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            color: Colors.red,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                        childCount: entries.length,
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 40)),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildQuickActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: color,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 10,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditCustomerDialog extends StatefulWidget {
  final LedgerCustomer customer;
  final BuildContext hostContext;
  final ValueChanged<LedgerCustomer> onUpdated;

  const _EditCustomerDialog({
    required this.customer,
    required this.hostContext,
    required this.onUpdated,
  });

  @override
  State<_EditCustomerDialog> createState() => _EditCustomerDialogState();
}

class _EditCustomerDialogState extends State<_EditCustomerDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _limitCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.customer.name);
    _phoneCtrl = TextEditingController(text: widget.customer.phone);
    _limitCtrl = TextEditingController(
      text: widget.customer.creditLimit > 0
          ? widget.customer.creditLimit.toStringAsFixed(0)
          : '',
    );
    _notesCtrl = TextEditingController(text: widget.customer.notes);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _limitCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('تعديل بيانات العميل',
          style: TextStyle(fontFamily: 'Cairo', color: context.textPrimary)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'اسم العميل *',
                labelStyle: TextStyle(fontFamily: 'Cairo'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'رقم الهاتف',
                labelStyle: TextStyle(fontFamily: 'Cairo'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _limitCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'سقف الدين المحدد (ريال)',
                labelStyle: TextStyle(fontFamily: 'Cairo'),
                hintText: 'اتركه فارغاً إذا كان السقف مفتوحاً',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'ملاحظات إضافية',
                labelStyle: TextStyle(fontFamily: 'Cairo'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
        ),
        ElevatedButton(
          onPressed: () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            final limit = double.tryParse(
                    ArabicNormalizer.normalizeDigits(_limitCtrl.text).trim()) ??
                0.0;
            final phone = _phoneCtrl.text.trim();
            final notes = _notesCtrl.text.trim();
            Navigator.pop(context);

            try {
              await LedgerService.saveCustomer(
                customerId: widget.customer.id,
                name: name,
                phone: phone,
                creditLimit: limit,
                notes: notes,
              );
              widget.onUpdated(widget.customer.copyWith(
                name: name,
                phone: phone,
                creditLimit: limit,
                notes: notes,
              ));
            } catch (e) {
              if (widget.hostContext.mounted) {
                ScaffoldMessenger.of(widget.hostContext).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'تعذر حفظ التعديلات حالياً، يرجى المحاولة مجدداً',
                        style: TextStyle(fontFamily: 'Cairo')),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          },
          child: const Text('حفظ', style: TextStyle(fontFamily: 'Cairo')),
        ),
      ],
    );
  }
}
