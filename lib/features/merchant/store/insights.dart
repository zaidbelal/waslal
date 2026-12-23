part of 'shop.dart';

int net(RowData day) =>
    val(day['sales']) - val(day['cost']) - val(day['expense']);
int sumDays(Shop s, String field, int length, {int skip = 0}) {
  final end = DateTime.parse(s.today);
  final begin = iso(end.subtract(Duration(days: length + skip - 1)));
  final until = iso(end.subtract(Duration(days: skip)));
  return s.days
      .where((v) =>
          v['id'].toString().compareTo(begin) >= 0 &&
          v['id'].toString().compareTo(until) <= 0)
      .fold<int>(0, (a, d) => a + (field == 'net' ? net(d) : val(d[field])));
}

String deltaLabel(int now, int before) {
  if (before == 0)
    return now == 0 ? 'بلا حركة' : 'لا توجد مبيعات سابقة للمقارنة';
  final pct = (now - before) * 100 / before;
  if (pct.abs() < .05) return 'مستقر';
  return '${pct > 0 ? 'ارتفاع' : 'انخفاض'} ${pct.abs().toStringAsFixed(1)}٪';
}

List<Widget> report(BuildContext c, Shop s) {
  final d = s.day(s.today), end = DateTime.parse(s.today);
  final week = List.generate(7, (i) => end.subtract(Duration(days: 6 - i)));
  final values = week.map((d) => val(s.day(iso(d))['sales'])).toList();
  final peak = values.fold<int>(1, (a, b) => a > b ? a : b);
  final expenses = val(d['expense']);
  return [
    pane(
        c,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          heading('حصيلة ${s.today}  •  ر.ي'),
          for (final item in [
            ('المبيعات النقدية', 'cash'),
            ('المبيعات الآجلة', 'credit'),
            ('إجمالي المبيعات', 'sales'),
            ('تكلفة البضاعة المباعة', 'cost')
          ])
            line(c, item.$1, money(d[item.$2])),
          const Divider(),
          line(c, 'مجمل الربح', money(val(d['sales']) - val(d['cost']))),
          line(c, 'المصاريف المسجلة', money(expenses)),
          line(c, 'تحصيل الدفتر (منفصل)', money(d['collected'])),
          if (val(d['collection_reversals']) != 0)
            line(c, 'إلغاء تحصيل', money(d['collection_reversals'])),
          line(c, 'بعد المصاريف', money(net(d)),
              accent: net(d) < 0 ? gold : mint),
          const SizedBox(height: 8),
          Text(
              'من ${val(d['count'])} فاتورة كاشير مؤكدة، بتوقيت صنعاء. تحصيل الديون لا يُحسب بيعًا جديدًا. لا تشمل الأرقام أي مبيعات أو مصاريف خارج الكاشير.',
              style: TextStyle(color: c.textSecondary, fontSize: 12))
        ])),
    pane(
        c,
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          heading('المبيعات خلال 7 أيام'),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (int i = 0; i < 7; i++)
              Expanded(
                  child: Tooltip(
                      message: '${iso(week[i])} • ${money(values[i])} ر.ي',
                      child: Column(children: [
                        Container(
                            width: 21,
                            height: 5 + 88 * values[i] / peak,
                            decoration: BoxDecoration(
                                color:
                                    i == 6 ? mint : mint.withValues(alpha: .34),
                                borderRadius: BorderRadius.circular(8))),
                        const SizedBox(height: 6),
                        Text('${week[i].day}',
                            style: const TextStyle(fontSize: 12))
                      ])))
          ]),
          const SizedBox(height: 10),
          for (final n in [1, 7, 30]) ...[
            const Divider(),
            line(
                c,
                n == 1 ? 'اليوم مقابل أمس' : 'آخر $n يومًا',
                deltaLabel(
                    sumDays(s, 'sales', n), sumDays(s, 'sales', n, skip: n))),
            line(c, 'المبيعات', money(sumDays(s, 'sales', n))),
            line(c, 'بعد المصاريف', money(sumDays(s, 'net', n)))
          ],
          const Text(
              'كل فترة مقارنة بالفترة السابقة المساوية لها، وتشمل اليوم الجاري.')
        ])),
    for (final b in [
      ('الأكثر مبيعًا اليوم', 'best', 'units'),
      ('الأعلى ربحًا اليوم', 'profit', 'margin')
    ])
      pane(
          c,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            heading(b.$1),
            if (rows(s.data[b.$2]).isEmpty)
              const Text('لم يُسجّل بيع اليوم بعد'),
            for (final v
                in rows(s.data[b.$2]).where((v) => val(v['units']) > 0))
              line(
                  c,
                  v['name'],
                  b.$2 == 'profit'
                      ? money(v[b.$3]) + ' ر.ي'
                      : '${v[b.$3]} وحدة')
          ])),
    action('التفاصيل والفواتير', Icons.receipt_long_rounded,
        () => go(c, 'history'))
  ];
}

class Hint {
  final String title, text, page;
  final IconData icon;
  const Hint(this.title, this.text, this.page, this.icon);
}

List<Hint> hints(Shop s) {
  if (s.data.isEmpty)
    return const [
      Hint('لنبدأ', 'أضف صنفك الأول أو استلم فاتورة لأحلّل بيانات متجرك.',
          'stock', Icons.inventory_2_outlined)
    ];
  final alerts = <Hint>[];
  if (!s.offline && s.savings.isNotEmpty) {
    final price = s.savings.entries.first;
    alerts.add(Hint(
        'وصل سعر الشراء لهدفك',
        '${price.key}' +
            (price.value > 0
                ? ' • توفير ${money(price.value)} ر.ي للعبوة مقابل آخر شراء.'
                : ' • راجع سعر العبوة قبل الطلب.'),
        'prices',
        Icons.notifications_active_outlined));
  }
  if (s.queue.isNotEmpty)
    alerts.add(Hint(
        'المزامنة أولًا',
        'لديك ${s.queue.length} عملية لم يؤكدها الخادم. قد تتغير النتائج بعد المزامنة.',
        'sync',
        Icons.sync));
  final now = DateTime.parse(s.today);
  final stock = s.catalog;
  final due = s.due;
  final expiring = <String>[],
      slow = <String>[],
      urgent = <String>[],
      margin = <String>[];
  for (final i in stock) {
    final q = s.available(i);
    final expiry = DateTime.tryParse(i['expiry'] ?? '');
    final name = i['name'];
    if (q > 0 && expiry != null && expiry.difference(now).inDays <= 14)
      expiring.add('$name • ${i['expiry']}');
    final days =
        now.difference(DateTime.parse(iso(sanaa(val(i['created']))))).inDays +
            1;
    final last = DateTime.parse(iso(sanaa(val(i['lastSale'] ?? i['created']))));
    if (q > 0 && now.difference(last).inDays >= 30) slow.add('$name');
    final sold = val(i['sold']);
    if (q > 0 && days >= 7 && sold >= 3 && q * days / sold <= 4)
      urgent.add('$name • نحو ${(q * days / sold).ceil()} يوم');
    if (q > 0 &&
        val(i['price']) > 0 &&
        val(i['price']) * val(i['qty']) <= val(i['value'])) margin.add('$name');
  }
  if (expiring.isNotEmpty)
    alerts.add(Hint(
        'راجع الصلاحية',
        'منتهي أو ينتهي خلال 14 يومًا\n${expiring.take(3).join('\n')}',
        'stock',
        Icons.event_busy_outlined));
  if (s.low.isNotEmpty)
    alerts.add(Hint(
        'اقترب موعد التموين',
        '${s.low.length} أصناف عند حد الطلب أو أقل، منها ${s.low.take(3).map((v) => v['name']).join('، ')}.',
        'stock',
        Icons.inventory_2_outlined));
  if (urgent.isNotEmpty)
    alerts.add(Hint(
        'تقدير النفاد',
        '${urgent.take(3).join('\n')}\nالتقدير من الرصيد ومتوسط البيع منذ إضافة الصنف، بعد أسبوع على الأقل.',
        'stock',
        Icons.timelapse));
  if (due.isNotEmpty)
    alerts.add(Hint(
        'مواعيد التحصيل',
        '${due.length} حسابات مستحقة بإجمالي ${money(due.fold<int>(0, (a, p) => a + val(p['balance'])))} ر.ي${s.data['morePeople'] == true ? ' في القائمة المحمّلة فقط' : ''}.',
        'ledger',
        Icons.calendar_month_outlined));
  if (margin.isNotEmpty)
    alerts.add(Hint(
        'راجع سعر البيع',
        'سعر البيع لا يتجاوز متوسط التكلفة في ${margin.take(3).join('، ')}.',
        'stock',
        Icons.price_check_rounded));
  if (slow.isNotEmpty)
    alerts.add(Hint(
        'مخزون بطيء',
        'لم يسجّل الكاشير بيعًا منذ 30 يومًا على الأقل في ${slow.take(3).join('، ')}. راجعها قبل إعادة الطلب.',
        'stock',
        Icons.hourglass_bottom));
  if (s.needs.isNotEmpty)
    alerts.add(Hint(
        'طلب متكرر',
        '${s.needs.first['name']} • طُلب ${s.needs.first['hits']} مرة. راجع النواقص.',
        'needs',
        Icons.playlist_add_check));
  final week = sumDays(s, 'sales', 7),
      previous = sumDays(s, 'sales', 7, skip: 7);
  alerts.add(Hint(
      'مبيعات الأسبوع',
      '${money(week)} ر.ي • ${deltaLabel(week, previous)} مقابل الأيام السبعة السابقة.',
      'reports',
      Icons.bar_chart_rounded));
  return alerts;
}

List<Widget> assistantView(BuildContext c, Shop s) => [
      Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(
                  colors: [Color(0xff092f34), Color(0xff08584a)])),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.auto_awesome, color: gold, size: 33),
              SizedBox(width: 10),
              Text('zaza',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 29,
                      fontWeight: FontWeight.w900))
            ]),
            const SizedBox(height: 12),
            const Text('على ماذا نركّز اليوم؟',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 5),
            Text('من بيانات متجرك • ${stamp(s.data['fetched'])}',
                style: const TextStyle(color: Color(0xffcbebdf))),
            const SizedBox(height: 14),
            Wrap(spacing: 6, children: [
              for (final item in [
                ('كم ربحت؟', 'reports'),
                ('ماذا أطلب؟', 'stock'),
                ('من عليه دين؟', 'ledger')
              ])
                ActionChip(
                    label: Text(item.$1), onPressed: () => go(c, item.$2))
            ])
          ])),
      const SizedBox(height: 12),
      ZazaQuestions(s, key: ValueKey(s.scope)),
      heading('اقتراحات اليوم'),
      for (final h in hints(s))
        tile(c, h.title, h.text, h.icon, tap: () => go(c, h.page)),
      const Text(
          'يحلّل zaza البيانات المحمّلة على هذا الجهاز دون إرسالها إلى نموذج خارجي. التقديرات تعتمد على اكتمال التسجيل. لا يرسل طلبًا أو رسالة تلقائيًا.')
    ];

class ZazaQuestions extends StatefulWidget {
  final Shop shop;
  const ZazaQuestions(this.shop, {super.key});
  @override
  State<ZazaQuestions> createState() => _QuestionsState();
}

class _QuestionsState extends State<ZazaQuestions> {
  final input = TextEditingController();
  String question = '';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void answer() {
    FocusScope.of(context).unfocus();
    setState(() => question = input.text.trim());
  }

  Hint reply(Shop s) {
    final q = ArabicNormalizer.normalize(question);
    bool mentions(String pattern) => RegExp(pattern).hasMatch(q);
    final n = mentions('اسبوع|أسبوع')
        ? 7
        : mentions('شهر')
            ? 30
            : 1;
    final when = n == 1 ? 'اليوم' : 'آخر $n يومًا';
    if (mentions('ربح|ربحت|ارباح|كسب|دخل|صافي|مبيع|بعت|مصروف|مصاري')) {
      final sales = sumDays(s, 'sales', n), netValue = sumDays(s, 'net', n);
      return Hint(
          when,
          'المبيعات ${money(sales)} ر.ي. بعد طرح تكلفة البضاعة والمصاريف المسجلة، ${netValue < 0 ? "الخسارة" : "الربح"} ${money(netValue.abs())} ر.ي.',
          'reports',
          Icons.bar_chart_rounded);
    }
    if (mentions('دين|ديون|عليه|تحصيل|سداد|استحق')) {
      final list = s.due;
      final total = list.fold<int>(0, (sum, v) => sum + val(v['balance']));
      return Hint(
          'التحصيل',
          list.isEmpty
              ? 'لا توجد مواعيد مستحقة في القائمة المحمّلة.'
              : 'في القائمة المحمّلة ${list.length} حسابات مستحقة بمجموع ${money(total)} ر.ي، منها ${list.take(3).map((v) => v['name']).join('، ')}.',
          'ledger',
          Icons.calendar_month_outlined);
    }
    if (mentions('نفاد|ناقص|نواقص|اطلب|تموين|ينقص|خلص')) {
      final low = s.low;
      return Hint(
          'مقترح التموين',
          low.isEmpty
              ? 'كل الأصناف المسجلة فوق حدود إعادة الطلب.'
              : 'ابدأ بمراجعة ${low.take(4).map((v) => v['name']).join('، ')}. الرصيد عند الحد الذي حددته أو أقل.',
          'stock',
          Icons.inventory_2_outlined);
    }
    if (mentions('سعر|سعره|اسعار|توفير|خصم'))
      return Hint(
          'أسعار الجملة',
          s.savings.isEmpty
              ? 'حدّد سعرًا مستهدفًا لعبواتك وقارنها بآخر فاتورة.'
              : 'بلغت ${s.savings.length} عبوات سعر الشراء المطلوب.',
          'prices',
          Icons.price_check_outlined);
    final matches = s.catalog.where((i) {
      final name = ArabicNormalizer.normalize(i['name']);
      return name.isNotEmpty && (name.contains(q) || q.contains(name));
    }).take(4);
    if (matches.isNotEmpty)
      return Hint(
          'من مخزونك',
          matches
              .map((i) =>
                  "${i['name']} • ${s.available(i)} ${i['unit']}، سعر البيع ${money(i['price'])} ر.ي")
              .join('\n'),
          'stock',
          Icons.inventory_2_outlined);
    return const Hint(
        'جرّب سؤالًا محددًا',
        'أستطيع الإجابة عن المبيعات والأرباح والديون والنواقص وأسعار الجملة. اكتب اسم صنف لمعرفة رصيده.',
        'stock',
        Icons.auto_awesome_outlined);
  }

  @override
  Widget build(BuildContext c) {
    final result = question.isEmpty ? null : reply(widget.shop);
    return Column(children: [
      TextField(
          controller: input,
          maxLength: 100,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => answer(),
          decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: c.bgCard,
              hintText: 'اسأل zaza أو اكتب اسم صنف',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none),
              suffixIcon: IconButton(
                  tooltip: 'اسأل',
                  onPressed: answer,
                  icon: const Icon(Icons.arrow_back_rounded, color: mint)))),
      if (result != null) ...[
        const SizedBox(height: 12),
        tile(c, result.title, result.text, result.icon,
            tap: () => go(c, result.page))
      ]
    ]);
  }
}
