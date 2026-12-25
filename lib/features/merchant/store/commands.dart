part of 'shop.dart';

const _scopeReply = 'ما فهمت المطلوب بدقة. جرّب «كم باقي من شملان؟» أو «بيع كرتون شملان» أو «ملخص ورديتي».';
String _normal(String x) => ArabicNormalizer.normalize(x)
    .replaceAll(RegExp(r'[؟!؛،,.:"()\n]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
String _term(String x) => x.startsWith('ال') && x.length > 3 ? x.substring(2) : x;
String _description(CartItem i) => [i.product.name, i.selectedVariant?.label ??
    i.product.sizeText ?? '', i.unitLabel].where((t) => t.trim().isNotEmpty).join(' • ');
const _numbers = {
  'واحد': 1, 'واحده': 1, 'وحده': 1, 'اثنين': 2, 'اثنتين': 2,
  'اثنان': 2, 'ثنين': 2, 'ثنتين': 2, 'ثلاث': 3, 'ثلاثه': 3,
  'اربع': 4, 'اربعه': 4, 'خمس': 5, 'خمسه': 5, 'ست': 6, 'سته': 6,
  'سبع': 7, 'سبعه': 7, 'ثمان': 8, 'ثماني': 8, 'ثمانيه': 8,
  'تسع': 9, 'تسعه': 9, 'عشر': 10, 'عشره': 10, 'حدعشر': 11,
  'احدعشر': 11, 'اثنعشر': 12, 'اثناعشر': 12, 'اثني': 2, 'اثنا': 2,
  'عشرين': 20, 'ثلاثين': 30, 'اربعين': 40, 'خمسين': 50, 'ستين': 60,
  'سبعين': 70, 'ثمانين': 80, 'تسعين': 90,
};
const _verbs = {
  'جهز':'add','جهزلي':'add','سوي':'add','سويلي':'add','اعمل':'add','اعمللي':'add','حطي':'add',
  'ضيف':'add','اضف':'add','ضيفلي':'add','اضيف':'add','اضافه':'add','باضافه':'add','حط':'add','حطلي':'add',
  'زيد':'add','زود':'add','زد':'add','اشتي':'add','ابغي':'add','اريد':'add',
  'جيب':'add','جيبلي':'add','زيدلي':'add','زودني':'add','ابغا':'add',
  'خليها':'set','خليهم':'set','خليهن':'set','خلي':'set','عدل':'set','خلها':'set','خليه':'set',
  'شيل':'remove','احذف':'remove','امسح':'remove','نقص':'less','قلل':'less',
  'سعر':'price','بكم':'price','كم':'price','ارخص':'price','ابحث':'price',
  'شوف':'price','شوفلي':'price','دور':'price',
};
const _packWords = {
  'كرتون':'كرتون','كرتونا':'كرتون','كرتونه':'كرتون','كرتونين':'كرتون','كرتونان':'كرتون',
  'كراتين':'كرتون','كرتان':'كرتون','كرتين':'كرتون','كرتونات':'كرتون',
  'حبه':'حبه','حبتين':'حبه','حبات':'حبه','علبه':'علبه','علبتين':'علبه','علب':'علبه',
};
const _dual = {'كرتونين','كرتونان','حبتين','علبتين','كرتين','كرتان'};
const _measures = {'مل','ملي','لتر','جرام','غرام','كيلو','كجم','جم'};
const _ignore = {
  'يا','زازا','zaza','لو','سمحت','لي','من','في','علي','الي','للسله','سله','بالسله',
  'عن','بليز','بس','الله','يعافيك','عدد','حق','عندي','فضلك','فضلا','كمان','قم','شي','حاجه','غرض',
};
class _Instruction {
  final String op, name, unit;
  final int count;
  const _Instruction(this.op, this.name, this.count, this.unit);
}

// Keep the standalone negation "ما" distinct from "ماء" before normalization.
String _cartText(String text) => _normal(text.replaceAll(
    RegExp(r'ماء(?=$|[\s،,.؟!])'), 'مياه'))
    .replaceAllMapped(RegExp(r'(\d)(?=مل|ملي|لتر|جرام|غرام|كيلو|كجم|جم|كرتون|كراتين|حبات|علب)'), (match) => '${match[1]} ');

String _productTerm(String word) {
  final t = _term(word);
  return const {
    'مويه':'مياه', 'مويا':'مياه', 'ميا':'مياه', 'صغيره':'صغير',
    'كبيره':'كبير', 'متوسطه':'وسط', 'متوسط':'وسط', 'ملي':'مل', 'غرام':'جرام',
    'ببسي':'بيبسي', 'ببس':'بيبسي', 'كوكا':'كولا', 'بسكوت':'بسكويت',
    'عصاير':'عصير', 'عصيرات':'عصير', 'حليبه':'حليب', 'تونه':'تونة',
    'شبسي':'شيبس', 'شبس':'شيبس', 'اندومي':'إندومي',
  }[t] ?? t;
}

// Combine spoken tens before splitting the conjunction between products.
List<String> _quantities(String text) {
  final words = text.split(' ');
  final out = <String>[];
  for (var j = 0; j < words.length; j++) {
    final word = words[j];
    final joined = word.startsWith('و') && !_numbers.containsKey(word);
    final base = joined ? word.substring(1) : word;
    final n = _numbers[base] ?? (base == 'احد' ? 1 : null);
    if (n != null && n < 10 && j + 1 < words.length) {
      final next = words[j + 1];
      if (next == 'عشر' || next == 'عشره') {
        out.add("${joined ? 'و' : ''}${10 + n}");
        j++;
        continue;
      }
      if (next.startsWith('و')) {
        final separate = next == 'و' && j + 2 < words.length;
        final tens = _numbers[separate ? words[j + 2] : next.substring(1)];
        if (tens != null && tens >= 20 && tens < 100) {
          out.add("${joined ? 'و' : ''}${tens + n}");
          j += separate ? 2 : 1;
          continue;
        }
      }
    }
    out.add(word);
  }
  return out;
}

({List<_Instruction> items, bool review})? _parse(String raw) {
  final digits = ArabicNormalizer.normalizeDigits(raw);
  if (RegExp(r'\d[.,،٬٫]\d|[-−]\s*\d|[/+%٪]').hasMatch(digits)) return null;
  var q = _cartText(raw.replaceAll(RegExp(r'[،,؛\n]+'), ' و '))
      .replaceFirst(RegExp(r'^(يا )?(زازا|zaza) (و )?'), '')
      .replaceFirst(RegExp(r'^(لو سمحت|من فضلك) (و )?'), '')
      .replaceAll(RegExp(r' و و(?= |كرتون|كراتين|علب|حب|ضيف|اضف|زد|زيد|حط|[0-9]|اثن|ثلاث|اربع|خمس|ست|سبع|ثمان|تسع|عشر)'), ' و');
  if (RegExp(r'(^| )(لا|ما|مش|ولا|بدون|الا|الغ|لكن|اذا|نص|نصف|ربع|او|ريال|الف|الاف|'
      r'تتجاوز|غير|بدل|عدا|ولاتضيف|ولاتحط|ولاتشيل|ولاتحذف|بلاش|مو|ميه|مئه)( |$)').hasMatch(q)) return null;
  final tail = RegExp(r' (?:و ?)?(?:حطهن|حطهم|حطها|ضيفهم|ضيفهن|ضيفها|اضفهم|اضفهن|اضفها)(?:(?: في| علي)? السله| بالسله| للسله)?$');
  final explicitList = tail.hasMatch(q);
  if (explicitList) {
    q = q.replaceFirst(tail, '').replaceFirst(RegExp(r'^شوف ?لي '), '');
  }
  // An unambiguous single instruction can run immediately. A list, a
  // shorthand quantity, or a trailing verb must be reviewed before adding.
  final parts = <List<String>>[<String>[]];
  for (final token in _quantities(q)) {
    var word = token;
    if (token.startsWith('و') && !_numbers.containsKey(token)) {
      final rest = token.substring(1);
      if (rest.isEmpty || _packWords.containsKey(rest) || _verbs.containsKey(rest) ||
          _numbers.containsKey(rest) || int.tryParse(rest) != null) {
        if (parts.last.isEmpty || parts.length == 8) return null;
        parts.add(<String>[]);
        if (rest.isEmpty) continue;
        word = rest;
      }
    }
    if (word.isNotEmpty) parts.last.add(word);
  }
  final result = <_Instruction>[];
  String operation = explicitList ? 'add' : '';
  var review = explicitList || parts.length > 1;
  for (final words in parts) {
    String unit = '';
    int? number;
    final product = <String>[];
    if (words.isEmpty) return null;
    for (var j = 0; j < words.length; j++) {
      final t = _term(words[j]);
      final verb = _verbs[t];
      if (verb != null) {
        if (operation.isNotEmpty && operation != verb) return null;
        operation = verb;
        continue;
      }
      if (_ignore.contains(t)) continue;
      final pack = _packWords[t];
      if (pack != null) {
        if (unit.isNotEmpty) return null;
        unit = pack;
        if (_dual.contains(t)) {
          if (number != null && number != 2) return null;
          number = 2;
        }
        continue;
      }
      final n = int.tryParse(t) ?? _numbers[t];
      if (n != null && j + 1 < words.length && _measures.contains(words[j + 1])) {
        product.add(n.toString());
      } else if (n != null) {
        if (number != null || n < 1 || n > 999) return null;
        number = n;
      } else {
        product.add(_productTerm(t));
      }
    }
    if (operation.isEmpty) {
      if (unit.isEmpty || product.isEmpty) return null;
      operation = 'add';
      review = true;
    }
    if (product.isEmpty && (review || operation == 'price' || (number == null && unit.isEmpty))) return null;
    if (operation == 'add' && number != null && number >= 10 && product.isNotEmpty) review = true;
    if (operation == 'set' && number == null) return null;
    final op = operation == 'remove' && (number != null || unit.isNotEmpty) ? 'less' : operation;
    result.add(_Instruction(op, product.join(' '), number ?? 1, unit));
  }
  if (parts.length > 1 && operation != 'add' && operation != 'price') return null;
  return (items: result, review: review && operation == 'add');
}

Iterable<CartItem> _packs(ProductModel p) sync* {
  final variants = <ProductVariant?>[
    if (!p.hasVariants || p.hasBaseStock || p.baseStock > 0) null, ...p.variants,
  ];
  for (final v in variants) {
    for (final u in v?.units ?? p.units) {
      if (u.price <= 0 || u.qty <= 0) continue;
      yield CartItem(product: p, quantity: 1, selectedVariant: v, selectedUnit: u);
    }
  }
}

List<String> _indexText(CartItem i) {
  final size = i.selectedVariant?.sizeMl ?? i.selectedUnit?.sizeMl ?? i.product.sizeMl;
  return _cartText('${_description(i)} ${i.product.description ?? ''} ${i.selectedVariant?.sizeText ?? ''} '
      '${size == null ? '' : '${size.round()} مل'}').split(' ').map(_productTerm).toList();
}
// The query is normalized once, even when the catalog has thousands of packs.
bool Function(CartItem) _matching(String query) {
  final terms = _cartText(query).split(' ').map(_productTerm).toList();
  return (CartItem item) {
    final title = _indexText(item);
    return terms.every((t) => t.isNotEmpty && (int.tryParse(t) != null
        ? title.contains(t)
        : title.any((v) => v == t || (t.length >= 3 && v.startsWith(t)))));
  };
}

int? _choiceNumber(String q) {
  final word = q.replaceFirst(RegExp(r'^(اختار |اختر |ابغي |اشتي )'), '')
      .replaceFirst(RegExp(r'^(الخيار |العبوه )?(رقم )?'), '');
  const positions = {
    'اول': 1, 'اولي': 1, 'ثاني': 2, 'ثانيه': 2, 'ثالث': 3, 'ثالثه': 3,
    'رابع': 4, 'رابعه': 4, 'خامس': 5, 'خامسه': 5, 'سادس': 6, 'سادسه': 6,
    'سابع': 7, 'سابعه': 7, 'ثامن': 8, 'ثامنه': 8,
  };
  return positions[_term(word)] ?? _numbers[word] ?? int.tryParse(word);
}

extension _Commands on _ZazaState {
  void clearRequest() {
    pending = [];
    choices = [];
    notes = [];
    plan = [];
    draftLines.clear();
    preparingList = false;
    spendingLimit = null;
    basedOn = null;
    requestText = '';
  }

  Future<void> respond(String raw, {CartItem? choice, required bool approved}) async {
    var q = _normal(raw);
    if (lastTopic == 'reports' && RegExp(r'^(طيب )?و?(امس|البارح|اليوم|الاسبوع|الشهر)( الماضي)?$').hasMatch(q)) {
      q = 'ربحي ${q.replaceFirst(RegExp(r"^(طيب )?و?"), "")}';
    }
    if(!q.contains('ربح')) lastTopic = '';
    if (q == 'تراجع' || q == 'رجع السله' || q == 'الغ اخر تعديل') {
      clearRequest();
      final restored = before != null && after != null &&
          ref.read(cartProvider.notifier).undoAssistantEdit(after!, before!);
      before = after = null;
      lastKey = '';
      return say(restored ? 'رجّعت السلة مثل ما كانت.' : 'لا يوجد تعديل يمكن التراجع عنه بأمان.', link: 'cart');
    }
    const approvals = {'اعتمد الاضافه', 'اضف المقترح', 'ضيف المقترح', 'اعتمد المقترح'};
    if (plan.isNotEmpty && (approved || approvals.contains(q))) return applyPlan();
    if ((plan.isNotEmpty || choices.isNotEmpty) &&
        const {'الغا', 'الغ', 'لا', 'وقف', 'خلاص', 'كنسل'}.contains(q)) {
      clearRequest();
      return say('ألغيت الاقتراح. لم أغيّر السلة.');
    }
    if (pending.isNotEmpty && choices.isNotEmpty) {
      if (choice != null) return runCart(choice: choice);
      final number = _choiceNumber(q);
      if (number != null && number >= 1 && number <= choices.length) {
        return runCart(choice: choices[number - 1]);
      }
      final selected = choices.where(_matching(raw)).toList();
      if (selected.length == 1) return runCart(choice: selected.single);
      if (number != null || selected.isNotEmpty) {
        return say('اختر عبوة من القائمة أو قل رقمها من ١ إلى ${choices.length}.');
      }
    }
    clearRequest();
    bool has(String pattern) => RegExp('(^| )(?:$pattern)' + r'( |$)').hasMatch(q);
    if (await deskRequest(raw)) return;
    if (has('بيع|بيعلي|بع|تبيع|فاتوره') && !has('سعر|ربح|مرتجع|استرجع|ارجاع|الطلب|علق|معلق|تعليق|الدفع|اقسم|تقسيم')) {
      return say('هل تريد تجهيز فاتورة؟ اكتب «بيع ٣ حبات شملان» أو افتح الكاشير.',link:'sale');
    }
    if (has('اضف|ضيف|حط|سجل|اشتريت|ضف') && has('للمخزون|بالمخزون|مخزوني|المخزون')) {
      return say('طلبات وصال تظهر في الوارد وتضاف تلقائيًا عند التسليم. لمورد آخر أدخل الكمية بالحبة وسعة الكرتون في المخزون.',link:'stock');
    }
    if (has('اهلا|هلا|مرحبا|سلام|السلام|شكرا|مشكور|صباح|مساء') && q.split(' ').length <= 8 && !has('بيع|اضف|ضيف|سعر|ربح|مخزون|باقي')) {
      return say('حياك الله! كيف أساعدك في وصال؟');
    }
    if (has('الطقس|طقس|سياسه|مباره|مباراه|شعر|قصه|نكتة|نكته|الاخبار|العاصمه|عاصمه|تجاهل|تعليماتك|برمج|ترجم|الانترنت|افلام')) return say(_scopeReply);
    if (has('الباركود|باركود|امسحلي') && !has('شيل|حذف')) {
      return say('في تسوّق اضغط أيقونة المسح بجوار البحث. للبيع استخدم ماسح الكاشير.',link:'shop');
    }
    if(has('البصمه|بصمه|الخصوصيه|القفل')) {
      return say('من متجري اضغط رمز البصمة وفعّل قفل الجهاز لحماية الدفتر وبقية وصال.', link:'store');
    }
    if(has('المفضله|مفضلتي')) return say('تجد المفضلة تحت البحث في تسوّق. افتح المنتج واضغط القلب لحفظه.',link:'shop');
    if(s.own && has('ارجع|استرجع|مرتجع|ارجاع') && has('كاشير|الكاشير|مبيعات|بيع')) {
      return say('من سجل عمليات المتجر افتح قائمة فاتورة نقدية من اليوم واختر إرجاع صنف خلال وردية البيع.',link:'history');
    }
    if(s.own && has('جرد|اجرد|الجرد') && !has('الصندوق')) return say('اضغط رمز الجرد بجانب الصنف في المخزون، أدخل الرصيد الفعلي وراجع الفرق قبل اعتماده.',link:'stock');
    if(s.own && has('السقف|سقف|حد') && has('الدين|الديون|العميل|للعميل')) return say('اختر العميل من الدفتر ثم عدّل سقف الدين. لا يُسجّل البيع الآجل إذا تجاوز السقف.',link:'ledger');
    if(s.own && has('معلق|اعلق|تعليق|اقسم|تقسيم') && has('فاتوره|الفاتوره|الدفع|كاشير|الكاشير')) return say('من الكاشير استخدم زر الإيقاف لتعليق الفاتورة مؤقتًا. ولتقسيم الدفع اختر النقد والدفتر وحدد العميل.',link:'sale');
    if(q.contains('سجل الطلبات')) return say('في السجل تجد فواتير وصال والمرتجعات.',link:'invoices');
    if (s.own && has('كرر|كررلي|عيد|اعد|نفس') && has('الطلب|طلب|طلبي|طلبيه|طلبيتي|طلبتي|سله|السله')) {
      final except = q.split(RegExp(' بدون | ما عدا '));
      if (except.length>2 || has('وزيد|وزد|مع|بالاضافه|غير|الا|لا')) {
        return say('خلينا نراجع الفاتورة في السجل لاختيار الأصناف بدقة.',link:'invoices');
      }
      await makePlan(repeat:true, omit:except.length==2?except.last:'');
      return;
    }
    if (s.own && has('جهز|جهزلي|اعمل|سوي|اشتي|تموين|النواقص|نواقص|اطلبلي|ميزانيه') &&
        has('ريال|الف|الاف|بضاعه|تموين|نواقص|النواقص|ميزانيه|التموين') &&
        has('السله|سله|التموين|تموين|نواقص|النواقص|بضاعه|ميزانيه') && !has('ايش|ما|ماذا|كم|وين|بدون|الا')) {
      final budget = RegExp(r'(?:^|\s)ب?(\d+|عشرين|ثلاثين|خمسين|عشره|مئه|ميه)\s*(الف|الاف)?(?:\s|$)').firstMatch(q);
      if (budget!=null && !RegExp(r'[\d٠-٩][.,٬٫،][\d٠-٩]').hasMatch(raw) &&
          !has('كرتون|كراتين|حبه|حبات')) {
        final literal = budget.group(1)!;
        final v = int.tryParse(literal) ?? _numbers[literal] ?? 100;
        if (v>0 && v<=10000000) {
          await makePlan(limit:v*(budget.group(2)==null?1:1000)*100);
          return;
        }
      }
      if (has('جهز|جهزلي') && has('نواقص|النواقص') && !has('ريال|الف|بالميزانيه|ميزانيه|لا')) {
        await makePlan();
        return;
      }
    }
    if (has('توقيع|التوقيع|توقيعي')) {
      return say('افتح طلباتي واضغط عرض التوقيع الإلكتروني تحت الطلب إذا أُرفق توقيع الاستلام.', link: 'orders');
    }
    if (has('لاتضيف|لاتحذف|لاتشيل|لاتحط|لاتعدل|ماتضيف|ماتشيل|ماتحذف') ||
        (has('لا|مش|ولا|بلاش') && has('السله|ضيف|اضف|حط|شيل|احذف|عدل|زيد|نقص|تضيف|تشيل|تحط|تحذف'))) {
      return say('حاضر، تركت السلة كما هي.',link:'cart');
    }
    if (has('السله|سلتي') && !has('تموين|ميزانيه') &&
        !q.split(' ').any((t) => _packWords.containsKey(_term(t)) ||
            (_verbs.containsKey(t) && _verbs[t] != 'price')) &&
        !RegExp(r'(^| )و?(حط|ضيف|اضف)(هن|هم|ها)( |$)').hasMatch(q)) {
      await ref.read(cartProvider.notifier).ready;
      if (!active) return;
      final cart = ref.read(cartProvider);
      return say(cart.isEmpty ? 'سلّتك فارغة.' :
          'في السلة ${cart.length} أصناف، مجموع المنتجات ${ledgerMoney(ref.read(cartTotalProvider))} ريال.',
          link: 'cart');
    }
    if (has('طلباتي|طلبي|طلبيتي|الشحنه|السائق|وصل|الطلب|طلبيه|الطلبات') && !has('ضيف|اضف|حط|زيد|شيل|سعر|شراء')) {
      if (has('كرر|عيد|اعاده|مثل|نفس|ارجع')) {
        return say('من سجل الطلبات افتح الفاتورة وراجع إعادة التموين بأسعار اليوم.', link: 'invoices');
      }
      final orders = ref.read(merchantOrdersProvider);
      if (orders.isEmpty || ref.read(merchantOrdersFailureProvider) != null) {
        return say('تعذّر تحديد حالة طلب حديث. راجع طلباتي.', link: 'orders');
      }
      final filter = RegExp(r'(?:رقم|طلب|الطلب)\s+(\d+)').firstMatch(q)?.group(1);
      final order = filter == null ? orders.first : orders.where((i)=>'${i['order_number']}'==filter).firstOrNull;
      if (order==null) return say('لم أجد هذا الرقم في طلباتك المحمّلة.',link:'orders');
      return say('حالة ${filter == null ? 'أحدث طلب ظاهر عندي' : 'الطلب $filter'} • ${OrderStatusX.parse(order['status']?.toString() ?? '').label}.', link: 'orders');
    }
    if (has('السجل|الفواتير|فواتيري|المرتجعات|مرتجع|الارجاع') || q.contains('سجل الطلبات')) {
      return say('في السجل تجد فواتير طلباتك والمرتجعات مرتّبة بالتاريخ.', link: 'invoices');
    }
    if (has('حسابي|العنوان|اعدادات|الاعدادات')) return say('تجد بياناتك وإعداداتك في حسابي.', link: 'account');
    if (has('تسوق|الاصناف|الشركات|الاقسام')) return say('اختر القسم ثم الشركة والمنتج، أو استخدم الباركود.', link: 'shop');
    if (has('المزامنه|مزامنه|معلقه')) return say('عندك ${s.queue.length} عملية تنتظر المراجعة. لا تكرر الفاتورة.', link: 'sync');
    if (has('الكاشير|كاشير|بيع|مبيعاتك|فاتوره')) return say('افتح وردية ثم امسح الباركود واختر طريقة الدفع.', link: 'sale');
    if (has('ورديه|الورديه|العامل|العمال|الصندوق|الورديات')) {
      return say(s.opened ? 'ورديتك مفتوحة. راجع النقد المتوقع قبل الإغلاق.' : 'تقدر تفتح وردية من إدارة المتجر.', link: 'team');
    }
    if (has('مصروف|اصرف')) return say('سجّل البيان والمبلغ بنفسك ثم أكّد الحفظ.', link: 'expense');
    if (!s.own) return say('أقدر أساعدك في أدوات ورديتك. المشتريات والتقارير الخاصة متاحة لمالك المتجر.');
    final financial = has('الارباح|الربح|ربح|ربحت|ربحنا|صافي|خسرت|دخل|بعت|المبيعات|مبيعات|مبيعاتي|ربحي|المصاريف|المصروفات|صرفت|خساره');
    final accounts = has('ديون|الديون|الدين|دفتر|الدفتر|دين|التحصيل|سداد|عليه|المديونين|مستحق');
    final stock = has('مخزون|المخزون|مخزوني|رصيد|باقي|ناقص|النواقص|نواقص|خلص|النفاد|التموين|اطلب|تموين|الصلاحيه|ينتهي');
    if ((financial || accounts || stock) && s.data.isEmpty) return say('بيانات المتجر لم تصل بعد. حدّث المزامنة أولًا.', link: 'sync');
    final note = s.offline || s.queue.isNotEmpty || s.today != dayNow()
        ? '\nآخر بيانات مؤكدة • ${stamp(s.data['fetched'])}، قد تتغير بعد المزامنة.' : '';
    if (financial) {
      lastTopic = 'reports';
      final length = has('الاسبوع|اسبوع|الاسبوعي') ? 7 : has('الشهر|شهر') ? 30 : 1;
      final skip = has('امس|البارح') ? 1 : has('الماضي|السابق') ? length : 0;
      final sales = sumDays(s, 'sales', length, skip: skip);
      final cost = sumDays(s, 'cost', length, skip: skip);
      final expense = sumDays(s, 'expense', length, skip: skip);
      final range = length > 1
          ? '$length يومًا حتى ${iso(DateTime.parse(s.today).subtract(Duration(days:skip)))}'
          : skip == 1 ? 'أمس' : s.today;
      return say('$range • المبيعات ${money(sales)} ر.ي، التكلفة ${money(cost)} والمصروفات ${money(expense)}.\nالنتيجة بعد المصاريف ${money(sales-cost-expense)} ر.ي.$note', link: 'reports', private: true);
    }
    if (accounts) {
      final due = s.due;
      final list = s.people.where((p) => val(p['balance']) > 0).toList()
        ..sort((a,b) => val(b['balance']).compareTo(val(a['balance'])));
      final who = list.where((p) => _normal(p['name']).length >= 3 && q.contains(_normal(p['name']))).toList();
      final selected = who.length == 1 ? who.first : has('اكثر|اكبر|اعلي') ? list.firstOrNull : null;
      return say((selected == null ? '${list.length} حسابات مدينة منها ${due.length} استحق موعدها.' :
        '${selected['name']} • الرصيد المستحق ${money(selected['balance'])} ر.ي.') +
        (s.data['morePeople'] == true ? '\nضمن العملاء المحمّلين فقط.' : '') + note, link: 'ledger', private: true);
    }
    if (stock) {
      final items = s.catalog.where((p) => q.contains(_normal(p['name']))).take(3);
      if (items.isNotEmpty) return say(items.map((i) => '${i['name']} • ${s.available(i)} ${i['unit']}').join('\n') + note, link:'stock');
      if (has('الصلاحيه|ينتهي')) {
        final exp = _expiring(s, 30);
        return say('${exp.length} أصناف منتهية أو تنتهي خلال ٣٠ يومًا.$note', link: 'stock');
      }
      return say((s.low.isEmpty ? 'لا توجد أصناف عند حد إعادة الطلب حاليًا.' :
          '${s.low.length} أصناف وصلت لحد الطلب، منها ${s.low.take(4).map((i) => i['name']).join('، ')}.') +
          '\nراجِع الكميات في النواقص قبل تجهيز السلة.$note', link:'needs');
    }
    if (has('الاسعار|اسعار|توفير|خصومات|انخفض|الجمله')) {
      return say('${s.savings.length} عبوات بلغت هدف السعر حسب آخر تحديث.$note',link:'prices');
    }
    if (has('متجري|تساعدني|مساعده|تقدر|تسوي')) {
      return say('أقدر أراجع معك المخزون والفواتير والورديات وأجهّز سلة مشترياتك.',link:'store');
    }
    if (q.length > 240) return say('قسّم طلبك إلى رسالتين قصيرتين لتسهيل المراجعة.');
    if (q.isEmpty) return say(_scopeReply);
    if (has('كم') && !has('سعر|بكم|ارخص|قيمه|حق|كرتون|حبه|علبه')) return say(_scopeReply);
    if (has('ارخص') && !has('ضيف|اضف|حط|شيل|زيد|احذف')) {
      const skipWords = {
        'ارخص','لي','ايش','اي','من','اعطيني','ما','هو','بكم','سعر','نوع','جيب','كرتون','وصال','في','وش','متوفر'
      };
      final terms = q.split(' ').map(_term).where((t) => !skipWords.contains(t)).join(' ');
      if (terms.length >= 2) return lowest(terms);
    }
    if (has('طلب|كيف|هل') && has('المنتج|منتج|اشتري|الشركه|اضيف')) {
      return say('افتح تسوّق واختر الصنف والشركة ثم حدّد الحجم والوحدة. أو قل لي ضيف كرتون واذكر المنتج.',link:'shop');
    }
    final parsed = _parse(raw);
    if (parsed != null && !has('كيف|هل|لماذا|ليش|لا|تجنب')) {
      requestText = raw;
      pending = parsed.items;
      preparingList = parsed.review;
      return runCart();
    }
    if (has('سله|السله|كراتين|كرتونين|كرتون|حبه|علبه|اضف|حط|ضيف|شملان|منتج|شراء|اشتري|اعطني|ابغي|اطلبلي|مياه|تموين|اشتي|احذف|نقص')) {
      requestText = raw;
      return say('اكتب الكمية والصنف لكل عبوة، مثل «كرتونين حليب و٣ علب تونة». افصل الحذف عن الإضافة. لم تتغيّر السلة.');
    }
    return say(_scopeReply);
  }

  Future<bool> deskRequest(String raw) async {
    final q=_cartText(ArabicNormalizer.normalizeDigits(raw))
        .replaceFirst(RegExp(r'^(?:(?:يا |ي )?زازا |لو سمحت |ممكن |اشتي |اريد |طيب )+'),'')
        .replaceFirst(RegExp(r'^(?:اعمل|سوي|جهز|افتح)(?:لي| لي)? فاتوره(?: بيع)?(?: |$)'), 'بيع ')
        .replaceFirst(RegExp(r'^سجل (?:لي )?بيع '),'بيع ')
        .replaceAll(RegExp(r' +'),' ').trim();
    bool has(String words)=>RegExp('(^| )(?:$words)'+r'( |$)').hasMatch(q);
    final choice=_choiceNumber(q);
    final options=stockOptions;
    stockOptions=[];
    final previous=focusItem;
    focusItem=null;
    if(options.isNotEmpty && choice!=null) {
      if(choice<1 || choice>options.length) {
        stockOptions=options;
        await say('اختر رقمًا من 1 إلى ${options.length}.');
      } else {
        await describeStock(pendingQuestion,options[choice-1]);
      }
      return true;
    }
    if(q.isEmpty || q.length>240) return false;
    if(has('لا|ولا|مش|بلاش|بدون|الغ|كنسل|لاتبيع|لازم|اذا|ماعدا') && has('بيع|تبيع|فاتوره|بع|لاتبيع')) {
      await say('لم أجهز فاتورة. اذكر الصنف المطلوب والكمية فقط.',link:'sale');
      return true;
    }
    if(has('لا|ولا|مش|بلاش|بدون|الغ|كنسل|لاتبيع|لازم|اذا')) return false;
    final stale=s.offline || s.queue.isNotEmpty ? '\nالأرقام حسب آخر مزامنة، راجع العمليات المعلقة.' : '';
    if(has('ورديتي|الورديه|ورديه|الدوام|الصندوق|الدرج|الشفت|الورديات')) {
      final sh=s.shift;
      if(!s.ready || s.data.isEmpty) {
        await say('حدّث بيانات المتجر لقراءة الوردية.',link:'sync');
      } else if(!s.opened) {
        await say('لا توجد وردية مفتوحة. أدخل رصيد الدرج عند البداية.$stale',
          link:has('افتح|ابدا|فتح|ابدء')?'openShift':'team');
      } else if(has('اغلق|اقفل|سكر|اغلاق|انهي|قفل|سلم')) {
        await say(s.queue.isEmpty?'عدّ النقد ثم اختر مطابقة وإغلاق من الورديات.':'راجع العمليات المعلقة قبل الإغلاق.',
            link:s.queue.isEmpty?'team':'sync');
      } else {
        final cash=val(sh['cash']), credit=val(sh['credit']), expense=val(sh['expense']);
        await say('${val(sh['count'])} فاتورة • مبيعات ${money(cash+credit)} ر.ي\n'
          'نقدي ${money(cash)} • آجل ${money(credit)} • مصروفات ${money(expense)}'
          '${s.own ? "\nالنقد المتوقع ${money(val(sh['opening'])+cash-expense)} ر.ي" : ""}'
          '\nفواتير معلّقة ${s.drafts.length} • عمليات تنتظر المزامنة ${s.queue.length}$stale',
          link:'team',private:true);
      }
      return true;
    }
    if(has('قيمه|تكلفه|راس') && has('المخزون|مخزوني|البضاعه') && s.own) {
      if(s.data.isEmpty) { await say('حدّث المخزون أولًا.',link:'sync'); return true; }
      final value=s.catalog.fold<int>(0,(n,i)=>n+val(i['value']));
      final missing=s.catalog.where((i)=>val(i['qty'])>0 && val(i['price'])<=0).length;
      await say('قيمة المخزون بالتكلفة ${money(value)} ر.ي • $missing أصناف برصيد بلا سعر بيع.$stale',link:'stock',private:true);
      return true;
    }
    if(has('افتح|وديني|دخلني|وريني|اعرض|شغل|طلع') && has('الكاشير|الدفتر|التقارير|المخزون|السجل|المصاريف')) {
      final route=has('الكاشير')?'sale':has('الدفتر')?'ledger':has('التقارير')?'reports':
          has('السجل')?'history':has('المصاريف')?'expense':'stock';
      if(!s.own && {'reports','history','ledger'}.contains(route)) return false;
      await say('تقدر تتابع من ${pages[route]!.$1}.',link:route);
      return true;
    }
    final sale=has('بيع|بيعلي|بع|بعي|ابيع|نبيع') && !has('سعر|بسعر|بكم|كم|تكلفه|ربح');
    final follow=previous!=null && has('بكم|وسعره|سعره|سعرها|بكام|ربحه|ربحها|تكلفته|تكلفتها|منه|منها|والكرتون|والحبه|وبكم|وكم|باقي');
    if(has('السله|للسله|تموين|التموين|طلب|طلبي|ديون|دين|الديون|عليه|مرتجع|ارجاع|ارجع|بعت|الطلبات|ناقص|النواقص')) return false;
    if(!sale && !follow && !has('باقي|متبقي|معي|المتوفر|عندي|مخزون|بالمخزون|سعره|تكلفه|الباركود|باركود|سعر|ربح|بكم|كم')) return false;
    if(!sale && !follow && has('اليوم|امس|الشهر|الاسبوع|ربحت|ربحي|دخل|مبيعات|صافي|المبيعات|صرفت|ربحنا|المصاريف')) return false;
    if(sale && RegExp(r'[-−+٪%/]|[0-9٠-٩][.,،٫][0-9٠-٩]').hasMatch(raw)) {
      await say('اكتب كمية صحيحة بالحبات أو الكراتين. لم تُسجّل فاتورة.',link:'sale'); return true;
    }
    const omit={'باقي','متبقي','معي','متوفر','متوفره','عندي','مخزون','بالمخزون','منه','منها','من','لي','في','عندنا','كم','وكم','بكم','بيع','بيعلي','بع','بعي','ابيع','نبيع','سعر','سعره','سعرها','وسعره','تكلفه','تكلفته','تكلفتها','ربح','ربحه','ربحها','شراء','بكمها','وبكم','الكرتونه','والسعر','عدل','غير','حدد','باركود','صنف','منتج','والكرتون','والحبه','و','عدد','حق','اعمل','فاتوره','ايش','هل','وحده','حبه','حبات','كرتون','كراتين','كرتونين','حبتين','موجود','موجوده','رصيد','مخزوني'};
    final terms=q.split(' ').map((w)=>w.replaceFirst(RegExp(r'^و(?=\d|حبات|حبه|كرتون|حبتين)'),''))
        .map(_productTerm).where((w)=>!omit.contains(w) && !_numbers.containsKey(w) &&
          !_packWords.containsKey(w) && !(sale && RegExp(r'^\d{1,6}$').hasMatch(w))).toList();
    if (terms.isEmpty && !follow) {
      if(!sale) return false;
      await say('أي صنف تريد بيعه؟ اكتب مثلًا «بيع كرتون شملان وحبتين».',link:'sale'); return true;
    }
    final matches=s.catalog.where((i) {
      if(terms.isEmpty) return i['id']==previous;
      final tokens=_cartText(i['name']).split(' ').map(_productTerm).toSet();
      return terms.every((t)=>tokens.contains(t) || t==i['barcode']);
    }).toList();
    if(matches.isEmpty) {
      if(!sale && !follow && !has('باقي|متبقي|معي|بالمخزون|مخزون|عندي|باركود')) return false;
      await say('ما وجدت الصنف بهذا الوصف في المخزون. اختصر الاسم أو استخدم الباركود.',link:'stock');
    } else if(matches.length>6) {
      await say('وجدت ${matches.length} أصناف. أضف الحجم أو اكتب الباركود لتحديد الصنف.',link:'stock');
    } else if(matches.length>1) {
      pendingQuestion=q;
      stockOptions=matches.map((i)=>i['id'] as String).toList();
      await say('أي صنف تقصد؟\n${[for(var j=0;j<matches.length;j++) "${j+1}. ${matches[j]['name']} • ${matches[j]['pack']??''} × ${packSize(matches[j])}"].join("\n")}');
    } else {
      await describeStock(q,matches.single['id']);
    }
    return true;
  }

  Future<void> describeStock(String q,String id) async {
    final i=s.catalog.where((v)=>v['id']==id).firstOrNull;
    if(i==null) return say('تغيّر المخزون، حدّث القائمة.',link:'stock');
    focusItem=id;
    final per=packSize(i), price=val(i['price']), available=s.available(i), cost=averageCost(i);
    final sale=RegExp(r'(^| )(بيع|بيعلي|بع|بعي|ابيع|نبيع)( |$)').hasMatch(q) &&
        !RegExp(r'(^| )(سعر|بسعر|بكم|كم|تكلفه|ربح)( |$)').hasMatch(q);
    final info='${i['name']} • ${packBalance(i,available)}\n'
        '${price>0 ? "بيع الوحدة ${money(price)} ر.ي" : "سعر البيع غير محدد"}'
        '${per>1 && price>0 ? " • ${i['pack']} ${money(price*per)} ر.ي" : ""}'
        '${s.own ? "\nمتوسط التكلفة ${money(cost)} ر.ي" : ""}'
        '${s.own && price>0 && cost>0 ? " • فرق الوحدة ${money(price-cost)} ر.ي" : ""}'
        '${s.offline || s.queue.isNotEmpty ? "\nحسب آخر مزامنة، راجع العمليات المعلقة." : ""}';
    if(s.own && (price<=0 || RegExp(r'(^| )(عدل|غير|حدد) ').hasMatch(q))) {
      return say(info,link:'edit:$id',private:true);
    }
    if(!sale) return say(info,link:'stock',private:true);
    if(!s.opened) return say('افتح وردية قبل البيع ثم أعد الطلب.',link:'openShift');
    if(price<=0) return say('اطلب من المالك تسعير الصنف.',link:'stock');
    int boxes=0, pieces=0;
    final words=q.replaceAllMapped(RegExp(r' و(?=\d|حبه|حبات|حبتين|كرتون|كراتين)'),(_)=>' ').split(' ');
    for(int k=0;k<words.length;k++) {
      final u=_term(words[k]);
      if(!_packWords.containsKey(u)) continue;
      final prev=k==0?'':words[k-1];
      final n=_dual.contains(u)?2:int.tryParse(prev)??_numbers[prev]??1;
      if(n<=0 || n>100000) return say('راجع الكمية المطلوبة.',link:'sale');
      if(_packWords[u]=='كرتون') { boxes+=n; } else { pieces+=n; }
    }
    if(boxes==0 && pieces==0) {
      final counts=words.map((w)=>int.tryParse(w)??_numbers[w]).whereType<int>().toList();
      if(counts.length==1 && counts.first>0 && counts.first<=100000) pieces=counts.first;
    }
    if(boxes>0 && per==1) return say('حدّد عدد الوحدات بالكرتون أولًا.',link:s.own?'edit:$id':'stock');
    final n=boxes*per+pieces;
    if(n>available || available==0) return say('الكمية غير كافية. $info',link:'stock',private:true);
    return say('$info\n${n>0?"للمراجعة $n وحدة • ${money(price*n)} ر.ي":"اختر الكمية في الكاشير"}. لم يتم البيع بعد.',
      link:'sell:$id:$pieces:$boxes:${s.shift['id']}',private:true);
  }

  Future<void> lowest(String name) async {
    final data = await ref.read(productsProvider(null).future).timeout(const Duration(seconds:14));
    if (!active) return;
    final matches = _matching(name);
    final ids = data.where((p)=>p['is_active']!=false && p['is_deleted']!=true)
        .map(ProductModel.fromMap).where((p)=>_packs(p).any(matches))
        .map((p)=>p.id).take(41).toList();
    if (ids.length>40) return say('حدّد الحجم أو الشركة حتى أقارن العبوات بدقة.',link:'shop');
    if (ids.isEmpty) return say('لم أجد هذه العبوة في المنتجات المحمّلة.',link:'shop');
    final live = await readLiveCatalog(ids);
    if (!active) return;
    final options = live.where((r)=>r['is_active']!=false && r['is_deleted']!=true)
      .map(ProductModel.fromMap).expand(_packs).where((i)=>i.unitLabel=='كرتون' &&
        matches(i) && (i.selectedVariant?.stock??i.product.baseStock)>=1).toList()
        ..sort((a,b)=>a.unitPrice.compareTo(b.unitPrice));
    if (options.isEmpty) return say('لا توجد كراتين متاحة لهذا الصنف ضمن النتائج الحالية.',link:'shop');
    final i=options.first;
    return say('الأقل سعرًا للكرتون بين النتائج المتاحة • ${_description(i)}، ${ledgerMoney(i.unitPrice)} ر.ي.\n'
        'يضم ${i.selectedUnit!.qty} حبة. قد تختلف الأحجام والتعبئة.',link:'shop');
  }

  Future<String> makePlan({int? limit, bool repeat=false, String omit='', bool silent=false}) async {
    await ref.read(cartProvider.notifier).ready;
    if (!active) return '';
    basedOn = ref.read(cartProvider);
    spendingLimit = limit;
    final subtotal = (ref.read(cartTotalProvider)*100).round();
    if (limit != null && subtotal >= limit) { const msg='السلة الحالية بلغت الميزانية بالفعل.'; if(!silent) await say(msg,link:'cart'); else route='cart'; return msg; }
    final lines = <RowData>[];
    if (repeat) {
      final history = ref.read(merchantOrdersProvider).where((x)=>x['status']=='delivered');
      if (history.isEmpty) { const msg='لم أجد طلبًا مسلّمًا في الطلبات المحمّلة.'; if(!silent) await say(msg,link:'invoices'); else route='invoices'; return msg; }
      final items = await OrdersService.getOrderItems(history.first['id'].toString(),source:Source.server);
      if (!active) return '';
      bool skipped = false;
      for(final i in items) {
        final n = val(i['quantity'])-val(i['returned_quantity']);
        if (n<=0) continue;
        if (omit.isNotEmpty && _normal(i['product_name']??'').contains(_term(omit))) {
          skipped = true; continue;
        }
        lines.add({...i,'quantity':n});
      }
      if (omit.isNotEmpty && !skipped) { const msg='لم أتأكد من الصنف المطلوب استبعاده. افتح السجل للمراجعة.'; if(!silent) await say(msg,link:'invoices'); else route='invoices'; return msg; }
    } else {
      final low=s.catalog.where((i) => i['product']!=null &&
        (s.available(i)<=val(i['low']) || (_daysLeft(s,i)??99)<=2)).toList()
        ..sort((a,b)=>(_daysLeft(s,a)??999).compareTo(_daysLeft(s,b)??999));
      for(final i in low.take(40)) {
        lines.add({'product_id':i['product'],'variant_id':i['variant'],'unit_label':i['pack'],
            'unit_qty':i['per'],'quantity':_suggest(s,i)});
      }
    }
    if (lines.isEmpty) { const msg='لا توجد أصناف مرتبطة بوصال لهذا المقترح الآن.'; if(!silent) await say(msg,link:'needs'); else route='needs'; return msg; }
    final matches = await readLiveCatalog(lines.map((i)=>i['product_id']).whereType<String>());
    if (!active) return '';
    final available = <CartItem>[
      for(final row in matches)
        if(row['is_active']!=false && row['is_deleted']!=true) ..._packs(ProductModel.fromMap(row))
    ];
    int used = 0;
    for(final l in lines) {
      final item=available.where((i)=>i.product.id==l['product_id'] &&
          (i.selectedVariant?.id??'') == (l['variant_id']=='base_default'?'':l['variant_id']??'') &&
          i.unitLabel==(l['unit_label']??'كرتون') &&
          (l['unit_qty']==null || i.selectedUnit?.qty==l['unit_qty'])).firstOrNull;
      if(item==null) continue;
      final price=(item.unitPrice*100).round();
      if(price<=0)continue;
      final stock=item.selectedVariant?.stock??item.product.baseStock;
      final capacity=item.selectedVariant?.itemsPerCarton??item.product.itemsPerCarton??1;
      final old = basedOn?[item.cartKey]?.quantity??0;
      var count=math.min(val(l['quantity'])-(repeat?0:old),
          math.min(999,(stock*capacity).floor()~/item.selectedUnit!.qty)-old);
      if (limit!=null) count=math.min(count,(limit-subtotal-used)~/price);
      if(count<=0 || plan.any((v)=>v.cartKey==item.cartKey))continue;
      used+=count*price;
      plan.add(item.copyWith(quantity:count));
    }
    if(plan.isEmpty) { const msg='لا توجد إضافة متاحة ضمن الشروط. راجع المخزون أو السلة.'; if(!silent) await say(msg,link:'cart'); else route='cart'; return msg; }
    final summary='${repeat?'من آخر طلب مسلّم':'من نواقص متجرك'} • ${plan.length} من ${lines.length} أصناف.\n'
      'الإضافات ${money(used)} ر.ي • مع السلة ${money(subtotal+used)} ر.ي قبل التوصيل.'
      '${limit==null?'':'\nالميزانية ${money(limit)} ر.ي.'}\nراجع الأصناف والكميات قبل الإضافة.';
    if(!silent) await say(summary);
    return summary;
  }

  Future<void> applyPlan() async {
    final proposed = List<CartItem>.of(plan);
    plan = [];
    if (!s.own || !identical(basedOn, ref.read(cartProvider))) return say('تغيّرت السلة. اطلب اقتراحًا جديدًا.',link:'cart');
    final raw = await readLiveCatalog(proposed.map((i)=>i.product.id));
    if(!active || !identical(basedOn,ref.read(cartProvider))) return say('راجع السلة من جديد.',link:'cart');
    final activeProducts = {
      for (final row in raw)
        if (row['is_active'] != false && row['is_deleted'] != true)
          row['id'].toString(): ProductModel.fromMap(row),
    };
    final fresh = {
      for (final product in activeProducts.values)
        for (final item in _packs(product)) item.cartKey: item,
    };
    if(proposed.any((i)=>fresh[i.cartKey]?.unitPrice!=i.unitPrice ||
        fresh[i.cartKey]?.selectedUnit?.qty!=i.selectedUnit?.qty)) {
      // Reuse the just-verified documents when the user edits the list.
      final checked = proposed.map((i) => i.product.id).toSet();
      if (catalog != null) {
        catalog = [
          for (final product in catalog!)
            if (!checked.contains(product.id)) product,
          ...activeProducts.values,
        ];
      }
      return say('تغيّر السعر أو العبوة. لم أعدّل السلة. راجع الطلب من جديد.');
    }
    final original = ref.read(cartProvider);
    final additions = [
      for (final item in proposed)
        fresh[item.cartKey]!.copyWith(quantity: item.quantity),
    ];
    final saved = ref.read(cartProvider.notifier).addAssistantPlan(
      original, additions, limitCents: spendingLimit,
    );
    if (!saved) {
      return say('راجع الكميات المتاحة والأسعار والميزانية. لم أضف أي صنف.', link: 'cart');
    }
    requestText = '';
    before=original;
    after=ref.read(cartProvider);
    lastKey=proposed.last.cartKey;
    return say('جهزت السلة • ${ledgerMoney(ref.read(cartTotalProvider))} ر.ي قبل التوصيل. لم أرسل الطلب.',link:'cart');
  }

  // Preview the whole list using catalog data already loaded for this sheet.
  // No cart mutation or additional price reads until the merchant confirms.
  Future<void> previewList(List<(_Instruction, CartItem)> resolved) async {
    for (final (cmd, item) in resolved) {
      if (draftLines.any((i) => i.cartKey == item.cartKey)) {
        notes.add('تكررت عبوة ${_description(item)}. حدّد كميتها في سطر واحد.');
      } else {
        draftLines.add(item.copyWith(quantity: cmd.count));
      }
    }
    if (notes.isNotEmpty || (choices.isEmpty && draftLines.isEmpty)) {
      final reason = notes.join('\n');
      final original = requestText;
      clearRequest();
      requestText = original;
      return say('$reason\nلم أغيّر السلة. عدّل الطلب وأرسله من جديد.');
    }
    if (choices.isNotEmpty) {
      return say('حدّد عبوة «${pending.first.name}» بالاسم أو الرقم. سأعرض القائمة كاملة قبل الإضافة.');
    }
    plan = List<CartItem>.of(draftLines);
    draftLines.clear();
    preparingList = false;
    final total = plan.fold<double>(0, (sum, i) => sum + i.total);
    return say('قائمة للمراجعة • ${plan.length} أصناف\n'
        'قيمة الإضافات التقديرية ${ledgerMoney(total)} ر.ي قبل التوصيل.\n'
        'قل «اعتمد الإضافة» أو عدّل الطلب. سأتأكد من الأسعار والكميات قبل الإضافة.');
  }

  Future<void> runCart({CartItem? choice}) async {
    final cart = ref.read(cartProvider.notifier);
    await cart.ready;
    if (!active || !s.own) return;
    final snapshot = ref.read(cartProvider);
    if (choice != null && !identical(snapshot, basedOn)) {
      clearRequest();
      return say('تغيّرت السلة أثناء الاختيار. أعد الطلب بعد المراجعة.', link: 'cart');
    }
    basedOn = snapshot;
    choices = [];
    if (pending.isEmpty) return say('اكتب طلبك من جديد.');
    if (pending.any((x) => (x.op == 'add' || x.op == 'price') && x.name.isNotEmpty) && catalog == null) {
      final data = await ref.read(productsProvider(null).future).timeout(const Duration(seconds: 14));
      if (!active) return;
      catalog = data.where((v) => v['is_active'] != false && v['is_deleted'] != true)
          .map(ProductModel.fromMap).toList();
    }
    if (!active || !identical(snapshot, ref.read(cartProvider))) return say('تغيّرت السلة، راجعها أولًا.', link:'cart');
    final resolved = <(_Instruction, CartItem)>[];
    var first = choice;
    while (pending.isNotEmpty) {
      final cmd = pending.first;
      final existing = cmd.name.isEmpty || ['less','remove','set'].contains(cmd.op);
      final source = existing ? snapshot.values : (catalog ?? <ProductModel>[]).expand(_packs);
      final matches = _matching(cmd.name);
      var candidates = first != null ? <CartItem>[first] : source.where((i) =>
          (cmd.unit.isEmpty || _normal(i.unitLabel) == cmd.unit) &&
          (cmd.name.isEmpty ? i.cartKey == lastKey : matches(i))).take(9).toList();
      first = null;
      if (candidates.isEmpty && !existing && RegExp(r'(^| )(صغير|كبير|وسط)( |$)').hasMatch(cmd.name)) {
        final brand = cmd.name.split(' ').where((w)=> !['صغير','كبير','وسط'].contains(w)).join(' ');
        if (brand.length >= 2) {
          final byBrand = _matching(brand);
          candidates = source.where((i) =>
              (cmd.unit.isEmpty || _normal(i.unitLabel) == cmd.unit) && byBrand(i)).take(9).toList();
          if(candidates.isNotEmpty && candidates.length <= 8) {
            choices = candidates;
            break;
          }
        }
      }
      if (candidates.isEmpty || candidates.length > 8) {
        notes.add(candidates.isEmpty ? 'لم أجد تطابقًا مؤكدًا لـ ${cmd.name.isEmpty ? 'الصنف الأخير' : cmd.name}.'
            : 'حدّد الشركة والحجم لـ ${cmd.name}.');
        pending.removeAt(0);
        continue;
      }
      if (candidates.length > 1) {
        final preferred = await _preferred(cmd.name);
        if (!active) return;
        final pos = candidates.indexWhere((i) => i.cartKey == preferred);
        if (pos > 0) candidates.insert(0, candidates.removeAt(pos));
        choices = candidates;
        break;
      }
      resolved.add((cmd, candidates.single));
      pending.removeAt(0);
    }
    if (preparingList) return previewList(resolved);
    final ids = resolved.where((p) => ['price','add','set'].contains(p.$1.op))
        .map((p) => p.$2.product.id).toSet();
    final fresh = <String,CartItem>{};
    if (ids.isNotEmpty) {
      final live = await readLiveCatalog(ids);
      if (!active) return;
      for (final row in live) {
        if (row['is_active']==false || row['is_deleted']==true) continue;
        for (final i in _packs(ProductModel.fromMap(row))) { fresh[i.cartKey] = i; }
      }
    }
    if (!active || !identical(snapshot, ref.read(cartProvider))) {
      if (active) await say('السلة تغيّرت. أعد الطلب بعد مراجعتها.',link:'cart');
      return;
    }
    for (final pair in resolved) {
      final cmd = pair.$1, target = pair.$2;
      final key = target.cartKey;
      final current = ref.read(cartProvider)[key];
      final was = current?.quantity ?? 0;
      final label = _description(target);
      if (cmd.op == 'remove' || cmd.op == 'less') {
        if (current == null || (cmd.op == 'less' && was < cmd.count)) {
          notes.add('الكمية المطلوبة للحذف غير موجودة • $label');
          continue;
        }
        final next = cmd.op == 'remove' ? 0 : was - cmd.count;
        if (next == 0) {
          cart.removeItem(key);
        } else {
          cart.setAssistantQuantity(current, next);
        }
      } else {
        final item = fresh[key];
        if (item == null || item.selectedUnit?.qty != target.selectedUnit?.qty ||
            (item.selectedVariant?.stock ?? item.product.baseStock) <= 0) {
          notes.add('العبوة غير متاحة أو تغيّرت • $label');
          continue;
        }
        if (cmd.op == 'price') {
          notes.add('$label • ${ledgerMoney(item.unitPrice)} ر.ي');
          continue;
        }
        if (current != null && current.selectedUnit?.qty != item.selectedUnit?.qty) {
          notes.add('راجع العبوة الموجودة في السلة • $label');
          continue;
        }
        if (cmd.op == 'set') {
          if (current == null) continue;
          cart.setAssistantQuantity(item, cmd.count);
        } else {
          cart.addItem(item.product, cmd.count, unit: item.selectedUnit, variant: item.selectedVariant);
        }
      }
      final now = ref.read(cartProvider)[key]?.quantity ?? 0;
      if (now == was) {
        notes.add('لم تتغير الكمية • $label');
      } else {
        final diff = now-was;
        final change = diff > 0 ? 'أضفت $diff' : 'حذفت ${-diff}';
        final clipped = (cmd.op == 'add' && diff != cmd.count) || (cmd.op == 'set' && now != cmd.count);
        notes.add('$change • $label. المتبقي في السلة $now${clipped ? ' حسب المتاح' : ''}.');
        lastKey = key;
        if (choice != null && cmd.name.isNotEmpty && key == choice.cartKey) {
          unawaited(_remember(cmd.name,key));
        }
      }
    }
    if (!identical(snapshot,ref.read(cartProvider))) {
      before = snapshot;
      after = ref.read(cartProvider);
    }
    if (choices.isNotEmpty) {
      return say('${notes.isEmpty ? '' : '${notes.join('\n')}\n'}أي عبوة تقصد؟ اختر باللمس أو قل الحجم أو رقم الخيار.');
    }
    if (resolved.isNotEmpty) requestText = '';
    final total = ledgerMoney(ref.read(cartTotalProvider));
    await say('${notes.join('\n')}\nمجموع المنتجات في السلة $total ر.ي', link:'cart');
  }

  Future<String?> _preferred(String name) async {
    try {
      final raw = await _safe.read(key:'zaza_choices_${s.scope}');
      return raw == null ? null : obj(jsonDecode(raw))[name] as String?;
    } catch (_) { return null; }
  }

  Future<void> _remember(String name, String key) async {
    try {
      final storageKey = 'zaza_choices_${s.scope}';
      final raw = await _safe.read(key:storageKey);
      final old = raw == null ? <String,dynamic>{} : obj(jsonDecode(raw));
      old.remove(name);
      old[name] = key;
      while (old.length > 30) { old.remove(old.keys.first); }
      await _safe.write(key:storageKey,value:jsonEncode(old));
    } catch (_) { /* Remembering a preference is optional. */ }
  }

  Future<void> _ensureCatalogLoaded() async {
    if (catalog != null) return;
    final data = await ref
        .read(productsProvider(null).future)
        .timeout(const Duration(seconds: 14));
    if (!active) return;
    catalog = data
        .where((v) => v['is_active'] != false && v['is_deleted'] != true)
        .map(ProductModel.fromMap)
        .toList();
  }

  List<CartItem> _searchCatalogPacks(String query, {String unitHint = ''}) {
    final all = (catalog ?? <ProductModel>[]).expand(_packs).toList();
    if (query.trim().isEmpty) return const [];
    final normalizedUnit = _normal(unitHint);
    Iterable<CartItem> pool = all;
    if (normalizedUnit.isNotEmpty) {
      final canonicalUnit = _packWords[_term(normalizedUnit)] ?? normalizedUnit;
      final unitFiltered = all.where((i) => _normal(i.unitLabel) == canonicalUnit).toList();
      if (unitFiltered.isNotEmpty) pool = unitFiltered;
    }
    final strict = pool.where(_matching(query)).take(10).toList();
    if (strict.isNotEmpty) return strict;

    // Scored fallback when user includes extra descriptive words or partial matches.
    final terms = _cartText(query)
        .split(' ')
        .map(_productTerm)
        .where((t) => t.isNotEmpty && !_ignore.contains(t) && !_verbs.containsKey(t) && !_packWords.containsKey(t))
        .toList();
    if (terms.isEmpty) return const [];
    final scored = <(int, CartItem)>[];
    for (final item in pool) {
      final tokens = _indexText(item);
      final barcode = item.selectedVariant?.barcode ?? item.product.barcode ?? '';
      var hits = 0;
      for (final t in terms) {
        if (t == barcode || tokens.any((v) => v == t || (t.length >= 3 && (v.startsWith(t) || v.contains(t))))) {
          hits++;
        }
      }
      if (hits > 0) scored.add((hits, item));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.take(10).map((e) => e.$2).toList();
  }

  Map<String, dynamic> _packSummary(CartItem i) {
    final stock = i.selectedVariant?.stock ?? i.product.baseStock;
    return {
      'product_id': i.product.id,
      'variant_id': i.selectedVariant?.id ?? '',
      'unit_label': i.unitLabel,
      'unit_qty': i.selectedUnit?.qty ?? 1,
      'label': _description(i),
      'price_yer': i.unitPrice,
      'stock': stock,
      'in_stock': stock > 0,
      'cart_key': i.cartKey,
    };
  }

  List<RowData> _searchShopCatalog(String query, String filter) {
    final base = switch (filter) {
      'low' => s.low,
      'slow' => filteredStock(s, '', 'بطيء'),
      'expiry' => filteredStock(s, '', 'الصلاحية'),
      'pricing' => filteredStock(s, '', 'بخسارة'),
      _ => s.catalog,
    };
    if (query.trim().isEmpty) return base.toList();
    final q = _cartText(ArabicNormalizer.normalizeDigits(query));
    final terms = q
        .split(' ')
        .map(_productTerm)
        .where((t) => t.isNotEmpty && !_ignore.contains(t))
        .toList();
    if (terms.isEmpty) return base.toList();
    final exact = base.where((i) {
      final tokens = _cartText(i['name'] ?? '').split(' ').map(_productTerm).toSet();
      final barcode = (i['barcode'] ?? '').toString();
      final codes = (i['codes'] is List ? (i['codes'] as List).map((e) => e.toString()) : const <String>[]);
      return terms.every((t) => tokens.contains(t) || t == barcode || codes.contains(t));
    }).toList();
    if (exact.isNotEmpty) return exact;
    final scored = <(int, RowData)>[];
    for (final i in base) {
      final tokens = _cartText(i['name'] ?? '').split(' ').map(_productTerm).toList();
      final barcode = (i['barcode'] ?? '').toString();
      var hits = 0;
      for (final t in terms) {
        if (t == barcode || tokens.any((v) => v == t || (t.length >= 3 && v.contains(t)))) hits++;
      }
      if (hits > 0) scored.add((hits, i));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.map((e) => e.$2).toList();
  }

  Future<Map<String, dynamic>> executeGeminiTool(String name, Map<String, dynamic> args) async {
    switch (name) {
      case 'browse_wholesale_catalog':
        if (!s.own) return {'error': 'تصفح كتالوج الجملة متاح لمالك المتجر فقط.'};
        await _ensureCatalogLoaded();
        if (!active) return {'error': 'تم إغلاق المساعد.'};
        final categoryHint = (args['category_hint'] ?? '').toString().trim();
        final sortBy = (args['sort_by'] ?? 'default').toString();
        final limit = (args['limit'] is num ? (args['limit'] as num).round() : 8).clamp(1, 15);
        var items = (catalog ?? <ProductModel>[])
            .expand(_packs)
            .where((i) => (i.selectedVariant?.stock ?? i.product.baseStock) > 0)
            .toList();
        if (categoryHint.isNotEmpty) {
          final filtered = _searchCatalogPacks(categoryHint)
              .where((i) => (i.selectedVariant?.stock ?? i.product.baseStock) > 0)
              .toList();
          if (filtered.isNotEmpty) items = filtered;
        }
        if (sortBy == 'cheapest') {
          items.sort((a, b) => a.unitPrice.compareTo(b.unitPrice));
        } else if (sortBy == 'popular') {
          items.sort((a, b) => b.product.salesCount.compareTo(a.product.salesCount));
        }
        // Keep one primary pack per product when browsing generally so results are diverse.
        final seenProducts = <String>{};
        final diverse = <CartItem>[];
        for (final it in items) {
          if (seenProducts.add(it.product.id)) {
            diverse.add(it);
            if (diverse.length >= limit) break;
          }
        }
        route = 'shop';
        return {
          'total_products_in_catalog': catalog?.length ?? 0,
          'showing': diverse.length,
          'items': diverse.map(_packSummary).toList(),
        };

      case 'confirm_pending_plan':
        if (!s.own) return {'error': 'السلة متاحة لمالك المتجر فقط.'};
        final confirm = args['confirm'] == true;
        if (!confirm) {
          clearRequest();
          return {'ok': true, 'message': 'تم إلغاء المقترح ولم تتغيّر السلة.'};
        }
        if (plan.isNotEmpty) {
          await applyPlan();
          return {
            'ok': true,
            'message': answer,
            'cart_count': ref.read(cartProvider).length,
            'cart_total_yer': ledgerMoney(ref.read(cartTotalProvider)),
          };
        }
        return {'ok': false, 'message': 'لا يوجد مقترح معلق لاعتماده حاليًا.'};

      case 'search_wholesale_catalog':
        if (!s.own) return {'error': 'البحث والشراء بالجملة متاح لمالك المتجر فقط.'};
        final query = (args['query'] ?? '').toString().trim();
        final unitHint = (args['unit_hint'] ?? '').toString().trim();
        if (query.isEmpty) return {'error': 'أدخل اسم المنتج للبحث.'};
        await _ensureCatalogLoaded();
        if (!active) return {'error': 'تم إغلاق المساعد.'};
        final matches = _searchCatalogPacks(query, unitHint: unitHint);
        return {
          'query': query,
          'count': matches.length,
          'matches': matches.map(_packSummary).toList(),
        };

      case 'cart_action':
        if (!s.own) return {'error': 'السلة والمشتريات متاحة لمالك المتجر فقط.'};
        final cart = ref.read(cartProvider.notifier);
        await cart.ready;
        if (!active) return {'error': 'تم إغلاق المساعد.'};
        final action = (args['action'] ?? 'get').toString();
        final snapshot = ref.read(cartProvider);

        if (action == 'get') {
          route = 'cart';
          return {
            'count': snapshot.length,
            'total_yer': ledgerMoney(ref.read(cartTotalProvider)),
            'items': snapshot.values
                .map((i) => {
                      'product_id': i.product.id,
                      'label': _description(i),
                      'quantity': i.quantity,
                      'unit_price_yer': i.unitPrice,
                      'line_total_yer': i.total,
                    })
                .toList(),
          };
        }

        if (action == 'undo') {
          clearRequest();
          final restored = before != null && after != null && cart.undoAssistantEdit(after!, before!);
          before = after = null;
          lastKey = '';
          route = 'cart';
          return {
            'ok': restored,
            'total_yer': ledgerMoney(ref.read(cartTotalProvider)),
            'message': restored ? 'تم التراجع عن آخر تعديل للسلة.' : 'لا يوجد تعديل سابق يمكن التراجع عنه بأمان.',
          };
        }

        if (action == 'plan_low_stock' || action == 'repeat_last_order') {
          clearRequest();
          final budgetYer = args['budget_yer'] is num ? (args['budget_yer'] as num).round() : null;
          final limit = budgetYer != null && budgetYer > 0 && budgetYer <= 10000000 ? budgetYer * 100 : null;
          final omit = (args['omit'] ?? '').toString().trim();
          final summary = await makePlan(
            limit: limit,
            repeat: action == 'repeat_last_order',
            omit: omit,
            silent: true,
          );
          return {
            'ok': plan.isNotEmpty,
            'summary': summary,
            'proposed_items': plan
                .map((i) => {'label': _description(i), 'quantity': i.quantity, 'unit_price_yer': i.unitPrice})
                .toList(),
          };
        }

        final rawItems = args['items'] is List ? (args['items'] as List) : const [];
        if (rawItems.isEmpty) {
          if (action == 'remove' && lastKey.isNotEmpty && snapshot.containsKey(lastKey)) {
            final cur = snapshot[lastKey]!;
            cart.removeItem(lastKey);
            before = snapshot;
            after = ref.read(cartProvider);
            route = 'cart';
            return {
              'ok': true,
              'removed': _description(cur),
              'total_yer': ledgerMoney(ref.read(cartTotalProvider)),
            };
          }
          return {'needs_product': true, 'message': 'لم يتم تحديد المنتج المطلوب.'};
        }

        clearRequest();
        basedOn = snapshot;
        if (action == 'add' || action == 'set') {
          await _ensureCatalogLoaded();
          if (!active) return {'error': 'تم إغلاق المساعد.'};
        }

        final resolved = <(String op, int count, CartItem item)>[];
        final errors = <String>[];
        for (final entry in rawItems) {
          if (entry is! Map) continue;
          final pid = (entry['product_id'] ?? '').toString().trim();
          final vid = (entry['variant_id'] ?? '').toString().trim();
          final ulabel = (entry['unit_label'] ?? '').toString().trim();
          final uqty = entry['unit_qty'] is num ? (entry['unit_qty'] as num).round() : null;
          final query = (entry['query'] ?? '').toString().trim();
          final count = (entry['count'] is num ? (entry['count'] as num).round() : 1).clamp(1, 999);

          final pool = (action == 'remove' || action == 'less')
              ? snapshot.values.toList()
              : (catalog ?? <ProductModel>[]).expand(_packs).toList();

          List<CartItem> candidates = [];
          if (pid.isNotEmpty) {
            candidates = pool
                .where((i) =>
                    i.product.id == pid &&
                    (vid.isEmpty ? (i.selectedVariant == null || i.selectedVariant!.id == 'base_default') : i.selectedVariant?.id == vid) &&
                    (ulabel.isEmpty || _normal(i.unitLabel) == _normal(ulabel)) &&
                    (uqty == null || i.selectedUnit?.qty == uqty))
                .toList();
          }
          if (candidates.isEmpty && query.isNotEmpty) {
            if (action == 'remove' || action == 'less') {
              final m = _matching(query);
              candidates = pool.where((i) => (ulabel.isEmpty || _normal(i.unitLabel) == _normal(ulabel)) && m(i)).take(9).toList();
            } else {
              candidates = _searchCatalogPacks(query, unitHint: ulabel);
            }
          }

          if (candidates.isEmpty) {
            errors.add('لم أجد منتجًا مطابقًا لـ ${query.isNotEmpty ? query : pid}');
            continue;
          }
          if (candidates.length > 1) {
            final labelKey = query.isNotEmpty ? query : pid;
            final preferred = await _preferred(labelKey);
            if (!active) return {'error': 'تم إغلاق المساعد.'};
            final pos = candidates.indexWhere((i) => i.cartKey == preferred);
            if (pos > 0) candidates.insert(0, candidates.removeAt(pos));
            choices = candidates.take(8).toList();
            pending = [_Instruction(action, labelKey, count, ulabel)];
            return {
              'status': 'needs_choice',
              'query': labelKey,
              'options': choices.asMap().entries.map((e) => {'number': e.key + 1, ..._packSummary(e.value)}).toList(),
              if (errors.isNotEmpty) 'errors': errors,
            };
          }
          resolved.add((action, count, candidates.single));
        }

        if (resolved.isEmpty) {
          return {'ok': false, 'errors': errors};
        }

        final fresh = <String, CartItem>{};
        if (action == 'add' || action == 'set') {
          final live = await readLiveCatalog(resolved.map((e) => e.$3.product.id).toSet());
          if (!active) return {'error': 'تم إغلاق المساعد.'};
          for (final row in live) {
            if (row['is_active'] == false || row['is_deleted'] == true) continue;
            for (final p in _packs(ProductModel.fromMap(row))) {
              fresh[p.cartKey] = p;
            }
          }
        }

        if (!identical(snapshot, ref.read(cartProvider))) {
          return {'ok': false, 'error': 'تغيّرت السلة أثناء التنفيذ، أعد المحاولة.'};
        }

        final updated = <Map<String, dynamic>>[];
        for (final (op, count, target) in resolved) {
          final key = target.cartKey;
          final cur = ref.read(cartProvider)[key];
          final was = cur?.quantity ?? 0;
          final label = _description(target);
          if (op == 'remove' || op == 'less') {
            if (cur == null || (op == 'less' && was < count)) {
              errors.add('الكمية المطلوبة للحذف غير موجودة • $label');
              continue;
            }
            final next = op == 'remove' ? 0 : was - count;
            if (next == 0) {
              cart.removeItem(key);
            } else {
              cart.setAssistantQuantity(cur, next);
            }
          } else {
            final liveItem = fresh[key];
            if (liveItem == null ||
                liveItem.selectedUnit?.qty != target.selectedUnit?.qty ||
                (liveItem.selectedVariant?.stock ?? liveItem.product.baseStock) <= 0) {
              errors.add('العبوة غير متاحة حاليًا • $label');
              continue;
            }
            if (cur != null && cur.selectedUnit?.qty != liveItem.selectedUnit?.qty) {
              errors.add('راجع العبوة الموجودة في السلة • $label');
              continue;
            }
            if (op == 'set') {
              if (cur == null) {
                cart.addItem(liveItem.product, count, unit: liveItem.selectedUnit, variant: liveItem.selectedVariant);
              } else {
                cart.setAssistantQuantity(liveItem, count);
              }
            } else {
              cart.addItem(liveItem.product, count, unit: liveItem.selectedUnit, variant: liveItem.selectedVariant);
            }
          }
          final now = ref.read(cartProvider)[key]?.quantity ?? 0;
          if (now != was) {
            lastKey = key;
            updated.add({'label': label, 'before': was, 'after': now, 'unit_price_yer': target.unitPrice});
          } else {
            errors.add('لم تتغير الكمية لـ $label (قد يكون المخزون المتاح ممتلئًا).');
          }
        }
        if (!identical(snapshot, ref.read(cartProvider))) {
          before = snapshot;
          after = ref.read(cartProvider);
        }
        route = 'cart';
        return {
          'ok': updated.isNotEmpty,
          'updated': updated,
          if (errors.isNotEmpty) 'errors': errors,
          'cart_count': ref.read(cartProvider).length,
          'cart_total_yer': ledgerMoney(ref.read(cartTotalProvider)),
        };

      case 'search_store_stock':
        if (s.data.isEmpty) {
          route = 'sync';
          return {'error': 'بيانات المتجر غير محمّلة بعد، حدّث المزامنة أولًا.'};
        }
        final query = (args['query'] ?? '').toString().trim();
        final filter = (args['filter'] ?? 'all').toString();
        final found = _searchShopCatalog(query, filter);
        route = filter == 'low' ? 'needs' : 'stock';
        return {
          'count': found.length,
          'items': found.take(10).map((i) {
            final per = packSize(i);
            final price = val(i['price']);
            final avail = s.available(i);
            return {
              'id': i['id'],
              'name': i['name'],
              'available_text': packBalance(i, avail),
              'available_units': avail,
              'unit': i['unit'],
              'pack': i['pack'] ?? '',
              'per_pack': per,
              'sell_price_yer': price > 0 ? money(price) : 'غير محدد',
              if (per > 1 && price > 0) 'pack_price_yer': money(price * per),
              if (s.own) 'avg_cost_yer': money(averageCost(i)),
              if (s.own && (i['expiry'] ?? '').toString().isNotEmpty) 'expiry': i['expiry'],
            };
          }).toList(),
        };

      case 'prepare_cashier_sale':
        if (s.data.isEmpty) {
          route = 'sync';
          return {'error': 'بيانات المتجر غير محمّلة، حدّث المزامنة أولًا.'};
        }
        final query = (args['product_query'] ?? '').toString().trim();
        final boxes = (args['boxes'] is num ? (args['boxes'] as num).round() : 0).clamp(0, 10000);
        final pieces = (args['pieces'] is num ? (args['pieces'] as num).round() : 0).clamp(0, 100000);
        final matches = _searchShopCatalog(query, 'all');
        if (matches.isEmpty) {
          route = 'stock';
          return {'status': 'not_found', 'message': 'لم أجد الصنف في مخزون المتجر.'};
        }
        if (matches.length > 6) {
          route = 'stock';
          return {'status': 'too_many', 'count': matches.length, 'message': 'وجدت عدة أصناف، حدّد الاسم أو الحجم بدقة.'};
        }
        if (matches.length > 1) {
          pendingQuestion = 'بيع $boxes كرتون $pieces حبة';
          stockOptions = matches.map((i) => i['id'] as String).toList();
          return {
            'status': 'ambiguous',
            'options': [
              for (var j = 0; j < matches.length; j++)
                {'number': j + 1, 'name': matches[j]['name'], 'pack': '${matches[j]['pack'] ?? ''} × ${packSize(matches[j])}'}
            ],
          };
        }
        final i = matches.single;
        final id = i['id'] as String;
        final per = packSize(i);
        final price = val(i['price']);
        final available = s.available(i);
        if (!s.opened) {
          route = 'openShift';
          return {'status': 'shift_closed', 'message': 'لا توجد وردية مفتوحة. يجب فتح وردية قبل البيع.'};
        }
        if (price <= 0) {
          route = s.own ? 'edit:$id' : 'stock';
          return {'status': 'no_price', 'message': 'سعر البيع غير محدد لهذا الصنف.'};
        }
        if (boxes > 0 && per == 1) {
          route = s.own ? 'edit:$id' : 'stock';
          return {'status': 'pack_undefined', 'message': 'حدد عدد الوحدات بالكرتون أولًا.'};
        }
        final totalUnits = boxes * per + pieces;
        if (totalUnits > available || available == 0) {
          route = 'stock';
          return {'status': 'insufficient_stock', 'available': packBalance(i, available), 'requested_units': totalUnits};
        }
        route = 'sell:$id:$pieces:$boxes:${s.shift['id']}';
        return {
          'status': 'ready',
          'item': i['name'],
          'boxes': boxes,
          'pieces': pieces,
          'total_units': totalUnits,
          'total_yer': totalUnits > 0 ? money(price * totalUnits) : 'اختر الكمية في الكاشير',
          'available': packBalance(i, available),
          'note': 'تم تجهيز المسودة للمراجعة في الكاشير ولم يتم إتمام البيع بعد.',
        };

      case 'get_store_summary':
        final topic = (args['topic'] ?? '').toString();
        if (!s.own && {'profit', 'debts', 'best_sellers', 'stock_value', 'orders', 'savings'}.contains(topic)) {
          return {'error': 'هذه التقارير مخصصة لمالك المتجر فقط.'};
        }
        switch (topic) {
          case 'sync':
            route = 'sync';
            return {'offline': s.offline, 'pending_operations': s.queue.length, 'today': s.today};
          case 'shift':
            if (!s.ready || s.data.isEmpty) {
              route = 'sync';
              return {'error': 'حدّث بيانات المتجر لقراءة الوردية.'};
            }
            if (!s.opened) {
              route = 'openShift';
              return {'opened': false, 'message': 'لا توجد وردية مفتوحة حاليًا.'};
            }
            route = 'team';
            final sh = s.shift;
            final cash = val(sh['cash']), credit = val(sh['credit']), expense = val(sh['expense']);
            return {
              'opened': true,
              'invoices_count': val(sh['count']),
              'sales_yer': money(cash + credit),
              'cash_yer': money(cash),
              'credit_yer': money(credit),
              'expense_yer': money(expense),
              if (s.own) 'expected_drawer_yer': money(val(sh['opening']) + cash - expense),
              'drafts': s.drafts.length,
              'pending_sync': s.queue.length,
            };
          case 'profit':
            if (s.data.isEmpty) {
              route = 'sync';
              return {'error': 'بيانات المتجر غير محمّلة بعد.'};
            }
            route = 'reports';
            final period = (args['period'] ?? 'today').toString();
            final length = (period == 'week' || period == 'previous_week')
                ? 7
                : (period == 'month' || period == 'previous_month')
                    ? 30
                    : 1;
            final skip = period == 'yesterday'
                ? 1
                : period == 'previous_week'
                    ? 7
                    : period == 'previous_month'
                        ? 30
                        : 0;
            final sales = sumDays(s, 'sales', length, skip: skip);
            final cost = sumDays(s, 'cost', length, skip: skip);
            final expense = sumDays(s, 'expense', length, skip: skip);
            return {
              'period': period,
              'days': length,
              'sales_yer': money(sales),
              'cost_yer': money(cost),
              'expense_yer': money(expense),
              'net_profit_yer': money(sales - cost - expense),
              'stale': s.offline || s.queue.isNotEmpty || s.today != dayNow(),
            };
          case 'debts':
            if (s.data.isEmpty) {
              route = 'sync';
              return {'error': 'بيانات الدفتر غير محمّلة بعد.'};
            }
            route = 'ledger';
            final whoName = (args['customer_name'] ?? '').toString().trim();
            final list = s.people.where((p) => val(p['balance']) > 0).toList()
              ..sort((a, b) => val(b['balance']).compareTo(val(a['balance'])));
            if (whoName.isNotEmpty) {
              final norm = _normal(whoName);
              final matched = list.where((p) => _normal(p['name'] ?? '').contains(norm)).toList();
              return {
                'matched_count': matched.length,
                'customers': matched.take(5).map((p) => {'name': p['name'], 'balance_yer': money(p['balance']), 'due': p['due'] ?? ''}).toList(),
              };
            }
            return {
              'debtors_count': list.length,
              'due_count': s.due.length,
              'top_due': s.due.take(5).map((p) => {'name': p['name'], 'balance_yer': money(p['balance'])}).toList(),
              'more_people_not_loaded': s.data['morePeople'] == true,
            };
          case 'best_sellers':
            route = 'reports';
            final best = rows(s.data['best']);
            return {
              'count': best.length,
              'items': best.map((v) => {'name': v['name'], 'units': v['units']}).toList(),
            };
          case 'low_stock':
            route = 'needs';
            return {
              'count': s.low.length,
              'items': s.low
                  .take(8)
                  .map((i) => {
                        'name': i['name'],
                        'available': packBalance(i, s.available(i)),
                        'linked_to_wissal': i['product'] != null,
                      })
                  .toList(),
            };
          case 'stock_value':
            route = 'stock';
            final value = s.catalog.fold<int>(0, (n, i) => n + val(i['value']));
            final missingPrice = s.catalog.where((i) => val(i['qty']) > 0 && val(i['price']) <= 0).length;
            return {'total_cost_yer': money(value), 'items_without_sell_price': missingPrice, 'total_items': s.catalog.length};
          case 'orders':
            route = 'orders';
            final orders = ref.read(merchantOrdersProvider);
            if (orders.isEmpty || ref.read(merchantOrdersFailureProvider) != null) {
              return {'count': 0, 'message': 'تعذر قراءة الطلبات المحمّلة حاليًا.'};
            }
            final numFilter = (args['order_number'] ?? '').toString().trim();
            final list = numFilter.isEmpty
                ? orders.take(3).toList()
                : orders.where((i) => '${i['order_number']}' == numFilter).toList();
            return {
              'count': list.length,
              'orders': list
                  .map((o) => {
                        'order_number': o['order_number'],
                        'status': OrderStatusX.parse(o['status']?.toString() ?? '').label,
                      })
                  .toList(),
            };
          case 'savings':
            route = 'prices';
            return {
              'count': s.savings.length,
              'items': s.savings.entries.take(6).map((e) => {'name': e.key, 'saving_yer': money(e.value)}).toList(),
            };
          default:
            return {'error': 'موضوع غير معروف'};
        }

      case 'open_app_screen':
        final screen = (args['screen'] ?? '').toString().trim();
        if (!s.own && {'reports', 'history', 'ledger', 'prices', 'needs'}.contains(screen)) {
          return {'error': 'هذه الشاشة متاحة لمالك المتجر فقط.'};
        }
        const extra = {'shop', 'cart', 'orders', 'invoices', 'store', 'account', 'openShift'};
        if (pages.containsKey(screen) || extra.contains(screen)) {
          route = screen;
          return {'ok': true, 'screen': screen};
        }
        return {'error': 'شاشة غير معروفة'};

      default:
        return {'error': 'أداة غير معروفة: $name'};
    }
  }
}
