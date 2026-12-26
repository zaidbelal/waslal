part of 'shop.dart';

// UPC-A may arrive as EAN-13 with a leading zero. Preserve every other
// character, including significant leading zeros in a merchant's own codes.
final _upcPattern = RegExp(r'^[0-9]{12}$');
final _localDigits = RegExp(r'[٠-٩۰-۹٫]');
String _lensCode(String code) {
  if (code.isEmpty) return '';
  final clean = _localDigits.hasMatch(code) ? digits(code) : code.trim();
  return _upcPattern.hasMatch(clean) ? '0$clean' : clean;
}

class _LensIndex {
  final List<RowData> source;
  final items = <String, RowData>{};
  final codes = <String, List<RowData>>{};

  _LensIndex(this.source) {
    for (final item in source) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      items[id] = item;
      final known = <String>{
        _lensCode(item['barcode']?.toString() ?? ''),
        if (item['codes'] is List)
          for (final code in item['codes'] as List) _lensCode(code.toString()),
      };
      for (final code in known) {
        if (code.isNotEmpty) (codes[code] ??= <RowData>[]).add(item);
      }
    }
  }
}

// Stock and the cashier both count base units. A six-pack is six base
// units even when the store received the item as a carton of 24.
Map<int, String> _saleSizes(RowData item) {
  final per = packSize(item);
  final carton = val(item['salePer']);
  final sizes = <int, String>{
    1: item['unit']?.toString() ?? 'حبة',
    if (per > 1) per: '${_packName(item)} × $per',
    if (carton > 1 && carton != per) carton: 'كرتون × $carton',
  };
  for (final unit in rows(item['scanUnits'])) {
    final qty = val(unit['qty']);
    if (qty <= 1 || qty > 100000) continue;
    final label = unit['label']?.toString().trim() ?? '';
    sizes.putIfAbsent(qty, () => '${label.isEmpty ? "عبوة" : label} × $qty');
  }
  return sizes;
}

int? _scannedUnits(RowData item, String raw) {
  final code = _lensCode(raw);
  final sizes = <int>{
    for (final unit in rows(item['scanUnits']))
      if (_lensCode(unit['code']?.toString() ?? '') == code &&
          val(unit['qty']) > 0 && val(unit['qty']) <= 100000)
        val(unit['qty']),
  };
  if (sizes.length == 1) return sizes.single;
  if (sizes.isNotEmpty || _saleSizes(item).length > 1) return null;
  // An old cached product or a product-level code has no proven pack size.
  if (item['product'] != null || (item['codes'] is List && (item['codes'] as List).isNotEmpty)) {
    return null;
  }
  return 1;
}

int? _expiryDays(RowData item) {
  final raw = item['expiry']?.toString() ?? '';
  if (raw.isEmpty) return null;
  // Store expiry dates are civil dates in Sana'a, independent of device zone.
  final expiry = DateTime.tryParse('${raw}T00:00:00Z');
  return expiry?.difference(DateTime.parse('${dayNow()}T00:00:00Z')).inDays;
}

class _LensView extends StatefulWidget {
  final _RegisterState register;
  const _LensView(this.register);

  @override
  State<_LensView> createState() => _LensViewState();
}

class _LensViewState extends State<_LensView> with WidgetsBindingObserver {
  _RegisterState get register => widget.register;
  Shop get s => register.s;
  Map<String, int> get basket => register.basket;
  late bool batch = register.continuous;
  late final int generation = s.generation;
  late _LensIndex index = _LensIndex(s.catalog);
  bool foreground = true;
  bool sheet = false;
  bool paused = false;
  String? inspected;
  String? unknown;
  String? lastItem;
  String? lastCode;
  int lastAdded = 0;
  int? factor;
  int count = 1;
  String message = '';
  final cooldown = Stopwatch()..start();
  int nextRead = 0;

  bool get active => mounted && s.valid(generation) && register.inLens;
  bool get editing => s.own && !s.offline && !s.busy && s.queue.isEmpty;
  bool get showingItem => inspected != null || unknown != null;
  bool get canClose => register.launchedInLens && basket.isEmpty && !showingItem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cooldown.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || state == AppLifecycleState.inactive) return;
    final visible = state == AppLifecycleState.resumed;
    if (visible != foreground) setState(() => foreground = visible);
  }

  void reindex() {
    if (!identical(index.source, s.catalog)) index = _LensIndex(s.catalog);
  }

  void resume() {
    if (!active) return;
    setState(() {
      inspected = null;
      unknown = null;
      factor = null;
      count = 1;
      paused = false;
      message = '';
      nextRead = cooldown.elapsedMilliseconds + 450;
    });
  }

  void back() {
    if (showingItem) {
      resume();
    } else if (canClose) {
      Navigator.pop(context);
    } else {
      register.showLens(false);
    }
  }

  void inspect(RowData item, {int? units, String note = ''}) {
    final choices = _saleSizes(item);
    setState(() {
      unknown = null;
      inspected = item['id'] as String;
      factor = units ?? (choices.length > 1 ? null : 1);
      count = 1;
      message = note;
    });
  }

  void record(RowData item, int qty, {bool again = false}) {
    if (!active || s.busy || !s.opened || qty < 1) return;
    final id = item['id'] as String;
    if ((_expiryDays(item) ?? 0) < 0) {
      inspect(item, note: 'راجع الصلاحية قبل البيع.');
      return;
    }
    if (!register.add(item, qty)) {
      inspect(item, note: 'راجع السعر والرصيد المتاح.');
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      lastItem = id;
      lastAdded = qty;
      inspected = null;
      unknown = null;
      message = '';
      if (again) batch = true;
      nextRead = cooldown.elapsedMilliseconds + 550;
    });
  }

  void undoScan() {
    final item = index.items[lastItem];
    if (item == null || lastAdded <= 0 || (basket[lastItem] ?? 0) < lastAdded) return;
    if (register.add(item, -lastAdded)) {
      setState(() {
        lastItem = null;
        lastAdded = 0;
        message = 'تراجعت عن آخر إضافة.';
      });
    }
  }

  Future<void> readCode(String raw, {bool manual = false}) async {
    if (!active || sheet || !foreground || s.data.isEmpty || !TickerMode.of(context) ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final code = _lensCode(raw);
    if (!manual && (paused || showingItem || code == lastCode ||
        cooldown.elapsedMilliseconds < nextRead)) return;
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,48}$').hasMatch(code)) {
      nextRead = cooldown.elapsedMilliseconds + 1200;
      setState(() => message = 'هذا الرمز غير صالح كرقم صنف. جرّب الباركود المطبوع على العبوة.');
      return;
    }
    if (s.busy && batch) return;
    lastCode = code;
    reindex();
    final matches = index.codes[code] ?? const <RowData>[];
    if (matches.isEmpty) {
      setState(() {
        unknown = digits(raw);
        inspected = null;
        message = '';
      });
      return;
    }
    final RowData item;
    if (matches.length > 1) {
      setState(() => sheet = true);
      try {
        final picked = await register._chooseProduct(matches, 'أكثر من صنف يحمل هذا الرمز');
        if (!active || picked == null) return;
        reindex();
        final match = index.items[picked['id']];
        if (match == null || !(index.codes[code]?.contains(match) ?? false)) {
          toast(context, 'تغيّر ربط الباركود. أعد البحث.');
          return;
        }
        item = match;
      } finally {
        if (mounted) setState(() => sheet = false);
      }
    } else {
      item = matches.single;
    }
    if (!active) return;
    final units = _scannedUnits(item, raw);
    if (batch && s.opened && units != null && matches.length == 1 && !s.busy &&
        val(item['price']) > 0 && (_expiryDays(item) ?? 0) >= 0 &&
        s.available(item) - (basket[item['id']] ?? 0) >= units) {
      record(item, units);
    } else {
      unawaited(HapticFeedback.selectionClick());
      inspect(item, units: units, note: units == null && _saleSizes(item).length > 1
          ? 'اختر وحدة البيع لهذا الرمز.' : '');
    }
  }

  Future<void> manualEntry({required bool byName}) async {
    if (!active || sheet) return;
    setState(() => sheet = true);
    String? code;
    try {
      if (byName) {
        final row = await register._chooseProduct(s.catalog, 'البحث في مخزون المتجر');
        if (!active || row == null) return;
        reindex();
        final current = index.items[row['id']];
        if (current != null) inspect(current);
      } else {
        final input = await ask(context, 'إدخال يدوي', ['باركود الصنف'],
          action: 'بحث', validate: (v) => RegExp(r'^[A-Za-z0-9_.-]{1,48}$').hasMatch(digits(v.first))
              ? null : 'أدخل باركودًا صحيحًا حتى ٤٨ حرفًا');
        code = input?.first;
      }
    } finally {
      if (mounted) setState(() => sheet = false);
    }
    if (active && code != null) await readCode(code, manual: true);
  }

  Future<void> linkCode(String code, {required bool existing}) async {
    if (!active || !editing) return;
    RowData? item;
    if (existing) {
      item = await register._chooseProduct(s.catalog, 'اختر صنفًا لربط الباركود');
      if (!active || item == null || !editing) return;
      if ((item['barcode'] ?? '') != '' &&
          !await confirm(context, 'استبدال باركود البيع؟', 'سيحل $code محل الباركود اليدوي لصنف ${item["name"]}.')) return;
    }
    if (!active || !editing) return;
    reindex();
    if ((index.codes[_lensCode(code)] ?? []).isNotEmpty) {
      await readCode(code, manual: true);
      return;
    }
    await editStock(context, s, item: item, barcode: code);
    if (!active) return;
    reindex();
    final saved = index.codes[_lensCode(code)];
    if (saved != null && saved.length == 1) inspect(saved.single);
  }

  Future<void> price(RowData item) async {
    if (!active || !editing) return;
    final result = await ask(context, 'تعديل سعر البيع', ['سعر الوحدة بالريال'],
      numeric: {0}, initial: [fieldMoney(item['price'])],
      help: '${item["name"]} • متوسط الشراء ${money(averageCost(item))} ر.ي',
      validate: (v) {
        final n = amount(v.first);
        return n != null && n > 0 && n <= 1000000000 ? null : 'راجع سعر البيع';
      });
    if (!active || result == null || !editing) return;
    final next = amount(result.first)!;
    if (next == val(item['price'])) return;
    if (!await confirm(context, 'حفظ السعر الجديد؟',
        '${item["name"]} • ${money(next)} ر.ي لكل ${item["unit"]}', action: 'حفظ السعر')) return;
    if (!active || !editing) return;
    await commit(context, s, 'item', {
      'item': item['id'], 'revision': item['revision'], 'name': item['name'],
      'barcode': item['barcode'] ?? '', 'unit': item['unit'], 'price': next,
      'low': val(item['low']), 'expiry': item['expiry'] ?? '',
      'target': val(item['target']), 'add': 0, 'cost': 0,
    });
  }

  Widget modes(BuildContext c) {
    final accent = c.isDark ? mint : pine;
    return Container(
      decoration: BoxDecoration(color: c.bgCard, borderRadius: BorderRadius.circular(18)),
      padding: const EdgeInsets.all(4),
      child: Row(children: [
        for (final continuous in [false, true])
          Expanded(child: Semantics(
            selected: continuous == batch,
            child: Material(
              color: continuous == batch ? accent : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: continuous == batch ? null : () {
                  setState(() {
                    batch = continuous;
                    lastCode = null;
                    message = '';
                    paused = false;
                    nextRead = cooldown.elapsedMilliseconds + 500;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(continuous ? Icons.point_of_sale_rounded : Icons.qr_code_scanner_rounded,
                        size: 19, color: continuous == batch
                          ? (c.isDark ? const Color(0xff002d22) : Colors.white) : c.textSecondary),
                      const SizedBox(width: 7),
                      Text(continuous ? 'مسح متواصل' : 'فحص صنف',
                        style: TextStyle(fontWeight: FontWeight.w800,
                          color: continuous == batch
                            ? (c.isDark ? const Color(0xff002d22) : Colors.white) : c.textSecondary)),
                    ],
                  )),
                ),
              ),
            ),
          )),
      ]),
    );
  }

  Widget viewfinder(BuildContext c) {
    final last = index.items[lastItem];
    final camera = !sheet && !paused && foreground &&
        TickerMode.of(c) && ModalRoute.of(c)?.isCurrent == true;
    final height = (MediaQuery.sizeOf(c).height * .34).clamp(215.0, 350.0).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      modes(c),
      const SizedBox(height: 14),
      SizedBox(height: height, child: camera
        ? _LensCamera(onRead: (code) => unawaited(readCode(code)))
        : Container(
            decoration: BoxDecoration(color: const Color(0xff102521), borderRadius: BorderRadius.circular(26)),
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: () => setState(() => paused = false),
              icon: const Icon(Icons.videocam_outlined, color: mint),
              label: const Text('استئناف الكاميرا', style: TextStyle(color: Colors.white)),
            ),
          )),
      const SizedBox(height: 9),
      Row(children: [
        Expanded(child: TextButton.icon(
          onPressed: sheet ? null : () => manualEntry(byName: false),
          icon: const Icon(Icons.keyboard_outlined),
          label: const FittedBox(fit: BoxFit.scaleDown, child: Text('كتابة الباركود')),
        )),
        Expanded(child: TextButton.icon(
          onPressed: sheet || s.catalog.isEmpty ? null : () => manualEntry(byName: true),
          icon: const Icon(Icons.search_rounded),
          label: const FittedBox(fit: BoxFit.scaleDown, child: Text('بحث بالاسم')),
        )),
        IconButton(
          tooltip: paused ? 'تشغيل الكاميرا' : 'إيقاف الكاميرا مؤقتًا',
          onPressed: () => setState(() => paused = !paused),
          icon: Icon(paused ? Icons.play_circle_outline : Icons.pause_circle_outline),
        ),
      ]),
      if (message.isNotEmpty)
        Padding(padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(liveRegion: true, child: Text(message, textAlign: TextAlign.center))),
      if (batch && !s.opened)
        action('فتح الوردية للبيع', Icons.lock_open_rounded, s.busy || s.offline
            ? null : () => openShift(c, s)),
      if (batch && last != null && lastAdded > 0)
        pane(c, Column(children: [
          Row(children: [
            _photo(last),
            const SizedBox(width: 12),
            Expanded(child: Semantics(liveRegion: true, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(last['name'], style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('أُضيف $lastAdded ${last["unit"]} • ${money(val(last["price"])*lastAdded)} ر.ي'),
                Text('في الفاتورة ${basket[lastItem] ?? 0} ${last["unit"]}',
                  style: TextStyle(color: c.textSecondary, fontSize: 12)),
              ],
            ))),
          ]),
          const Divider(),
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            TextButton.icon(onPressed: s.busy ? null : undoScan,
              icon: const Icon(Icons.undo_rounded), label: const Text('تراجع')),
            FilledButton.tonalIcon(
              onPressed: s.busy ? null : () => record(last, lastAdded),
              icon: const Icon(Icons.add_rounded), label: const Text('نفس الكمية')),
          ]),
        ])),
      Text(batch
          ? 'مرّر الأصناف بالتتابع. لتكرار آخر عبوة اضغط «نفس الكمية». لن يُسجّل البيع حتى تؤكد الدفع.'
          : 'اعرض سعر البيع والرصيد من مخزون متجرك. لن يغيّر الفحص الكمية.',
        textAlign: TextAlign.center, style: TextStyle(color: c.textSecondary, height: 1.6, fontSize: 13)),
      if (lastCode != null)
        TextButton.icon(onPressed: () => setState(() {
          lastCode = null;
          nextRead = 0;
        }), icon: const Icon(Icons.refresh), label: const Text('السماح بمسح الرمز نفسه مجددًا')),
    ]);
  }

  Widget missing(BuildContext c, String code) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pane(c, Column(children: [
        const Icon(Icons.inventory_2_outlined, size: 44, color: mint),
        const SizedBox(height: 14),
        const Text('الباركود غير مرتبط بصنف', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        SelectableText(code, textDirection: TextDirection.ltr),
        const SizedBox(height: 10),
        Text(s.own
            ? 'إذا كان الصنف موجودًا، اربطه حتى يظل رصيده في مكان واحد.'
            : 'اطلب من صاحب المتجر ربط هذا الرمز بالصنف.',
          style: TextStyle(color: c.textSecondary), textAlign: TextAlign.center),
      ])),
      if (s.own) ...[
        if (s.catalog.isNotEmpty)
          action('ربط بصنف موجود', Icons.link, editing ? () => linkCode(code, existing: true) : null),
        action('إضافة صنف للمخزون', Icons.add_box_outlined,
          editing ? () => linkCode(code, existing: false) : null),
        if (!editing) const Text('أكمل المزامنة لتعديل المخزون.'),
      ],
      TextButton.icon(onPressed: () => resume(), icon: const Icon(Icons.qr_code_scanner_rounded),
          label: const Text('مسح رمز آخر')),
    ]);
  }

  Widget invoiceBar(BuildContext c) {
    int total = 0;
    int pieces = 0;
    bool missingLine = false;
    for (final line in basket.entries) {
      final item = index.items[line.key];
      if (item == null) {
        missingLine = true;
        continue;
      }
      pieces += line.value;
      total += line.value * val(item['price']);
    }
    return ColoredBox(color: c.bgCard, child: SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text('${basket.length} أصناف • $pieces وحدة')),
          Expanded(child: FittedBox(alignment: AlignmentDirectional.centerEnd,
            fit: BoxFit.scaleDown, child: Text(missingLine ? 'راجع الأصناف' : '${money(total)} ر.ي',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: c.isDark ? mint : pine)))),
        ]),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: action('مراجعة الفاتورة والدفع',
          Icons.receipt_long_outlined, () => register.showLens(false))),
      ]),
    )));
  }

  @override
  Widget build(BuildContext c) {
    reindex();
    final item = index.items[inspected];
    return PopScope(
      canPop: canClose,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        backgroundColor: c.bgPage,
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: const Text('عدسة وصال', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            if (showingItem)
              IconButton(tooltip: 'مسح جديد', onPressed: () => resume(),
                icon: const Icon(Icons.qr_code_scanner_rounded)),
            IconButton(tooltip: 'تحديث المخزون', onPressed: s.busy ? null : s.refresh,
              icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        bottomNavigationBar: basket.isEmpty || s.data.isEmpty ? null : invoiceBar(c),
        body: SafeArea(child: ListView(
          key: ValueKey(inspected ?? (unknown == null ? 'scan' : 'code:$unknown')),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            if (s.busy) const LinearProgressIndicator(minHeight: 2),
            if (s.offline || s.queue.isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 10),
                child: Text('آخر مزامنة ${stamp(s.data["fetched"])} • قد يتغيّر الرصيد بعد تأكيد العمليات.',
                  style: TextStyle(color: c.textSecondary, fontSize: 12))),
            if (s.data.isEmpty && s.busy) _shopLoading(c)
            else if (s.data.isEmpty) _empty(c, Icons.sync_problem, 'تعذّر تحميل المخزون',
                'تحقق من الاتصال ثم حدّث بيانات المتجر.', label: 'تحديث', tap: s.refresh)
            else if (unknown != null) missing(c, unknown!)
            else if (item != null) details(c, item)
            else if (inspected != null)
              _empty(c, Icons.search_off, 'الصنف غير متاح', 'أعد المسح بعد تحديث المخزون.',
                label: 'مسح جديد', tap: () => resume())
            else viewfinder(c),
          ],
        )),
      ),
    );
  }

  Widget details(BuildContext c, RowData item) {
    final id = item['id'] as String;
    final stock = s.available(item);
    final remaining = stock - (basket[id] ?? 0);
    final sale = val(item['price']);
    final cost = averageCost(item);
    final margin = sale - cost;
    final days = _expiryDays(item);
    final expired = days != null && days < 0;
    final low = stock <= val(item['low']);
    final accent = c.isDark ? mint : pine;
    final danger = Theme.of(c).colorScheme.error;
    final unit = item['unit']?.toString() ?? 'حبة';
    final sizes = _saleSizes(item);
    final size = sizes.containsKey(factor) ? factor : null;
    final qty = (size ?? 0) * count;
    final canSell = s.opened && !s.busy && !expired && sale > 0 && qty > 0 &&
        qty <= remaining && qty + (basket[id] ?? 0) <= 100000;
    final linked = (item['product'] ?? '') != '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
              colors: [Color(0xff0a6355), Color(0xff073c38)]),
          borderRadius: BorderRadius.circular(24),
        ),
        child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              _photo(item),
              const SizedBox(width: 13),
              Expanded(child: Text(item['name'],
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 20),
            Text('سعر البيع لكل $unit', style: const TextStyle(color: Color(0xffbbe8db))),
            Text(sale > 0 ? '${money(sale)} ر.ي' : 'لم يحدّد السعر',
              style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w900)),
            const Divider(color: Colors.white24, height: 26),
            Row(children: [
              Icon(Icons.inventory_2_outlined, size: 19, color: low ? gold : mint),
              const SizedBox(width: 8),
              Expanded(child: Text(stock == 0 ? 'نفد المخزون' : 'المتاح ${packBalance(item, stock)}',
                style: TextStyle(color: low ? const Color(0xffffdd91) : Colors.white, fontWeight: FontWeight.w700))),
            ]),
            if (basket.containsKey(id)) Text('في الفاتورة الحالية ${basket[id]} $unit'),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      if (s.own || days != null) pane(c, Column(children: [
        if (s.own) ...[
          line(c, 'متوسط تكلفة $unit', cost > 0 ? '${money(cost)} ر.ي' : 'غير مسجّل'),
          if (cost > 0 && sale > 0) ...[
            line(c, margin < 0 ? 'خسارة الوحدة' : 'ربح الوحدة قبل المصاريف',
              '${money(margin.abs())} ر.ي', accent: margin < 0 ? danger : accent),
            line(c, 'هامش الربح', '${(100 * margin / sale).toStringAsFixed(1)}٪',
              accent: margin < 0 ? danger : accent),
          ],
        ],
        if (days != null)
          line(c, expired ? 'انتهت الصلاحية' : days == 0 ? 'تنتهي اليوم' : 'أقرب انتهاء',
            item['expiry'].toString(), accent: days <= 7 ? danger : null)
        else if (s.own) line(c, 'أقرب انتهاء', 'غير مسجّل'),
      ])),
      if (expired)
        Text('تجاوز الصنف تاريخ الصلاحية المسجّل. راجع المخزون قبل البيع.',
            style: TextStyle(color: danger, fontWeight: FontWeight.bold))
      else if (remaining > 0 && sale > 0) ...[
        if (!s.opened)
          action('فتح الوردية للبيع', Icons.lock_open_rounded,
              s.busy || s.offline ? null : () => openShift(c, s))
        else ...[
          if (message.isNotEmpty) Text(message, style: TextStyle(color: c.textSecondary)),
          if (sizes.length > 1)
            Wrap(spacing: 8, children: [
              for (final entry in sizes.entries)
                ChoiceChip(label: Text(entry.value), selected: entry.key == size,
                  onSelected: (_) => setState(() { factor = entry.key; count = 1; message = ''; })),
            ]),
          if (size != null) ...[
            Row(children: [
              IconButton.filledTonal(tooltip: 'زيادة', onPressed: qty + size <= math.min(remaining, 100000 - (basket[id] ?? 0))
                  ? () => setState(() => count++) : null, icon: const Icon(Icons.add_rounded)),
              Expanded(child: TextButton(
                onPressed: () async {
                  final input = await ask(c, 'تحديد الكمية', [sizes[size]!],
                    numeric: {0}, initial: ['$count'], action: 'تطبيق',
                    validate: (v) {
                      final n = int.tryParse(digits(v.first)) ?? 0;
                      return n > 0 && n <= (math.min(remaining, 100000 - (basket[id] ?? 0)) ~/ size)
                          ? null : 'أدخل عددًا ضمن المتاح';
                    });
                  if (active && input != null) setState(() => count = int.parse(digits(input.first)));
                },
                child: Text('$count', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              )),
              IconButton.filledTonal(tooltip: 'إنقاص', onPressed: count > 1
                  ? () => setState(() => count--) : null, icon: const Icon(Icons.remove_rounded)),
            ]),
            line(c, 'الإجمالي • $qty $unit', '${money(qty * sale)} ر.ي', accent: accent),
            if (qty > remaining) Text('المتاح للفاتورة $remaining $unit فقط.', style: TextStyle(color: danger)),
            const SizedBox(height: 10),
          ],
          if (basket.isEmpty && !batch)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: action('بيع نقدي', Icons.payments_outlined,
                  canSell ? () => register.quickSale(item, qty, credit: false) : null)),
              if (s.roles['credit'] == true) ...[
                const SizedBox(width: 9),
                Expanded(child: action('بيع بالدين', Icons.auto_stories_outlined,
                    canSell ? () => register.quickSale(item, qty, credit: true) : null)),
              ],
            ]),
          OutlinedButton.icon(
            onPressed: canSell ? () => record(item, qty, again: true) : null,
            icon: const Icon(Icons.playlist_add_rounded),
            label: const Text('إضافة للفاتورة ومتابعة المسح'),
          ),
        ],
      ] else if (sale <= 0)
        Text(s.own ? 'حدّد سعر البيع أولًا.' : 'اطلب من المالك تحديد سعر البيع.')
      else if (stock > 0)
        const Text('كل الكمية المتاحة في الفاتورة الحالية.'),
      if (s.own) ...[
        heading('التموين'),
        if (linked)
          _LensQuote(item, key: ValueKey((id, s.data['fetched'], s.offline)), offline: s.offline),
        action(linked ? 'إعادة التموين' : 'ابحث عن بديل في وصال', Icons.shopping_bag_outlined,
          () {
            if (linked) {
              refill(c, [{...item, 'suggestion': _suggest(s, item)}]);
            } else {
              Navigator.push(c, MaterialPageRoute(builder: (_) => NeedSearch(item['name'])));
            }
          }),
        heading('إدارة الصنف'),
        tile(c, 'تعديل سعر البيع', 'تحديث سعر الوحدة دون تغيير الكمية',
          Icons.sell_outlined, tap: editing ? () => price(item) : null),
        tile(c, 'تعديل المخزون', 'تعديل الكمية والتكلفة والباركود والصلاحية',
          Icons.inventory_2_outlined, tap: editing ? () => editStock(c, s, item: item) : null),
        tile(c, 'جرد الصنف', 'مطابقة الكمية الفعلية بالرصيد المسجّل',
          Icons.fact_check_outlined, tap: editing ? () => _countStock(c, s, item) : null),
        if (!editing) const Text('يلزم إكمال المزامنة لتعديل بيانات الصنف.'),
      ] else if (s.roles['order'] == true)
        OutlinedButton.icon(icon: const Icon(Icons.playlist_add_rounded),
          label: const Text('طلب تموين من المالك'),
          onPressed: s.busy || s.offline ? null : () async {
            if (await confirm(c, 'طلب تموين', item['name']) && active && s.roles['order'] == true) {
              await commit(context, s, 'need', {'item': id, 'title': item['name']});
            }
          }),
      TextButton.icon(onPressed: () => resume(), icon: const Icon(Icons.qr_code_scanner_rounded),
        label: const Text('مسح صنف آخر')),
    ]);
  }
}

// Fetch one linked pack on inspection, never for every frame or every item
// in continuous checkout. The refill screen verifies the quote again.
class _LensQuote extends StatefulWidget {
  final RowData item;
  final bool offline;
  const _LensQuote(this.item, {required this.offline, super.key});
  @override
  State<_LensQuote> createState() => _LensQuoteState();
}

class _LensQuoteState extends State<_LensQuote> {
  late final Future<String> quote = loadPrice();
  Future<String> loadPrice() async {
    final item = widget.item;
    final rows = await readLiveCatalog([item['product'].toString()]);
    final row = rows.firstOrNull;
    const unavailable = 'العبوة غير متاحة حاليًا';
    if (row == null || row['is_active'] == false || row['is_deleted'] == true) return unavailable;
    final product = ProductModel.fromMap(row);
    final vid = item['variant'] ?? '';
    final variant = product.variants.where((v) => v.id == vid).firstOrNull;
    if (vid != '' && vid != 'base_default' && variant == null) return unavailable;
    final pack = (variant?.units ?? product.units)
        .where((u) => u.label == item['pack'] && u.qty == val(item['per'])).firstOrNull;
    if (pack == null || pack.price <= 0 || (variant?.stock ?? product.baseStock) <= 0) return unavailable;
    return '${ledgerMoney(pack.price)} ر.ي';
  }

  @override
  Widget build(BuildContext c) {
    final item = widget.item;
    return pane(c, Column(children: [
      line(c, 'آخر شراء • ${item["pack"]}', '${money(item["purchasePack"])} ر.ي'),
      if (widget.offline)
        line(c, 'سعر وصال', 'يلزم الاتصال')
      else
        FutureBuilder<String>(future: quote, builder: (ctx, snapshot) {
          final value = snapshot.hasError ? 'تعذر تحديث السعر' : snapshot.data ?? 'جارٍ التحديث…';
          return line(ctx, 'سعر وصال • ${item["pack"]} × ${item["per"]}', value,
            accent: ctx.isDark ? mint : pine);
        }),
    ]));
  }
}
