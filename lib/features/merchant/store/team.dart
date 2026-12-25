part of 'shop.dart';

Future<void> openShift(BuildContext c, Shop s) async {
  final v = await ask(c, 'فتح وردية', ['رصيد البداية بالريال'],
      initial: ['0'],
      numeric: {0},
      help: 'عدّ النقد في درج الكاشير قبل البدء.',
      validate: (v) => amount(v.first) == null ? 'راجع المبلغ' : null);
  if (v != null && c.mounted)
    await commit(c, s, 'open', {'opening': amount(v.first)});
}

Future<void> staffForm(BuildContext c, Shop s, [RowData? staff]) async {
  final fields = await ask(
      c, 'صلاحيات العامل', ['معرّف حساب العامل', 'اسم العامل'],
      initial: [staff?['id'] ?? '', staff?['name'] ?? ''],
      help:
          'ينسخ العامل معرّفه من صفحة الورديات بحساب تاجر نشط. تحقق من المعرف قبل منحه الوصول.',
      action: 'اختيار الصلاحيات',
      validate: (v) => staff != null && v.first != staff['id']
          ? 'لا يمكن استبدال الحساب، أضف عاملًا جديدًا'
          : null);
  if (fields == null || !c.mounted) return;
  bool credit = staff?['credit'] == true, order = staff?['order'] == true;
  final ok = await showDialog<bool>(
      context: c,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
                  scrollable: true,
                  title: Text('تفعيل ${fields.last}'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(fields.first),
                    const Text(
                        'يشمل البيع النقدي والمصاريف والصندوق والاطلاع على كميات الأصناف. لا يشمل الأرباح أو التكاليف.'),
                    SwitchListTile.adaptive(
                        value: credit,
                        title: const Text('أسماء العملاء والبيع الآجل'),
                        onChanged: (v) => update(() => credit = v)),
                    SwitchListTile.adaptive(
                        value: order,
                        title: const Text('رفع طلب تموين للمالك'),
                        onChanged: (v) => update(() => order = v))
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('منح الصلاحيات'))
                  ])));
  if (ok == true && c.mounted)
    await commit(c, s, 'staff', {
      'worker': fields.first,
      'name': fields.last,
      'credit': credit,
      'order': order,
      'active': true
    });
}

List<Widget> team(BuildContext c, Shop s) {
  final sh = s.shift,
      expected = val(sh['opening']) + val(sh['cash']) - val(sh['expense']);
  return [
    if (s.opened) ...[
      if (s.queue.isNotEmpty)
        action('مراجعة العمليات قبل الإغلاق • ${s.queue.length}', Icons.sync, () => go(c,'sync')),
      pane(
          c,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            heading('وردية ${s.roles['name']}'),
            Text('بدأت ${stamp(sh['at'])}'),
            line(c,'عدد الفواتير','${val(sh['count'])}'),
            line(c,'إجمالي المبيعات',money(val(sh['cash'])+val(sh['credit']))),
            if (s.drafts.isNotEmpty) line(c,'فواتير معلقة','${s.drafts.length}'),
            for (final p in [
              ('رصيد البداية', 'opening'),
              ('مبيعات نقدية', 'cash'),
              ('مبيعات آجلة', 'credit'),
              ('مصروفات', 'expense')
            ])
              line(c, p.$1, money(sh[p.$2])),
            const Divider(),
            line(c, 'النقد المتوقع', '${money(expected)} ر.ي'),
            const Text(
                'يشمل حركات هذه الوردية في الكاشير فقط. احتفظ بتحصيل ديون الدفتر منفصلًا.')
          ])),
      action('تسجيل مصروف', Icons.remove_circle_outline, () => spend(c, s)),
      action(
          'مطابقة وإغلاق',
          Icons.fact_check_outlined,
          s.busy || s.queue.isNotEmpty
              ? null
              : () async {
                  final v = await ask(
                      c, 'جرد الصندوق', ['النقد الفعلي بالريال'],
                      numeric: {0},
                      action: 'مراجعة',
                      validate: (v) =>
                          amount(v.first) == null ? 'أدخل قيمة صحيحة' : null);
                  if (v == null || !c.mounted) return;
                  final actual = amount(v.first)!;
                  if (s.drafts.isNotEmpty && !await confirm(c,'فواتير معلّقة',
                      'لديك ${s.drafts.length} فواتير مؤقتة لم تُبع بعد. ستفقدها إذا أغلقت الوردية.',
                      action:'متابعة') ) return;
                  if(!c.mounted) return;
                  String reason = '';
                  if (actual != expected) {
                    final explanation = await ask(c, 'فرق الصندوق', ['سبب الفرق'],
                        help: 'الفرق ${money(actual-expected)} ر.ي');
                    if (!c.mounted || explanation == null) return;
                    reason = explanation.first;
                  }
                  if (await confirm(c, 'تأكيد تسليم الوردية',
                          'المتوقع ${money(expected)} ر.ي\nالفعلي ${money(actual)} ر.ي\nالفرق ${money(actual - expected)} ر.ي',
                          action: 'إغلاق') &&
                      c.mounted) {
                    if(s.queue.isNotEmpty || sh['id']!=s.shift['id'] || !s.opened) {
                      toast(c,'راجع الوردية والمزامنة قبل الإغلاق');
                      return;
                    }
                    await commit(c, s, 'close', {
                      'actual': actual,
                      'reason': reason,
                      'expected': expected,
                      'shift': sh['id'],
                      'count': sh['count'],
                      'expense': sh['expense']
                    });
                  }
                })
    ] else if (s.data.isNotEmpty) ...[
      if (sh['actual'] != null)
        tile(
            c,
            'آخر مطابقة • ${money(sh['difference'])} ر.ي',
            'فعلي ${money(sh['actual'])} • متوقع ${money(sh['expected'])}',
            Icons.fact_check_outlined),
      action(
          'فتح وردية', Icons.lock_open, s.busy ? null : () => openShift(c, s))
    ],
    heading('مساحة العمل'),
    tile(c, 'نسخ معرّفي', s.uid, Icons.content_copy_rounded, tap: () {
      Clipboard.setData(ClipboardData(text: s.uid));
      toast(c, 'تم النسخ');
    }),
    if (s.own) ...[
      action(
          'الدخول كعامل لدى متجر آخر',
          Icons.storefront_rounded,
          s.busy || s.queue.isNotEmpty
              ? null
              : () async {
                  final v = await ask(c, 'متجر صاحب العمل', ['معرّف المالك'],
                      help: 'يجب أن يمنحك المالك الصلاحيات أولًا.',
                      action: 'دخول');
                  if (v != null && c.mounted) await s.switchTo(v.first);
                }),
      heading('عمال متجري'),
      action('إضافة عامل', Icons.person_add_alt_1_rounded,
          s.busy ? null : () => staffForm(c, s)),
      for (final v in rows(s.data['staff']))
        tile(
            c,
            v['name'],
            v['active'] == true
                ? 'نقدي' +
                    (v['credit'] == true ? ' • آجل' : '') +
                    (v['order'] == true ? ' • تموين' : '')
                : 'موقوف',
            Icons.badge_outlined,
            tap: () => staffForm(c, s, v),
            trailing: v['active'] == true
                ? IconButton(
                    tooltip: 'إيقاف الوصول',
                    icon: const Icon(Icons.person_off_outlined),
                    onPressed: () async {
                      if (await confirm(c, 'إيقاف الوصول',
                              'لن يستطيع ${v['name']} إرسال عمليات جديدة أو مزامنة حركات غير مؤكدة. راجع ورديته أولًا.') &&
                          c.mounted) {
                        await commit(c, s, 'staff', {
                          'worker': v['id'],
                          'name': v['name'],
                          'active': false
                        });
                      }
                    })
                : null)
    ] else
      action('العودة لمتجري', Icons.home_outlined,
          s.busy ? null : () => s.switchTo(s.uid)),
    tile(c, 'عمليات تنتظر التأكيد', '${s.queue.length} عملية', Icons.sync,
        tap: () => go(c, 'sync')),
    const PrivacyButton()
  ];
}

List<Widget> syncView(BuildContext c, Shop s) => [
      pane(
          c,
          Text(s.warning.isEmpty
              ? 'لا تعِد إدخال الفاتورة المحفوظة. تُحتسب في يوم تأكيد الخادم بتوقيت صنعاء.'
              : s.warning)),
      action('إعادة المزامنة', Icons.sync_rounded, s.busy ? null : s.refresh),
      if (s.queue.isEmpty) const Center(child: Text('لا توجد عمليات معلّقة')),
      for (final x in s.queue)
        tile(
            c,
            '${kindTitle(x['kind'])} • ${stamp(x['clientTime'])}',
            (x['error'] ?? 'بانتظار التأكيد').toString() +
                (x['lines'] == null
                    ? ''
                    : '\n${rows(x['lines']).length} أصناف • ${money(rows(x['lines']).fold<int>(0, (a, i) => a + val(i['price']) * val(i['qty'])))} ر.ي'),
            Icons.pending_actions_outlined,
            color: gold, tap: () async {
          final parts = rows(x['lines'])
              .map((i) =>
                  '${s.catalog.where((v) => v['id'] == i['id']).firstOrNull?['name'] ?? i['id']} × ${i['qty']}')
              .join('\n');
          final rejected = x['error'] != null;
          if (await confirm(c, kindTitle(x['kind']),
                  '$parts\n${x['error'] ?? 'المحاولة غير مؤكدة'}\n${x['operationId']}',
                  action: rejected ? 'إزالة المحاولة المرفوضة' : 'إغلاق') &&
              rejected &&
              c.mounted) await s.removeFailure(x);
        })
    ];
List<Widget> activity(BuildContext c, Shop s) => [
      heading('عمليات المتجر المؤكدة'),
      if (s.log.isEmpty) const Text('لا توجد حركات حديثة متاحة.'),
      for (final x in s.log)
        tile(
            c,
            '${kindTitle(x['kind'])} • ${x['staff']}${x['voided'] == true ? ' • ملغاة' : ''}',
            [
              stamp(x['at']),
              if (x['category'] != null) x['category'],
              if (x['title'] != null) x['title'],
              if (x['reason'] != null && x['reason'] != '') x['reason'],
              if (x['partial'] == true) x['fullyReturned'] == true ? 'مرتجعة' : 'مرتجع جزئي',
              if (x['method'] != null) x['method'] == 'cash' ? 'نقدًا' : x['method'] == 'split' ? 'نقدي وآجل' : 'آجل',
              if (x['amount'] != null) money(x['amount']) + ' ر.ي',
              if (x['difference'] != null)
                'فرق الصندوق ' + money(x['difference'])
            ].join('  •  '),
            Icons.receipt_long_outlined,
            trailing: x['kind'] == 'sale' ? PopupMenuButton<String>(
              onSelected: (key) async {
                if (key == 'pdf') {
                  await _receipt(c, x);
                } else {
                  await _partial(c, s, x);
                }
              }, itemBuilder: (_) => [
                const PopupMenuItem(value: 'pdf', child: Text('مشاركة الفاتورة PDF')),
                if (x['method'] == 'cash' && x['voided'] != true &&
                    x['fullyReturned'] != true && x['day'] == s.today && val(s.data['deskVersion']) >= 2)
                  const PopupMenuItem(value: 'return', child: Text('إرجاع صنف نقدي')),
              ]) : null,
            tap: () async {
          final reverse = x['kind'] == 'sale' && x['partial'] != true &&
              x['voided'] != true &&
              x['day'] == s.today &&
              (x['actor'] != s.uid || s.opened && x['shift'] == s.shift['id']);
          final detail = rows(x['lines'])
              .map((i) => "${i['name']} × ${i['qty']}  •  ${money(i['price'])}")
              .join('\n');
          final data = [
            x['id'],
            detail,
            if (x['amount'] != null) 'الإجمالي ${money(x['amount'])} ر.ي',
            if (x['method'] == 'split') 'نقدًا ${money(x['cashPart'])} • على الدفتر ${money(x['creditPart'])}',
            if (x['paid'] != null)
              'الباقي ${money(val(x['paid']) - val(x['amount']))} ر.ي',
            if (reverse) 'يُعاد المخزون وتُعكس المبيعات والدين عند الإلغاء.'
          ].join('\n');
          if (await confirm(c, kindTitle(x['kind']), data,
                  action: reverse ? 'إلغاء الفاتورة' : 'إغلاق') &&
              reverse &&
              c.mounted &&
              await confirm(c, 'إلغاء البيع نهائيًا؟',
                  'تأكد من استرجاع كل البضاعة ورد النقد إن وُجد.') &&
              c.mounted) {
            await commit(c, s, 'void', {'sale': x['id'], 'shift': x['shift']});
          }
        }),
      if (s.data['moreLog'] == true && s.log.isNotEmpty)
        TextButton(
            onPressed: s.busy ? null : () => s.more('log'),
            child: const Text('عمليات أقدم'))
    ];

class Promises extends ConsumerStatefulWidget {
  final String id, name;
  const Promises(this.id, this.name, {super.key});
  @override
  ConsumerState<Promises> createState() => _Promises();
}

class _Promises extends ConsumerState<Promises> {
  late Future<RowData> result;
  void load() {
    result = request({'kind': 'promises', 'customer': widget.id});
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Widget build(BuildContext c) {
    final s = ref.watch(shopProvider);
    return Scaffold(
        backgroundColor: c.bgPage,
        appBar: AppBar(title: Text(widget.name)),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          heading('وعود سداد كامل الرصيد'),
          action(
              'تسجيل وعد',
              Icons.handshake_outlined,
              s.busy || !s.own
                  ? null
                  : () async {
                      final now = sanaa(DateTime.now().millisecondsSinceEpoch);
                      final due = await showDatePicker(
                          context: c,
                          firstDate: now,
                          initialDate: now,
                          lastDate: now.add(const Duration(days: 1095)),
                          helpText: 'موعد سداد كامل الرصيد');
                      if (due != null &&
                          c.mounted &&
                          await commit(c, s, 'promise',
                              {'customer': widget.id, 'due': iso(due)}) &&
                          mounted) setState(load);
                    }),
          FutureBuilder<RowData>(
              future: result,
              builder: (ctx, snap) {
                if (snap.hasError)
                  return tile(
                      c, 'إعادة المحاولة', explain(snap.error!), Icons.refresh,
                      tap: () => setState(load));
                if (!snap.hasData) return const LinearProgressIndicator();
                final list = rows(snap.data!['list']);
                if (list.isEmpty) return const Text('لم تسجل وعودًا حتى الآن.');
                return Column(children: [
                  if (list.length > 500) const Text('السجل المعروض جزئي'),
                  for (final v in list)
                    tile(
                        c,
                        '${v['due']} • ${money(v['amount'])} ر.ي',
                        switch (v['status']) {
                          'paid' =>
                            v['paidOn'].toString().compareTo(v['due']) <= 0
                                ? 'سدد في الموعد'
                                : 'سدد متأخرًا',
                          'changed' => 'تغيّر الموعد',
                          'reversed' => 'أُلغي السداد',
                          _ => v['due'].toString().compareTo(dayNow()) < 0
                              ? 'تجاوز الموعد'
                              : 'بانتظار سداد كامل الرصيد'
                        },
                        Icons.calendar_month_outlined)
                ]);
              })
        ])));
  }
}

class DemandButton extends StatelessWidget {
  const DemandButton({super.key});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: tile(
          c,
          'طلب السوق',
          'النواقص التي شاركتها المتاجر حسب المديرية هذا الشهر',
          Icons.insights_outlined, tap: () {
        final future = request({'kind': 'demand'});
        Navigator.push(
            c,
            MaterialPageRoute(
                builder: (ctx) => Scaffold(
                    appBar: AppBar(title: const Text('طلب السوق')),
                    body: FutureBuilder<RowData>(
                        future: future,
                        builder: (ctx, snap) {
                          if (snap.hasError)
                            return Center(child: Text(explain(snap.error!)));
                          if (!snap.hasData)
                            return const Center(
                                child: CircularProgressIndicator());
                          final list = rows(snap.data!['list'])
                            ..sort((a, b) =>
                                val(b['hits']).compareTo(val(a['hits'])));
                          if (list.isEmpty)
                            return const Center(
                                child: Text('لا توجد مشاركات هذا الشهر.'));
                          return ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                if (list.length > 500)
                                  const Text(
                                      'بيانات جزئية، تجاوزت النتائج 500 صنف.'),
                                for (final v in list)
                                  tile(
                                      ctx,
                                      v['name'],
                                      '${v['area']} • ${v['hits']} مرة',
                                      Icons.shopping_basket_outlined)
                              ]);
                        }))));
      }));
}
