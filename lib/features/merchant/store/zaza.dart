part of 'shop.dart';

class ZazaButton extends ConsumerWidget {
  final ValueChanged<int> onSection;
  const ZazaButton({required this.onSection, super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final s = ref.watch(shopProvider.select((s) => s.scope));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: 'زازا • اضغط للتحدث أو اضغط مطولًا للكتابة',
        child: Material(
          color: pine,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(s),
            onTap: () => openZaza(c, ref.read(shopProvider), voice: true, section: onSection),
            onLongPress: () => openZaza(c, ref.read(shopProvider), section: onSection),
            child: Ink(
              width: 54,
              height: 54,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [Color(0xff1dc892), pine],
                ),
              ),
              child: const Stack(
                alignment: Alignment.center,
                children: [
                  Icon(Icons.graphic_eq_rounded, size: 30, color: Colors.white),
                  Positioned(top: 6, right: 7, child: Icon(Icons.star_rounded, size: 11, color: Color(0xffffd67a))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openZaza(BuildContext c, Shop s, {bool voice = false, ValueChanged<int>? section}) async {
  if (!s.valid(s.generation)) return;
  final generation = s.generation;
  final destination = await showModalBottomSheet<String>(
    context: c,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: c.bgPage,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
    builder: (_) => ZazaPanel(s, generation, voice: voice, canSwitch: section != null),
  );
  if (!c.mounted || !s.valid(generation) || destination == null) return;
  final tab = const ['shop', 'store', 'orders', 'account', 'invoices'].indexOf(destination);
  if (destination == 'openShift') {
    if (!s.opened && s.ready && !s.busy) await openShift(c, s);
  } else if (destination.startsWith('sell:') || destination.startsWith('edit:')) {
    final parts = destination.split(':');
    final item = s.catalog.where((i) => i['id'] == parts[1]).firstOrNull;
    if (item == null) {
      toast(c, 'حدّث المخزون ثم اختر الصنف');
      return;
    }
    if (parts.first == 'edit') {
      if (s.own) await editStock(c, s, item: item);
    } else if (s.opened && parts[4] == s.shift['id']) {
      Navigator.push(
        c,
        MaterialPageRoute(
          builder: (_) => StorePage(
            'sale',
            productId: parts[1],
            pieces: int.parse(parts[2]),
            packs: int.parse(parts[3]),
          ),
        ),
      );
    } else {
      toast(c, 'تغيّرت الوردية، اطلب البيع من جديد');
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
  String answer = 'أهلاً بك! اسألني عن متجرك أو اطلب إضافة أصناف للسلة أو تجهيز فاتورة.', heard = '', route = '';
  bool consented = false, reviewVoice = true;
  double rate = .58;
  String voiceName = '', voiceLocale = '', listenLocale = '';
  final conversation = <Map<String, String>>[];
  int reading = 0;
  String get audioKey => 'zaza_audio_v2_${s.scope}';
  String get consentKey => 'zaza_ai_consent_v1_${s.scope}';

  Future<void> _restorePrefs() async {
    try {
      final raw = await _safe.read(key: audioKey);
      final aiConsent = await _safe.read(key: consentKey);
      if (!active) return;
      if (aiConsent == '1') consented = true;
      if (raw != null) {
        final m = obj(jsonDecode(raw));
        setState(() {
          rate = ((m['rate'] as num?)?.toDouble() ?? .58).clamp(.35, .80).toDouble();
          voiceName = m['name'] ?? '';
          voiceLocale = m['locale'] ?? '';
          listenLocale = m['listen'] ?? '';
          reviewVoice = m['review'] != false;
        });
      }
    } catch (_) {}
  }

  Future<void> _speakText(String raw, {bool preview = false}) async {
    final token = ++reading;
    try {
      await speaker.stop();
      if (!mounted || token != reading) return;
      await speaker.setLanguage(voiceLocale.isEmpty ? 'ar-SA' : voiceLocale);
      if (voiceName.isNotEmpty) {
        try {
          await speaker.setVoice({'name': voiceName, 'locale': voiceLocale});
        } catch (_) {}
      }
      await speaker.setSpeechRate(rate);
      await speaker.setPitch(1.0);
      final text = raw
          .replaceAll(RegExp(r'https?://\S+'), 'رابط')
          .replaceAll(RegExp(r'[*#_\x60]+'), '')
          .replaceAll('ر.ي', 'ريال يمني')
          .replaceAll('•', '، ')
          .replaceAll('×', ' في ')
          .replaceAll(RegExp(r'\n+'), '. ');
      if (token == reading && mounted && (preview || (active && speaking && !listening))) {
        await speaker.speak(text);
      }
    } catch (_) {
      if (active && token == reading) toast(context, 'تعذّر النطق، راجع الصوت العربي في إعدادات الجهاز.');
    }
  }

  Future<void> _audioSettings() async {
    if (!active || thinking || listening) return;
    reading++;
    final voices = <Map<String, String>>[];
    try {
      await speaker.stop();
      final available = await speaker.getVoices;
      if (available is List) {
        for (final v in available.whereType<Map>()) {
          final name = (v['name'] ?? '').toString(), locale = (v['locale'] ?? '').toString();
          if (name.isEmpty || !locale.toLowerCase().startsWith('ar') || v['network_required'].toString() == 'true') continue;
          if (!voices.any((x) => x['name'] == name && x['locale'] == locale)) voices.add({'name': name, 'locale': locale});
        }
      }
    } catch (_) {}
    if (!active) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .8),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              children: [
                heading('الصوت وفهم الكلام'),
                Text('سرعة القراءة • ${(rate * 100).round()} من 100'),
                Slider(min: .35, max: .80, divisions: 45, value: rate, onChanged: (v) => update(() => rate = v)),
                TextButton.icon(
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('تجربة الصوت'),
                  onPressed: () => _speakText('حياك الله، كيف أقدر أساعدك اليوم؟ خلينا نراجع الموضوع خطوة خطوة.', preview: true),
                ),
                heading('لهجة الاستماع'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final option in const [('', 'تلقائي'), ('ye', 'اليمن'), ('sa', 'السعودية'), ('eg', 'مصر')])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: listenLocale == option.$1,
                        onSelected: (_) => update(() => listenLocale = option.$1),
                      ),
                  ],
                ),
                const Text('عند غياب اللهجة المختارة يستخدم الجهاز لهجة عربية متاحة.'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('مراجعة النص الصوتي قبل الإرسال'),
                  subtitle: const Text('يعرض النص لتعديله إن لزم قبل التنفيذ.'),
                  value: reviewVoice,
                  onChanged: (v) => update(() => reviewVoice = v),
                ),
                heading('أصوات العربية على الجهاز'),
                ListTile(
                  title: const Text('الصوت الافتراضي'),
                  trailing: voiceName.isEmpty ? const Icon(Icons.check) : null,
                  onTap: () => update(() {
                    voiceName = '';
                    voiceLocale = '';
                  }),
                ),
                for (final v in voices)
                  ListTile(
                    title: Text(v['name']!),
                    subtitle: Text(v['locale']!),
                    trailing: voiceName == v['name'] && voiceLocale == v['locale'] ? const Icon(Icons.check) : null,
                    onTap: () => update(() {
                      voiceName = v['name']!;
                      voiceLocale = v['locale']!;
                    }),
                  ),
                action('تم', Icons.check, () => Navigator.pop(ctx)),
              ],
            ),
          ),
        ),
      ),
    );
    if (!active) return;
    reading++;
    try {
      await speaker.stop();
    } catch (_) {}
    try {
      await _safe.write(
        key: audioKey,
        value: jsonEncode({
          'rate': rate,
          'name': voiceName,
          'locale': voiceLocale,
          'listen': listenLocale,
          'review': reviewVoice,
        }),
      );
    } catch (_) {}
  }

  Future<bool> _ensureAiConsent() async {
    if (consented) return true;
    final ok = await confirm(
      context,
      'تفعيل ذكاء زازا عبر Google Gemini',
      'سيفهم زازا أسئلتك بالذكاء الاصطناعي وينفّذ أوامر المتجر والسلة داخل وصال، بدون إرسال كلمات مرور أو مفاتيح سرية. يتم حفظ موافقتك على هذا الجهاز.',
      action: 'تفعيل الذكاء',
    );
    if (!ok || !active) return false;
    consented = true;
    try {
      await _safe.write(key: consentKey, value: '1');
    } catch (_) {}
    return true;
  }

  Future<void> _askGemini(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.length > 1200 ||
        RegExp(r'AIza[0-9A-Za-z_-]{20,}|AQ\.[0-9A-Za-z_-]{10,}|كلم[ةه] (?:المرور|السر)|مفتاح API', caseSensitive: false).hasMatch(trimmed)) {
      input.text = raw;
      await say('احذف المفاتيح السرية أو كلمات المرور قبل الإرسال. لم أرسل شيئًا.', private: true);
      return;
    }

    if (!await _ensureAiConsent()) {
      await respond(raw, approved: false);
      return;
    }
    if (!active) return;

    clearRequest();
    stockOptions = [];
    focusItem = null;
    final g = s.generation;

    await ref.read(cartProvider.notifier).ready;
    if (!active || !s.valid(g)) return;
    final cart = ref.read(cartProvider);
    final ctxPayload = <String, dynamic>{
      'isOwner': s.own,
      'shiftOpen': s.opened,
      'offline': s.offline,
      'today': s.today,
      'cartCount': cart.length,
      'cartTotal': ref.read(cartTotalProvider).round(),
      'cartItems': cart.values
          .take(12)
          .map((i) => {'label': _description(i), 'qty': i.quantity})
          .toList(),
    };
    final historyPayload = <Map<String, String>>[
      for (final pair in conversation.length > 5 ? conversation.sublist(conversation.length - 5) : conversation) ...[
        {'role': 'user', 'text': pair['q']!},
        {'role': 'model', 'text': pair['a']!},
      ]
    ];

    final callable = FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
      'zazaAssist',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 34)),
    );

    try {
      var res = await callable.call({
        'owner': s.owner,
        'version': 3,
        'message': trimmed,
        'history': historyPayload,
        'context': ctxPayload,
      });
      if (!active || !s.valid(g)) return;
      var data = obj(jsonDecode(jsonEncode(res.data)));

      for (var round = 0; round < 4 && data['status'] == 'tool_calls'; round++) {
        final turnId = (data['turnId'] ?? '').toString();
        final turns = List<dynamic>.from(data['turns'] is List ? data['turns'] as List : const []);
        final calls = rows(data['calls']);
        if (turnId.isEmpty || turns.isEmpty || calls.isEmpty) break;

        final toolResponses = <Map<String, dynamic>>[];
        for (final call in calls) {
          final fnName = (call['name'] ?? '').toString();
          final fnArgs = obj(call['args']);
          final result = await executeGeminiTool(fnName, fnArgs);
          if (!active || !s.valid(g)) return;
          toolResponses.add({'name': fnName, 'result': result});
        }

        res = await callable.call({
          'owner': s.owner,
          'version': 3,
          'turnId': turnId,
          'turns': turns,
          'toolResponses': toolResponses,
          'context': ctxPayload,
        });
        if (!active || !s.valid(g)) return;
        data = obj(jsonDecode(jsonEncode(res.data)));
      }

      final reply = (data['answer'] ?? '').toString().trim();
      if (reply.isEmpty) {
        await _fallbackOrError(raw, 'لم يصل رد واضح من Gemini. أعد المحاولة.');
        return;
      }

      conversation.add({'q': trimmed, 'a': reply});
      if (conversation.length > 8) conversation.removeAt(0);
      await say(reply, link: route);
    } on FirebaseFunctionsException catch (e) {
      if (!active || !s.valid(g)) return;
      if (e.code == 'invalid-argument') {
        input.text = raw;
        await say(e.message ?? 'راجع صياغة الرسالة وأعد المحاولة.', private: true);
        return;
      }
      final fallbackMsg = const {
        'resource-exhausted': 'تم بلوغ حد الطلبات السحابية مؤقتًا.',
        'not-found': 'وظيفة المساعد الذكي (zazaAssist) غير منشورة بعد على الخادم.',
        'failed-precondition': 'تحقق من مفتاح GEMINI_API_KEY وتوفر النموذج في الخادم.',
        'deadline-exceeded': 'استغرق الرد وقتًا طويلًا. أعد المحاولة.',
        'permission-denied': 'تحقق من صلاحية حساب المتجر.',
      }[e.code] ??
          'تعذّر الاتصال بخدمة Gemini حاليًا.';
      await _fallbackOrError(raw, fallbackMsg);
    } catch (_) {
      if (!active || !s.valid(g)) return;
      await _fallbackOrError(raw, 'تعذّر الاتصال بخدمة Gemini حاليًا.');
    }
  }

  Future<void> _fallbackOrError(String raw, String cloudMessage) async {
    await respond(raw, approved: false);
    if (!active) return;
    if (answer == _scopeReply) {
      await say('$cloudMessage يمكنك استخدام الأوامر المحلية للمتجر مثل «كم إجمالي السلة؟» أو «ملخص ورديتي».', private: true);
    }
  }

  void _review(String text) {
    if (!active || text.isEmpty) return;
    setState(() {
      listening = false;
      heard = '';
      route = '';
      answer = 'راجع ما سمعته، عدّل أي كلمة ثم اضغط السهم.';
    });
    input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    focus.requestFocus();
  }

  String previousTopic = 'general';
  String lastKey = '', lastTopic = '';
  String? focusItem;
  List<String> stockOptions = [];
  String pendingQuestion = '';
  List<CartItem> choices = [];
  List<CartItem> plan = [];
  int? spendingLimit;
  Map<String, CartItem>? basedOn;
  bool preparingList = false;
  List<_Instruction> pending = [];
  final draftLines = <CartItem>[];
  Map<String, CartItem>? before, after;
  List<String> notes = [];
  List<ProductModel>? catalog;
  String requestText = '';
  Shop get s => widget.shop;
  bool get active => mounted && s.valid(widget.generation) && ModalRoute.of(context)?.isCurrent == true;
  String get languageKey => 'zaza_local_${s.scope}';

  Future<void> clearPreferences() async {
    if (!await confirm(
          context,
          'نسيان الاختيارات السابقة',
          'يحفظ زازا آخر ٣٠ اختيار عبوة على جهازك لترتيب الخيارات. لن تتغيّر السلة.',
          action: 'مسح الاختيارات',
        ) ||
        !active) return;
    try {
      await _safe.delete(key: 'zaza_choices_${s.scope}');
      if (active) await say('تم مسح تفضيلات العبوات.');
    } catch (_) {
      if (active) await say('تعذّر مسح التفضيلات.');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    receiver = this;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _restorePrefs();
        if (!active) return;
        final pref = await _safe.read(key: languageKey);
        if (!active) return;
        setState(() {
          economy = pref != 'online';
          speaking = widget.voice;
        });
      } catch (_) {
        speaking = widget.voice;
      }
      if (!active) return;
      if (widget.voice) {
        await listen();
      } else {
        focus.requestFocus();
      }
    });
  }

  void cancelVoice() {
    reading++;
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
    if (active && heard.isNotEmpty) {
      _review(heard);
      return;
    }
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
    if (input.text.trim().isNotEmpty) {
      toast(context, 'أرسل النص أو امسحه قبل التسجيل.');
      return;
    }
    reading++;
    final run = ++session;
    focus.unfocus();
    setState(() {
      listening = true;
      heard = '';
      route = '';
    });
    try {
      try {
        await speaker.stop();
      } catch (_) {}
      if (!active || run != session) return;
      final ok = await mic.initialize(
        onError: (_) => receiver?.failVoice(),
        onStatus: (status) {
          final panel = receiver;
          if (status != 'done' || panel == null || !panel.listening) return;
          final token = panel.session;
          Future<void>.delayed(const Duration(milliseconds: 1200), () {
            if (panel.mounted && token == panel.session && panel.listening) panel.failVoice();
          });
        },
      );
      if (!active || run != session) return;
      if (!ok) {
        failVoice();
        return;
      }
      final locales = (await mic.locales()).where((l) => l.localeId.startsWith('ar')).toList();
      if (!active || run != session) return;
      final lang = locales.where((l) => listenLocale.isNotEmpty && l.localeId.toLowerCase().endsWith(listenLocale)).firstOrNull ??
          locales.where((l) => l.localeId.toLowerCase().endsWith('ye')).firstOrNull ??
          locales.where((l) => l.localeId.toLowerCase().endsWith('sa')).firstOrNull ??
          locales.firstOrNull;
      if (lang == null) {
        failVoice();
        return;
      }
      await mic.listen(
        localeId: lang.localeId,
        listenFor: const Duration(seconds: 42),
        pauseFor: const Duration(seconds: 5),
        listenOptions: speech.SpeechListenOptions(onDevice: economy, cancelOnError: true, partialResults: true),
        onResult: (r) {
          if (!active || run != session || !listening) return;
          final words = r.recognizedWords.trim();
          if (words.isNotEmpty) setState(() => heard = words);
          if (!r.finalResult) return;
          if (heard.isEmpty) {
            failVoice();
            return;
          }
          session++;
          setState(() => listening = false);
          unawaited(mic.stop());
          if (reviewVoice || words.isEmpty || heard.length > 240) {
            _review(heard);
          } else {
            unawaited(submit(heard));
          }
        },
      );
      Future<void>.delayed(const Duration(seconds: 46), () {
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
    setState(() {
      answer = message;
      route = link;
    });
    if (!speaking || private) return;
    await _speakText(message);
  }

  void editRequest(String text) {
    if (!active || listening || thinking || text.isEmpty) return;
    setState(() {
      clearRequest();
      heard = '';
      route = '';
      answer = 'عدّل الأصناف والكميات ثم اضغط إرسال.';
    });
    input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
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
      reading++;
      // A missing speech engine must not disable typed commands.
      try {
        await speaker.stop();
      } catch (_) {}
      if (!active) return;

      final q = _normal(raw);
      final isInteractiveFollowup = choice != null ||
          approved ||
          (pending.isNotEmpty && choices.isNotEmpty) ||
          (plan.isNotEmpty && const {'اعتمد الاضافه', 'اضف المقترح', 'ضيف المقترح', 'اعتمد المقترح', 'الغا', 'الغ', 'لا', 'وقف', 'خلاص', 'كنسل'}.contains(q)) ||
          (stockOptions.isNotEmpty && _choiceNumber(q) != null) ||
          q == 'تراجع' ||
          q == 'رجع السله' ||
          q == 'الغ اخر تعديل';

      if (isInteractiveFollowup || s.offline) {
        await respond(raw, choice: choice, approved: approved);
        if (active && answer.isNotEmpty) {
          conversation.add({'q': raw.trim(), 'a': answer});
          if (conversation.length > 8) conversation.removeAt(0);
        }
      } else {
        await _askGemini(raw);
      }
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
    if (economy &&
        !await confirm(
          context,
          'استخدام خدمة الصوت في الجهاز؟',
          'قد ترسل خدمة النظام التسجيل إلى خوادمها لفهم العربية. يمكنك العودة لوضع التوفير في أي وقت.',
          action: 'موافق',
        )) return;
    if (!active) return;
    setState(() => economy = !economy);
    try {
      await _safe.write(key: languageKey, value: economy ? 'local' : 'online');
    } catch (_) {}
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
    final special = route.startsWith('sell:') || route.startsWith('edit:') || route == 'openShift';
    final linkName = route.startsWith('sell:')
        ? 'مراجعة في الكاشير'
        : route.startsWith('edit:')
            ? 'تعديل بيانات الصنف'
            : route == 'openShift'
                ? 'إدخال رصيد البداية'
                : pages[route]?.$1 ??
                    const {
                      'orders': 'طلباتي',
                      'shop': 'تسوّق',
                      'store': 'متجري',
                      'account': 'حسابي',
                      'cart': 'عرض السلة',
                      'invoices': 'السجل',
                    }[route];
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: keyboard),
      child: FractionallySizedBox(
        heightFactor: keyboard > 0 ? 1 : .85,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                height: 4,
                width: 36,
                decoration: BoxDecoration(color: muted.withValues(alpha: .36), borderRadius: BorderRadius.circular(4)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    const Text('zaza', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                    const SizedBox(width: 4),
                    const Icon(Icons.star_rounded, size: 14, color: gold),
                    const Spacer(),
                    IconButton(tooltip: 'الصوت واللهجة', onPressed: locked ? null : _audioSettings, icon: const Icon(Icons.tune_rounded)),
                    if (conversation.isNotEmpty)
                      IconButton(
                        tooltip: 'مسح المحادثة',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: locked
                            ? null
                            : () {
                                cancelVoice();
                                input.clear();
                                clearRequest();
                                setState(() {
                                  conversation.clear();
                                  stockOptions = [];
                                  focusItem = null;
                                  heard = '';
                                  route = '';
                                  answer = 'تم مسح الحوار. كيف أساعدك الآن؟';
                                });
                              },
                      ),
                    if (s.own)
                      IconButton(
                        tooltip: 'نسيان اختيارات العبوات',
                        onPressed: locked ? null : clearPreferences,
                        icon: const Icon(Icons.history_toggle_off_rounded),
                      ),
                    IconButton(
                      tooltip: speaking ? 'كتم الصوت' : 'نطق الإجابة',
                      icon: Icon(speaking ? Icons.volume_up_outlined : Icons.volume_off_outlined),
                      onPressed: () {
                        setState(() => speaking = !speaking);
                        if (!speaking) {
                          reading++;
                          speaker.stop();
                        } else if (answer.isNotEmpty && !locked) {
                          unawaited(_speakText(answer));
                        }
                      },
                    ),
                    IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                  children: [
                    if (keyboard == 0 && (listening || (heard.isEmpty && input.text.isEmpty && conversation.isEmpty)))
                      Center(child: _VoiceRing(on: listening)),
                    if (heard.isNotEmpty)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                          decoration: BoxDecoration(color: mint.withValues(alpha: .13), borderRadius: BorderRadius.circular(19)),
                          child: Text(heard),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: AnimatedSize(
                        alignment: Alignment.topCenter,
                        duration: MediaQuery.disableAnimationsOf(c) ? Duration.zero : const Duration(milliseconds: 160),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: c.bgCard,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: mint.withValues(alpha: .18)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.auto_awesome_rounded, size: 18, color: c.isDark ? mint : pine),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      listening
                                          ? 'أسمعك…'
                                          : thinking
                                              ? 'أفكّر…'
                                              : 'زازا',
                                      style: TextStyle(fontWeight: FontWeight.w800, color: c.isDark ? mint : pine),
                                    ),
                                  ),
                                ],
                              ),
                              if (!listening) ...[
                                const SizedBox(height: 10),
                                if (thinking)
                                  const LinearProgressIndicator(minHeight: 2)
                                else
                                  SelectableText(
                                    answer,
                                    style: TextStyle(color: c.textPrimary, fontSize: 16, fontWeight: FontWeight.w500, height: 1.65),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!locked) ...[
                      for (final (index, i) in choices.indexed)
                        tile(
                          c,
                          '${index + 1}. ${_description(i)}',
                          '${ledgerMoney(i.unitPrice)} ر.ي • ${i.unitLabel}',
                          Icons.shopping_basket_outlined,
                          tap: () => submit(_description(i), choice: i),
                        ),
                      if (plan.isNotEmpty) ...[
                        for (final i in plan)
                          tile(c, _description(i), '${i.quantity} × ${ledgerMoney(i.unitPrice)} ر.ي', Icons.local_mall_outlined),
                        action('إضافة المقترح للسلة', Icons.add_shopping_cart, () => submit('اعتماد المقترح', approved: true)),
                      ],
                      if (requestText.isNotEmpty || plan.isNotEmpty || choices.isNotEmpty)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          children: [
                            if (requestText.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => editRequest(requestText),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('تعديل الطلب'),
                              ),
                            if (plan.isNotEmpty || choices.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => submit('إلغاء'),
                                icon: const Icon(Icons.close),
                                label: const Text('إلغاء'),
                              ),
                          ],
                        ),
                      if (stockOptions.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (var n = 0; n < stockOptions.length; n++)
                              ActionChip(label: Text('${n + 1}'), onPressed: () => submit('${n + 1}')),
                          ],
                        ),
                      if (linkName != null && (special || widget.canSwitch || pages.containsKey(route) || route == 'cart'))
                        action(linkName, Icons.arrow_back_rounded, () => Navigator.pop(c, route)),
                      if (after != null)
                        TextButton.icon(
                          onPressed: () => submit('تراجع'),
                          icon: const Icon(Icons.undo),
                          label: const Text('تراجع عن آخر تعديل للسلة'),
                        ),
                      if (conversation.length > 1) ...[
                        const SizedBox(height: 8),
                        for (final pair in conversation.reversed.skip(1))
                          ExpansionTile(
                            title: Text(pair['q']!, maxLines: 1, overflow: TextOverflow.ellipsis),
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                child: SelectableText(pair['a']!),
                              ),
                            ],
                          ),
                      ],
                      if (heard.isEmpty && s.own && input.text.isEmpty)
                        TextButton.icon(
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: const Text('جرّب كتابة قائمة مشتريات'),
                          onPressed: () => editRequest('كرتونين حليب و٣ علب تونة'),
                        ),
                      if (heard.isEmpty && input.text.isEmpty)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          children: [
                            for (final q in s.own
                                ? const ['ملخص ورديتي', 'كم ربحت اليوم؟', 'إيش ناقص؟', 'كم إجمالي السلة؟', 'قيمة المخزون', 'وين طلبي؟']
                                : const ['ملخص ورديتي', 'كيف أبيع بالكاشير؟', 'إيش ناقص؟'])
                              ActionChip(label: Text(q), onPressed: () => submit(q)),
                          ],
                        ),
                    ],
                  ],
                ),
              ),
              if (keyboard == 0)
                TextButton.icon(
                  onPressed: locked ? null : toggleMode,
                  icon: Icon(economy ? Icons.data_saver_on : Icons.language, size: 17),
                  label: Text(economy ? 'توفير البيانات • صوت محلي' : 'صوت الجهاز • قد يستخدم الإنترنت'),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        focusNode: focus,
                        maxLength: 1200,
                        enabled: !locked,
                        onSubmitted: (v) => submit(v),
                        textInputAction: TextInputAction.send,
                        decoration: InputDecoration(
                          hintText: 'اسأل زازا أو اطلب إضافة للسلة…',
                          counterText: '',
                          filled: true,
                          fillColor: c.bgCard,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                          suffixIcon: IconButton(
                            tooltip: 'إرسال',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => submit(input.text),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: listening ? 'إنهاء الكلام' : 'تحدث',
                      iconSize: 28,
                      padding: const EdgeInsets.all(14),
                      style: IconButton.styleFrom(backgroundColor: listening ? Colors.red.shade700 : pine),
                      onPressed: thinking ? null : listen,
                      icon: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    if (widget.on && !MediaQuery.disableAnimationsOf(c)) {
      if (!pulse.isAnimating) pulse.repeat(reverse: true);
    } else {
      pulse.stop();
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: pulse,
        builder: (_, __) {
          final t = widget.on ? pulse.value : .15;
          return SizedBox(
            height: 146,
            child: Center(
              child: Container(
                height: 98 + t * 14,
                width: 98 + t * 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: mint.withValues(alpha: .13 + .14 * t), blurRadius: 24, spreadRadius: 5 * t)],
                  gradient: const RadialGradient(
                    center: Alignment(.38, -.52),
                    radius: .95,
                    colors: [Color(0xff6ef4ba), Color(0xff119775), Color(0xff044336)],
                  ),
                ),
                child: const Icon(Icons.graphic_eq_rounded, size: 50, color: Colors.white),
              ),
            ),
          );
        },
      ),
    );
  }
}
