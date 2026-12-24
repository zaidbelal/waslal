import 'package:wissal/features/merchant/store/privacy.dart';
import 'dart:async';
import 'package:wissal/core/utils/ledger_money.dart';
import 'ledger_center.dart';
import 'package:wissal/core/services/pending_calls.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_adaptive_colors.dart';
import '../../../../core/services/local_storage.dart';
import '../../../../core/utils/arabic_normalizer.dart';
import '../models/ledger_customer.dart';
import '../models/ledger_summary.dart';
import '../services/ledger_pdf_service.dart';
import '../services/ledger_service.dart';
import '../widgets/credit_limit_indicator.dart';
import 'ledger_customer_detail_screen.dart';

class LedgerHomeScreen extends StatefulWidget {
  const LedgerHomeScreen({super.key});

  @override
  State<LedgerHomeScreen> createState() => _LedgerHomeScreenState();
}

class _LedgerHomeScreenState extends State<LedgerHomeScreen>
    with WidgetsBindingObserver {
  Timer? _rollover;
  void _scheduleRollover() {
    _rollover?.cancel();
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final tomorrow = DateTime.utc(now.year, now.month, now.day + 1);
    _rollover =
        Timer(tomorrow.difference(now) + const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {});
      _scheduleRollover();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted && state == AppLifecycleState.resumed) {
      setState(() {});
      _scheduleRollover();
    }
  }

  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter =
      'all'; // 'all', 'with_debt', 'over_limit', 'zero_debt'
  late final String _merchantId;
  late Stream<LedgerSummary> _summaryStream;
  late Stream<List<LedgerCustomer>> _customersStream;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleRollover();
    _merchantId = AppStorage.userId ?? '';
    _summaryStream = LedgerService.streamSummary(_merchantId);
    _customersStream = LedgerService.streamCustomers(_merchantId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rollover?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _showAddCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.bgCard,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.person_add_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Text('إضافة عميل جديد للدفتر',
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16,
                      color: context.textPrimary)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'اسم العميل *',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    prefixIcon: const Icon(Icons.person_outline_rounded),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    hintText: 'مثال: 771234567',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: limitCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'سقف الدين المحدد (ريال)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    hintText: 'اتركه فارغاً إذا كان السقف مفتوحاً',
                    prefixIcon: const Icon(Icons.security_rounded),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(
                    labelText: 'ملاحظات (اختياري)',
                    labelStyle: const TextStyle(fontFamily: 'Cairo'),
                    prefixIcon: const Icon(Icons.notes_rounded),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      final limit = double.tryParse(
                              ArabicNormalizer.normalizeDigits(limitCtrl.text)
                                  .trim()) ??
                          0.0;

                      setDialogState(() => isSaving = true);
                      try {
                        await LedgerService.saveCustomer(
                          name: name,
                          phone: phoneCtrl.text.trim(),
                          creditLimit: limit,
                          notes: notesCtrl.text.trim(),
                        );
                        if (context.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('✅ تمت إضافة العميل ($name) بنجاح',
                                  style: const TextStyle(fontFamily: 'Cairo')),
                              backgroundColor: const Color(0xFF27AE60),
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'تعذرت إضافة العميل، تحقق من الاتصال وحاول مجدداً',
                                  style: TextStyle(fontFamily: 'Cairo')),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('إضافة العميل',
                      style: TextStyle(
                          fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      limitCtrl.dispose();
      notesCtrl.dispose();
    });
  }

  Future<void> _restore(LedgerCustomer c) async {
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('استعادة ${c.name}؟'),
                content: Text(
                    'سيعود الحساب إلى الدفتر برصيده الحالي · ${accountBalance(c.currentBalance)}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('رجوع')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('استعادة'))
                ]));
    if (accepted != true || !mounted) return;
    try {
      await LedgerService.manageCustomer(c.id, 'restore');
      if (mounted) setState(() => _selectedFilter = 'all');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذرت الاستعادة، أعد المحاولة')));
    }
  }

  void _center(bool daily) {
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => LedgerCenter(daily: daily)));
  }

  @override
  Widget build(BuildContext context) {
    final merchantId = _merchantId;

    return Scaffold(
      backgroundColor: context.bgPage,
      appBar: AppBar(
        title: const Text(
          'دفتر الديون',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
        ),
        backgroundColor: context.bgHeader,
        elevation: 0,
        actions: [
          IconButton(
              onPressed: _showAddCustomerDialog,
              tooltip: 'إضافة عميل',
              icon: const Icon(Icons.person_add_alt_1_rounded)),
          const PrivacyButton(),
          PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'archive') {
                  setState(() => _selectedFilter = 'archive');
                } else {
                  _center(value == 'day');
                }
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'day', child: Text('ملخص اليوم')),
                    PopupMenuItem(value: 'sync', child: Text('مزامنة الدفتر')),
                    PopupMenuItem(
                        value: 'archive', child: Text('أرشيف العملاء')),
                  ]),
        ],
      ),
      body: StreamBuilder<LedgerSummary>(
        stream: _summaryStream,
        builder: (context, summarySnap) {
          final summary =
              summarySnap.data ?? LedgerSummary(merchantId: merchantId);

          return StreamBuilder<List<LedgerCustomer>>(
            stream: _customersStream,
            builder: (context, customerSnap) {
              if (customerSnap.hasError)
                return Center(
                    child: TextButton(
                        onPressed: () => setState(() {
                              _customersStream =
                                  LedgerService.streamCustomers(_merchantId);
                              _summaryStream =
                                  LedgerService.streamSummary(_merchantId);
                            }),
                        child:
                            const Text('تعذّر تحميل الدفتر · إعادة المحاولة')));
              if (!customerSnap.hasData)
                return const Center(child: CircularProgressIndicator());
              final customers = customerSnap.data!;
              final allCustomers =
                  customers.where((c) => !c.isDeleted).toList();
              final archived = customers.where((c) => c.isDeleted).toList();
              final totalCents = allCustomers.fold<int>(
                  0,
                  (sum, c) =>
                      sum +
                      (c.currentBalance > 0
                          ? (c.currentBalance * 100).round()
                          : 0));
              final mismatch = summarySnap.hasData &&
                  totalCents != (summary.totalMarketDebt * 100).round();
              final archivedDebt = archived
                  .where((c) => c.currentBalance > 0)
                  .fold<int>(
                      0, (sum, c) => sum + (c.currentBalance * 100).round());
              final archivedCredit = archived
                  .where((c) => c.currentBalance < 0)
                  .fold<int>(
                      0, (sum, c) => sum - (c.currentBalance * 100).round());

              // تطبيق البحث والفلترة
              final today = DateTime.now()
                  .toUtc()
                  .add(const Duration(hours: 3))
                  .toIso8601String()
                  .substring(0, 10);
              bool collectible(LedgerCustomer c) =>
                  c.currentBalance > 0 &&
                  c.dueOn != null &&
                  c.dueOn!.compareTo(today) <= 0;
              final ready = allCustomers.where(collectible);
              final todayCount = ready.where((c) => c.dueOn == today).length;
              final past = ready.length - todayCount;
              final sumDue = ready.fold<int>(
                      0, (v, c) => v + (c.currentBalance * 100).round()) /
                  100;
              final filtered =
                  (_selectedFilter == 'archive' ? archived : allCustomers)
                      .where((c) {
                if (_searchQuery.isNotEmpty) {
                  final tokens = ArabicNormalizer.tokenize(_searchQuery);
                  final normalizedQ = ArabicNormalizer.normalize(_searchQuery);
                  final matchName = tokens.isNotEmpty
                      ? ArabicNormalizer.matches(c.name, tokens)
                      : ArabicNormalizer.normalize(c.name)
                          .contains(normalizedQ);
                  final digitQ =
                      ArabicNormalizer.normalizeDigits(_searchQuery).trim();
                  final matchPhone = digitQ.isNotEmpty &&
                      ArabicNormalizer.normalizeDigits(c.phone)
                          .contains(digitQ);
                  if (!matchName && !matchPhone) return false;
                }

                if (_selectedFilter == 'with_debt') return c.currentBalance > 0;
                if (_selectedFilter == 'near_limit') {
                  return c.creditLimit > 0 && !c.isOverLimit &&
                      c.currentBalance >= c.creditLimit * .90;
                }
                if (_selectedFilter == 'over_limit') return c.isOverLimit;
                if (_selectedFilter == 'collect') return collectible(c);
                if (_selectedFilter == 'today')
                  return c.currentBalance > 0 && c.dueOn == today;
                if (_selectedFilter == 'due') return c.overdue;
                if (_selectedFilter == 'credit') return c.currentBalance < 0;
                if (_selectedFilter == 'zero_debt')
                  return c.currentBalance == 0;
                return true;
              }).toList();

              if (_selectedFilter == 'collect' || _selectedFilter == 'due') {
                filtered.sort((a, b) => a.dueOn!.compareTo(b.dueOn!));
              }
              return CustomScrollView(
                slivers: [
                  // ══ بطاقات الملخص المالي الإجمالي ══
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const EdgeInsets.all(16),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1E3C72), Color(0xFF2A5298)],
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF1E3C72).withValues(alpha: 0.3),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                'ديون العملاء النشطين',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  color: Colors.white70,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${allCustomers.where((c) => c.currentBalance > 0).length} مدين',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${ledgerMoney(totalCents / 100)} ريال',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w900,
                              fontSize: 28,
                              color: Colors.white,
                            ),
                          ),
                          if (mismatch || summarySnap.hasError)
                            const Text(
                                'راجع مطابقة الرصيد. المجموع المعروض محسوب من القائمة.',
                                style: TextStyle(color: Colors.white)),
                          if (archived.isNotEmpty)
                            Text(
                                'الأرشيف منفصل · عليهم ${ledgerMoney(archivedDebt / 100)} · لهم ${ledgerMoney(archivedCredit / 100)}',
                                style: const TextStyle(color: Colors.white)),
                          const SizedBox(height: 12),
                          const Divider(color: Colors.white24, height: 1),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 12,
                            runSpacing: 5,
                            children: [
                              Text(
                                'العملاء النشطون · ${allCustomers.length}',
                                style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11,
                                    color: Colors.white70),
                              ),
                              Text(
                                'متجاوزو السقف: ${allCustomers.where((c) => c.isOverLimit).length}',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: Color(0xFFFFB4A2),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ══ خانة البحث ══
                  if (ready.isNotEmpty && _selectedFilter != 'archive')
                    SliverToBoxAdapter(
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: Material(
                                color: context.isDark
                                    ? const Color(0xff433415)
                                    : const Color(0xfffff3d9),
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () {
                                      _searchController.clear();
                                      setState(() {
                                        _searchQuery = '';
                                        _selectedFilter =
                                            _selectedFilter == 'collect'
                                                ? 'all'
                                                : 'collect';
                                      });
                                    },
                                    child: Padding(
                                        padding: const EdgeInsets.all(13),
                                        child: Row(children: [
                                          const Icon(
                                              Icons.event_available_outlined,
                                              color: Color(0xffbf8315)),
                                          const SizedBox(width: 10),
                                          Expanded(
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                Text(
                                                    'للتحصيل · ${ledgerMoney(sumDue)} ر.ي',
                                                    style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: context
                                                            .textPrimary)),
                                                Text(
                                                    'اليوم $todayCount · متأخر $past',
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: context
                                                            .textSecondary))
                                              ])),
                                          Text(
                                              _selectedFilter == 'collect'
                                                  ? 'عرض الكل'
                                                  : 'عرض',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: context.textPrimary))
                                        ])))))),
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Wrap(spacing: 8, children: [
                            ActionChip(
                                avatar:
                                    const Icon(Icons.today_outlined, size: 18),
                                label: const Text('ملخص اليوم'),
                                onPressed: () => _center(true)),
                            ValueListenableBuilder<int>(
                                valueListenable: PendingCalls.changed,
                                builder: (_, v, child) =>
                                    FutureBuilder<List<Map<String, dynamic>>>(
                                        future: PendingCalls.ledgerQueue(),
                                        builder: (ctx, s) {
                                          final n = s.data?.length ?? 0;
                                          return ActionChip(
                                              avatar: Icon(
                                                  n > 0
                                                      ? Icons
                                                          .cloud_upload_outlined
                                                      : Icons.sync,
                                                  size: 18),
                                              label: Text(s.hasError
                                                  ? 'مراجعة المزامنة'
                                                  : n > 0
                                                      ? 'بانتظار التأكيد ($n)'
                                                      : 'المزامنة'),
                                              onPressed: () => _center(false));
                                        })),
                          ]))),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) =>
                            setState(() => _searchQuery = val.trim()),
                        decoration: InputDecoration(
                          hintText: 'ابحث باسم العميل أو رقم هاتفه...',
                          hintStyle: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13,
                              color: Colors.grey[400]),
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: context.bgCard,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ══ شرائح الفلترة ══
                  SliverToBoxAdapter(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          _buildFilterChip(
                              'الكل (${allCustomers.length})', 'all'),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                              'حتى اليوم (${ready.length})', 'collect'),
                          const SizedBox(width: 8),
                          _buildFilterChip('اليوم ($todayCount)', 'today'),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'عليهم ديون (${allCustomers.where((c) => c.currentBalance > 0).length})',
                            'with_debt',
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'تجاوزوا السقف (${allCustomers.where((c) => c.isOverLimit).length})',
                            'over_limit',
                            highlightColor: Colors.red,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'بلغوا ٩٠٪ من السقف (${allCustomers.where((c) => c.creditLimit > 0 && !c.isOverLimit && c.currentBalance >= c.creditLimit * .90).length})',
                            'near_limit', highlightColor: Colors.orange,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                              'متأخر (${allCustomers.where((c) => c.overdue).length})',
                              'due'),
                          const SizedBox(width: 8),
                          _buildFilterChip('لهم رصيد', 'credit'),
                          const SizedBox(width: 8),
                          _buildFilterChip('مسوّى', 'zero_debt'),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                              'الأرشيف (${archived.length})', 'archive'),
                        ],
                      ),
                    ),
                  ),

                  // ══ قائمة بطاقات العملاء ══
                  if (filtered.isEmpty)
                    SliverToBoxAdapter(
                      child: Container(
                        margin: const EdgeInsets.all(24),
                        padding: const EdgeInsets.all(36),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.bgCard,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: [
                            Icon(Icons.person_search_rounded,
                                size: 48, color: Colors.grey[400]),
                            const SizedBox(height: 12),
                            Text(
                              _searchQuery.isNotEmpty ||
                                      _selectedFilter != 'all'
                                  ? 'لا يوجد عملاء يطابقون بحثك'
                                  : 'دفتر الديون فارغ حالياً\nاضغط على (إضافة عميل) للبدء في توثيق حسابات الزبائن',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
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
                          final customer = filtered[index];
                          return _buildCustomerCard(context, customer);
                        },
                        childCount: filtered.length,
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 90)),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, {Color? highlightColor}) {
    final isSelected = _selectedFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _selectedFilter = value),
      labelStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? Colors.white : context.textPrimary,
      ),
      selectedColor: AppColors.action,
      backgroundColor: context.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: false,
    );
  }

  Widget _buildCustomerCard(BuildContext context, LedgerCustomer customer) {
    final lastDate = customer.lastTransactionAt ?? customer.updatedAt;
    final dateStr =
        lastDate != null ? LedgerPdfService.formatArabicDate(lastDate) : '';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: customer.isOverLimit
              ? const Color(0xFFE74C3C).withValues(alpha: 0.5)
              : Colors.grey.withValues(alpha: 0.15),
          width: customer.isOverLimit ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (customer.isDeleted) {
              _restore(customer);
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LedgerCustomerDetailScreen(customer: customer),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  CircleAvatar(
                      radius: 18,
                      foregroundColor: customer.overdue
                          ? const Color(0xff9e3917)
                          : const Color(0xff05674f),
                      backgroundColor: customer.overdue
                          ? const Color(0xffffeadc)
                          : const Color(0xffddf6ec),
                      child: customer.isDeleted
                          ? const Icon(Icons.restore)
                          : Text(customer.name.isEmpty
                              ? '؟'
                              : customer.name.characters.first)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(customer.name,
                            style: TextStyle(
                                color: context.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 16)),
                        if (customer.phone.isNotEmpty)
                          Text(customer.phone,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                  fontSize: 12, color: context.textSecondary)),
                      ])),
                  if (customer.isDeleted) const Text('استعادة'),
                ]),
                const SizedBox(height: 8),
                Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(accountBalance(customer.currentBalance),
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                              color: customer.currentBalance > 0
                                  ? (context.isDark
                                      ? Colors.red[200]
                                      : Colors.red[800])
                                  : (context.isDark
                                      ? Colors.greenAccent
                                      : AppColors.action))),
                      if (customer.dueOn != null && customer.currentBalance > 0)
                        Text(
                            "${customer.overdue ? 'متأخر منذ' : 'موعد السداد'} ${customer.dueOn}",
                            style: TextStyle(
                                color: customer.overdue
                                    ? Colors.deepOrange
                                    : context.textSecondary,
                                fontSize: 12)),
                      if (dateStr.isNotEmpty)
                        Text(dateStr,
                            style: TextStyle(
                                fontSize: 11, color: context.textSecondary)),
                    ]),
                if (customer.creditLimit > 0) ...[
                  const SizedBox(height: 10),
                  CreditLimitIndicator(customer: customer),
                  if (customer.currentBalance >= customer.creditLimit * .90 && !customer.isOverLimit)
                    Text('المتبقي حتى السقف ${ledgerMoney(customer.creditLimit - customer.currentBalance)} ر.ي',
                        style: TextStyle(color: context.textSecondary,
                            fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
