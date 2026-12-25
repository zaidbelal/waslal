part of 'shop.dart';

class ZazaButton extends ConsumerWidget {
  final ValueChanged<int> onSection;
  const ZazaButton({required this.onSection, super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final s = ref.watch(shopProvider.select((s) => s.scope));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(message: 'زازا • اضغط للتحدث أو اضغط مطولًا للكتابة',
        child: Material(
          color: pine, shape: const CircleBorder(), clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(s),
            onTap: () => openZaza(c, ref.read(shopProvider), voice: true, section: onSection),
            onLongPress: () => openZaza(c, ref.read(shopProvider), section: onSection),
            child: Ink(width: 54, height: 54,
              decoration: const BoxDecoration(shape: BoxShape.circle,
                gradient: LinearGradient(begin: Alignment.topRight,
                  end: Alignment.bottomLeft, colors: [Color(0xff1dc892), pine])),
              child: const Stack(alignment: Alignment.center, children: [
                Icon(Icons.graphic_eq_rounded, size: 30, color: Colors.white),
                Positioned(top: 6, right: 7, child: Icon(Icons.star_rounded, size: 11, color: Color(0xffffd67a))),
              ])),
          ),
        )),
    );
  }
}

Future<void> openZaza(BuildContext c, Shop s,
    {bool voice = false, ValueChanged<int>? section}) async {
  if (!s.valid(s.generation)) return;
  final generation = s.generation;
  final destination = await showModalBottomSheet<String>(
    context: c, useSafeArea: true, isScrollControlled: true,
    backgroundColor: c.bgPage, clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
    builder: (_) => ZazaPanel(s, generation, voice: voice, canSwitch: section != null),
  );
  if (!c.mounted || !s.valid(generation) || destination == null) return;
  final tab = const ['shop', 'store', 'orders', 'account', 'invoices'].indexOf(destination);
  if (destination == 'openShift') {
    if (!s.opened && s.ready && !s.busy) await openShift(c,s);
  } else if (destination.startsWith('sell:') || destination.startsWith('edit:')) {
    final parts=destination.split(':');
    final item=s.catalog.where((i)=>i['id']==parts[1]).firstOrNull;
    if(item==null) { toast(c,'حدّث المخزون ثم اختر الصنف'); return; }
    if(parts.first=='edit') {
      if(s.own) await editStock(c,s,item:item);
    } else if (s.opened && parts[4]==s.shift['id']) {
      Navigator.push(c,MaterialPageRoute(builder:(_)=>StorePage('sale',
          productId:parts[1],pieces:int.parse(parts[2]),packs:int.parse(parts[3]))));
    } else {
      toast(c,'تغيّرت الوردية، اطلب البيع من جديد');
    }
  } else if (tab >= 0) {
    section?.call(tab);
  } else if (destination == 'cart') {
    Navigator.push(c, MaterialPageRoute(builder: (_) => const CartScreen()));
  } else if (destination == 'expense') {
    await spend(c, s);
  } else if (pages.containsKey(destination)) {
    go(c, destination);
  }
}

class ZazaPanel extends ConsumerStatefulWidget {
  final Shop shop;
  final int generation;
  final bool voice, canSwitch;
  const ZazaPanel(this.shop, this.generation, {required this.voice, required this.canSwitch, super.key});
  @override
  ConsumerState<ZazaPanel> createState() => _ZazaState();
}

class _ZazaState extends ConsumerState<ZazaPanel> with WidgetsBindingObserver {
  final input = TextEditingController();
  final speaker = FlutterTts();
  final mic = speech.SpeechToText();
  final scroll = ScrollController();
  static _ZazaState? receiver;
  final focus = FocusNode();
  bool speaking = true, economy = true, listening = false, thinking = false;
  int session = 0;
  String answer = 'أقدر أجهّز سلّتك أو أراجع حركة متجرك.', heard = '', route = '';
  String lastKey = '', lastTopic = '';
  String? focusItem;
  List<String> stockOptions = [];
  String pendingQuestion = '';
  List<CartItem> choices = [];
  List<CartItem> plan = [];
  int? spendingLimit;
  Map<String,CartItem>? basedOn;
  bool preparingList = false;
  List<_Instruction> pending = [];
  final draftLines = <CartItem>[];
  Map<String, CartItem>? before, after;
  List<String> notes = [];
  List<ProductModel>? catalog;
  String requestText = '';
  Shop get s => widget.shop;
  bool get active => mounted && s.valid(widget.generation) &&
      ModalRoute.of(context)?.isCurrent == true;
  String get languageKey => 'zaza_local_${s.scope}';
  Future<void> clearPreferences() async {
    if (!await confirm(context, 'نسيان الاختيارات السابقة',
        'يحفظ زازا آخر ٣٠ اختيار عبوة على جهازك لترتيب الخيارات. لن تتغيّر السلة.',
        action:'مسح الاختيارات') || !active) return;
    try {
      await _safe.delete(key:'zaza_choices_${s.scope}');
      if(active) await say('تم مسح تفضيلات العبوات.');
    } catch (_) {
      if(active) await say('تعذّر مسح التفضيلات.');
    }
  }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    receiver = this;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final pref = await _safe.read(key: languageKey);
        if (!active) return;
        setState(() {
          economy = pref != 'online';
          speaking = widget.voice;
        });
      } catch (_) { speaking = widget.voice; }
      if (!active) return;
      if (widget.voice) {
        await listen();
      } else {
        focus.requestFocus();
      }
    });
  }

  void cancelVoice() {
    session++;
    listening = false;
    if (mic.isListening) unawaited(mic.cancel());
    speaker.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      cancelVoice();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (receiver == this) {
      receiver = null;
      cancelVoice();
    }
    scroll.dispose();
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void failVoice() {
    if (!mounted || !listening) return;
    session++;
    setState(() {
      listening = false;
      answer = economy
          ? 'تعذّر الاستماع محليًا. تأكد من إذن الميكروفون ودعم العربية، أو بدّل وضع الصوت واكتب طلبك.'
          : 'تعذّر سماع الطلب. راجع إذن الميكروفون والاتصال أو اكتب طلبك.';
    });
  }

  Future<void> listen() async {
    if (thinking || !active) return;
    if (listening) {
      await mic.stop();
      return;
    }
    final run = ++session;
    focus.unfocus();
    setState(() { listening = true; heard = ''; route = ''; });
    try {
      try { await speaker.stop(); } catch (_) {}
      if (!active || run != session) return;
      final ok = await mic.initialize(
        onError: (_) => receiver?.failVoice(),
        onStatus: (status) {
          final panel = receiver;
          if (status != 'done' || panel == null || !panel.listening) return;
          final token = panel.session;
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (panel.mounted && token == panel.session && panel.listening) panel.failVoice();
          });
        });
      if (!active || run != session) return;
      if (!ok) { failVoice(); return; }
      final locales = (await mic.locales()).where((l) => l.localeId.startsWith('ar')).toList();
      if (!active || run != session) return;
      final lang = locales.where((l) => l.localeId.toLowerCase().endsWith('ye')).firstOrNull ??
          locales.where((l) => l.localeId.toLowerCase().endsWith('sa')).firstOrNull ??
          locales.firstOrNull;
      if (lang == null) { failVoice(); return; }
      await mic.listen(localeId: lang.localeId,
        listenFor: const Duration(seconds: 24), pauseFor: const Duration(seconds: 3),
        listenOptions: speech.SpeechListenOptions(onDevice: economy,
            cancelOnError: true, partialResults: true),
        onResult: (r) {
          if (!active || run != session || !listening) return;
          setState(() => heard = r.recognizedWords.trim());
          if (!r.finalResult) return;
          if (heard.isEmpty) { failVoice(); return; }
          session++;
          setState(() => listening = false);
          unawaited(mic.stop());
          unawaited(submit(heard));
        });
      Future<void>.delayed(const Duration(seconds: 27), () {
        if (mounted && session == run && listening) {
          unawaited(mic.cancel());
          failVoice();
        }
      });
    } catch (_) {
      if (run == session) failVoice();
    }
  }

  Future<void> say(String message, {String link = '', bool private = false}) async {
    if (!active) return;
    setState(() { answer = message; route = link; });
    if (!speaking || private) return;
    try {
      await speaker.setLanguage('ar-SA');
      if (active && speaking && !listening) await speaker.speak(message.length <= 140 ? message : message.split('\n').first);
    } catch (_) { /* The visible answer is always available. */ }
  }

  void editRequest(String text) {
    if (!active || listening || thinking || text.isEmpty) return;
    setState(() {
      clearRequest();
      heard = '';
      route = '';
      answer = 'عدّل الأصناف والكميات ثم اضغط إرسال.';
    });
    input.value = TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length),
    );
    focus.requestFocus();
  }

  Future<void> submit(String raw, {CartItem? choice, bool approved = false}) async {
    if (!active || listening || thinking || raw.trim().isEmpty) return;
    focus.unfocus();
    input.clear();
    setState(() {
      heard = raw.trim();
      thinking = true;
      route = '';
    });
    try {
      // A missing speech engine must not disable typed commands.
      try { await speaker.stop(); } catch (_) {}
      if (!active) return;
      await respond(raw, choice: choice, approved: approved);
    } catch (_) {
      if (active) {
        final original = requestText;
        clearRequest();
        requestText = original;
        await say('تعذّر إكمال الطلب. راجع السلة والاتصال قبل إعادة المحاولة.', link: 'cart');
      }
    } finally {
      if (mounted) {
        setState(() => thinking = false);
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    }
  }

  Future<void> toggleMode() async {
    if (thinking || listening) return;
    if (economy && !await confirm(context, 'استخدام خدمة الصوت في الجهاز؟',
        'قد ترسل خدمة النظام التسجيل إلى خوادمها لفهم العربية. يمكنك العودة لوضع التوفير في أي وقت.',
        action: 'موافق')) return;
    if (!active) return;
    setState(() => economy = !economy);
    try { await _safe.write(key: languageKey, value: economy ? 'local' : 'online'); } catch (_) {}
  }

  @override
  Widget build(BuildContext c) {
    ref.watch(shopProvider);
    if (!s.valid(widget.generation)) {
      return const SafeArea(child: Padding(padding: EdgeInsets.all(25), child: Text('تغيّر الحساب. افتح المساعد من جديد.')));
    }
    final keyboard = MediaQuery.viewInsetsOf(c).bottom;
    final muted = c.textSecondary;
    final locked = listening || thinking;
    final special = route.startsWith('sell:') || route.startsWith('edit:') || route=='openShift';
    final linkName = route.startsWith('sell:') ? 'مراجعة في الكاشير' :
        route.startsWith('edit:') ? 'تعديل بيانات الصنف' :
        route=='openShift' ? 'إدخال رصيد البداية' : pages[route]?.$1 ?? const {
      'orders': 'طلباتي', 'shop': 'تسوّق', 'store': 'متجري',
      'account': 'حسابي', 'cart': 'عرض السلة', 'invoices': 'السجل'
    }[route];
    return AnimatedPadding(duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: keyboard),
      child: FractionallySizedBox(heightFactor: keyboard > 0 ? 1 : .83,
        child: SafeArea(top: false, child: Column(children: [
          const SizedBox(height: 10),
          Container(height: 4, width: 36, decoration: BoxDecoration(
            color: muted.withValues(alpha: .36), borderRadius: BorderRadius.circular(4))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
            const SizedBox(width: 8),
            const Text('zaza', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(width: 4),
            const Icon(Icons.star_rounded, size: 14, color: gold),
            const Spacer(),
            IconButton(tooltip: 'نسيان اختيارات العبوات', onPressed: locked ? null : clearPreferences,
              icon: const Icon(Icons.history_toggle_off_rounded)),
            IconButton(tooltip: speaking ? 'كتم الصوت' : 'نطق الإجابة',
              icon: Icon(speaking ? Icons.volume_up_outlined : Icons.volume_off_outlined),
              onPressed: () {
                setState(() => speaking = !speaking);
                if (!speaking) speaker.stop();
              }),
            IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
          ])),
          Expanded(child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 6, 20, 8), children: [
            if (keyboard == 0 && (listening || (heard.isEmpty && input.text.isEmpty)))
              Center(child: _VoiceRing(on: listening)),
            if (heard.isNotEmpty)
              Align(alignment: AlignmentDirectional.centerStart, child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                decoration: BoxDecoration(color: mint.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(19)), child: Text(heard))),
            const SizedBox(height: 12),
            if (thinking) const LinearProgressIndicator(minHeight: 2)
            else Semantics(liveRegion: true, child: Text(listening ? 'أسمعك…' : answer,
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 17,
                  fontWeight: FontWeight.w700, height: 1.7))),
            const SizedBox(height: 12),
            if (!locked) ...[
              for (final (index, i) in choices.indexed)
                tile(c, '${index + 1}. ${_description(i)}', '${ledgerMoney(i.unitPrice)} ر.ي • ${i.unitLabel}',
                    Icons.shopping_basket_outlined, tap: () => submit(_description(i), choice: i)),
              if (plan.isNotEmpty) ...[
                for (final i in plan)
                  tile(c, _description(i), '${i.quantity} × ${ledgerMoney(i.unitPrice)} ر.ي',
                      Icons.local_mall_outlined),
                action('إضافة المقترح للسلة',Icons.add_shopping_cart,()=>submit('اعتماد المقترح',approved:true)),
              ],
              if (requestText.isNotEmpty || plan.isNotEmpty || choices.isNotEmpty)
                Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
                  if (requestText.isNotEmpty)
                    TextButton.icon(onPressed: () => editRequest(requestText),
                      icon: const Icon(Icons.edit_outlined), label: const Text('تعديل الطلب')),
                  if (plan.isNotEmpty || choices.isNotEmpty)
                    TextButton.icon(onPressed: () => submit('إلغاء'),
                      icon: const Icon(Icons.close), label: const Text('إلغاء')),
                ]),
              if (!locked && stockOptions.isNotEmpty)
                Wrap(spacing:6,children:[
                  for(var n=0;n<stockOptions.length;n++)
                    ActionChip(label:Text('${n+1}'),onPressed:()=>submit('${n+1}')),
                ]),
              if (!locked && linkName != null && (special || widget.canSwitch || pages.containsKey(route) || route == 'cart'))
                action(linkName, Icons.arrow_back_rounded, () => Navigator.pop(c, route)),
              if (after != null)
                TextButton.icon(onPressed: () => submit('تراجع'), icon: const Icon(Icons.undo),
                    label: const Text('تراجع عن آخر تعديل للسلة')),
              if (heard.isEmpty && s.own && input.text.isEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text('جرّب كتابة قائمة مشتريات'),
                  onPressed: () => editRequest('كرتونين حليب و٣ علب تونة'),
                ),
              if (heard.isEmpty && input.text.isEmpty)
                Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
                  for (final q in ['ملخص ورديتي', 'كم ربحت اليوم؟', 'إيش ناقص؟', 'كم إجمالي السلة؟', 'قيمة المخزون', 'وين طلبي؟'])
                    ActionChip(label: Text(q), onPressed: () => submit(q)),
                ]),
            ],
          ])),
          if (keyboard == 0)
            TextButton.icon(onPressed: locked ? null : toggleMode,
              icon: Icon(economy ? Icons.data_saver_on : Icons.language, size: 17),
              label: Text(economy ? 'توفير البيانات • صوت محلي' : 'صوت الجهاز • قد يستخدم الإنترنت')),
          Padding(padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
            child: Row(children: [
              Expanded(child: TextField(controller: input, focusNode: focus, maxLength: 240,
                enabled: !locked, onSubmitted: (v) => submit(v), textInputAction: TextInputAction.send,
                decoration: InputDecoration(hintText: 'اكتب طلبك', counterText: '', filled: true,
                  fillColor: c.bgCard, border: OutlineInputBorder(borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide.none),
                  suffixIcon: IconButton(tooltip: 'إرسال', icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => submit(input.text))))),
              const SizedBox(width: 8),
              IconButton.filled(tooltip: listening ? 'إنهاء الكلام' : 'تحدث',
                iconSize: 28, padding: const EdgeInsets.all(14),
                style: IconButton.styleFrom(backgroundColor: listening ? Colors.red.shade700 : pine),
                onPressed: thinking ? null : listen,
                icon: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white)),
            ])),
        ]))));
  }
}

class _VoiceRing extends StatefulWidget {
  final bool on;
  const _VoiceRing({required this.on});
  @override
  State<_VoiceRing> createState() => _RingState();
}

class _RingState extends State<_VoiceRing> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 920));
  @override
  void dispose() { pulse.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) {
    if (widget.on && !MediaQuery.disableAnimationsOf(c)) {
      if (!pulse.isAnimating) pulse.repeat(reverse: true);
    } else { pulse.stop(); }
    return RepaintBoundary(child: AnimatedBuilder(animation: pulse, builder: (_, __) {
      final t = widget.on ? pulse.value : .15;
      return SizedBox(height: 146, child: Center(child: Container(
        height: 98 + t * 14, width: 98 + t * 14,
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
          BoxShadow(color: mint.withValues(alpha: .13 + .14 * t), blurRadius: 24, spreadRadius: 5 * t),
        ], gradient: const RadialGradient(center: Alignment(.38, -.52), radius: .95,
            colors: [Color(0xff6ef4ba), Color(0xff119775), Color(0xff044336)])),
        child: const Icon(Icons.graphic_eq_rounded, size: 50, color: Colors.white))));
    }));
  }
}
