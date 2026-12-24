part of 'shop.dart';

const _scopeReply = 'يسعدني أساعدك في وصال. اختصاصي المنتجات والطلبات وإدارة متجرك فقط.';
String _normal(String x) => ArabicNormalizer.normalize(x)
    .replaceAll(RegExp(r'[؟!؛،,.:"()\n]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
String _term(String x) => x.startsWith('ال') && x.length > 3 ? x.substring(2) : x;
String _description(CartItem i) => [i.product.name, i.selectedVariant?.label ??
    i.product.sizeText ?? '', i.unitLabel].where((t) => t.trim().isNotEmpty).join(' • ');
const _numbers = {'واحد':1, 'واحده':1, 'اثنين':2, 'اثنتين':2, 'اثنان':2,
  'ثنتين':2, 'ثلاث':3, 'ثلاثه':3, 'اربع':4, 'اربعه':4, 'خمس':5, 'خمسه':5,
  'ست':6, 'سته':6, 'سبع':7, 'سبعه':7, 'ثمان':8, 'ثمانيه':8, 'تسع':9, 'تسعه':9,
  'عشر':10, 'عشره':10, 'عشرين':20, 'ثلاثين':30, 'خمسين':50};
const _verbs = {
  'جهز':'add','جهزلي':'add','سوي':'add','اعمل':'add','اعمللي':'add','حطي':'add',
  'ضيف':'add','اضف':'add','ضيفلي':'add','اضيف':'add','حط':'add','حطلي':'add',
  'زيد':'add','زود':'add','زد':'add','اشتي':'add','ابغي':'add','اريد':'add',
  'خليها':'set','خليهم':'set','خلي':'set','عدل':'set','خلها':'set','خليه':'set',
  'شيل':'remove','احذف':'remove','امسح':'remove','نقص':'less','قلل':'less',
  'سعر':'price','بكم':'price','كم':'price','ارخص':'price','ابحث':'price'};
class _Instruction {
  final String op, name, unit;
  final int count;
  const _Instruction(this.op, this.name, this.count, this.unit);
  String get label => 'إضافة • $name • $count $unit';
}

List<_Instruction> _parse(String raw) {
  final q = _normal(raw.replaceAll(RegExp('[،,]'), ' و '))
      .replaceAll(RegExp(r'^(يا )?(زازا|zaza) '), '');
  if (RegExp(r'(^| )(لا|ما|مش|بدون|الا|الغ|لكن|اذا|نص|نصف|ربع|او|ريال|الف|تتجاوز)( |$)').hasMatch(q)
      || RegExp(r'\d[.٫]\d|[-−]\d').hasMatch(raw)) return [];
  final parts = q.split(RegExp(r'\s+و\s+|\s+و(?=كرتون|حبه|علبه|حط|ضيف|اضف|شيل|زيد|احذف|خلي|اثنين|ثلاث|اربع|خمس|\d)'));
  final result = <_Instruction>[];
  String operation = '';
  for (final part in parts) {
    final words = part.split(' ');
    String unit = '';
    int? number;
    final product = <String>[];
    bool verb = false;
    for (var j=0; j<words.length; j++) {
      final t = _term(words[j]);
      if (_verbs.containsKey(t)) {
        if (verb && operation != _verbs[t]) return [];
        operation = _verbs[t]!;
        verb = true;
        continue;
      }
      if (const {'يا','زازا','zaza','لو','سمحت','لي','من','في','علي','الي','للسله','سله','بالسله','عن','بليز','بس','الله','يعافيك','عدد','حق','عندي','إلى'}.contains(t)) continue;
      if (const ['كرتون','كرتونه','كرتونين','كراتين','كرتان','كرتين','حبه','حبتين','حبات','علبه','علبتين','علب'].contains(t)) {
        if (unit.isNotEmpty) return [];
        unit = t.startsWith('ك') ? 'كرتون' : t.startsWith('ح') ? 'حبه' : 'علبه';
        if (['كرتونين','حبتين','علبتين','كرتين','كرتان'].contains(t)) {
          if (number != null && number != 2) return [];
          number = 2;
        }
        continue;
      }
      final n = int.tryParse(t) ?? _numbers[t];
      if (n != null && !(j+1 < words.length && ['مل','لتر','جرام','كيلو'].contains(words[j+1]))) {
        if (number != null || n < 1 || n > 999) return [];
        number = n;
      } else if (t.isNotEmpty) { product.add(t); }
    }
    if (operation.isEmpty || (product.isEmpty && !['set','less','add','remove'].contains(operation))) return [];
    if (product.isEmpty && number == null && unit.isEmpty) return [];
    if (operation == 'set' && number == null) return [];
    result.add(_Instruction(operation == 'remove' && (number != null || unit.isNotEmpty)
        ? 'less' : operation, product.join(' '), number ?? 1, unit));
  }
  return result.length <= 8 ? result : [];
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

String _indexText(CartItem i) {
  final size = i.selectedVariant?.sizeMl ?? i.selectedUnit?.sizeMl ?? i.product.sizeMl;
  return _normal('${_description(i)} ${i.selectedVariant?.sizeText ?? ''} '
      '${size == null ? '' : '${size.round()} مل'}').split(' ').map(_term).join(' ');
}
bool _matches(CartItem i, String query) {
  final title = _indexText(i);
  return _normal(query).split(' ').map(_term).every((t) =>
      t.isNotEmpty && (RegExp(r'^\d+$').hasMatch(t)
          ? title.split(' ').contains(t) : title.split(' ').any((v) =>
              v == t || (t.length >= 3 && v.startsWith(t)))));
}

extension _Commands on _ZazaState {
  Future<void> respond(String raw, {CartItem? choice, required bool approved}) async {
    var q = _normal(raw);
    if (lastTopic == 'reports' && RegExp(r'^(طيب )?و?(امس|البارح|اليوم|الاسبوع|الشهر)( الماضي)?$').hasMatch(q)) {
      q = 'ربحي ${q.replaceFirst(RegExp(r"^(طيب )?و?"), "")}';
    }
    if(!q.contains('ربح')) lastTopic = '';
    if (q == 'تراجع' || q == 'رجع السله' || q == 'الغ اخر تعديل') {
      pending.clear(); choices = []; suggestions = []; plan = []; reviewAll = false;
      final restored = before != null && after != null &&
          ref.read(cartProvider.notifier).undoAssistantEdit(after!, before!);
      before = after = null;
      lastKey = '';
      return say(restored ? 'رجّعت السلة مثل ما كانت.' : 'لا يوجد تعديل يمكن التراجع عنه بأمان.', link: 'cart');
    }
    if (approved && plan.isNotEmpty) return applyPlan();
    plan = [];
    if (approved && suggestions.isNotEmpty) {
      reviewAll = true;
      pending = List.of(suggestions); suggestions = []; choices = []; notes = [];
      return runCart(forceReview: true);
    }
    if (pending.isNotEmpty && choices.isNotEmpty) {
      final List<CartItem> selected = choice == null ? choices.where((v) => _matches(v, q)).toList() : [choice];
      if (selected.length == 1) return runCart(choice: selected.first,forceReview:reviewAll);
    }
    pending = []; choices = []; suggestions = []; notes = []; reviewAll = false;
    bool has(String pattern) => RegExp('(^| )(?:$pattern)' + r'( |$)').hasMatch(q);
    if (has('اهلا|هلا|مرحبا|سلام|السلام|شكرا|مشكور') && q.split(' ').length <= 4) {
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
      return makePlan(repeat:true, omit:except.length==2?except.last:'');
    }
    if (s.own && has('جهز|جهزلي|اعمل|سوي|اشتي|تموين|النواقص|نواقص|اطلبلي|ميزانيه') &&
        has('ريال|الف|الاف|بضاعه|تموين|نواقص|النواقص|ميزانيه|التموين') &&
        has('السله|سله|التموين|تموين|نواقص|النواقص|بضاعه|ميزانيه') && !has('ايش|ما|ماذا|كم|وين|بدون|الا')) {
      final budget = RegExp(r'(?:^|\s)ب?(\d+|عشرين|ثلاثين|خمسين|عشره|مئه|ميه)\s*(الف|الاف)?(?:\s|$)').firstMatch(q);
      if (budget!=null && !RegExp(r'[\d٠-٩][.,٬٫،][\d٠-٩]').hasMatch(raw) &&
          !has('كرتون|كراتين|حبه|حبات')) {
        final literal = budget.group(1)!;
        final v = int.tryParse(literal) ?? _numbers[literal] ?? 100;
        if (v>0 && v<=10000000) return makePlan(limit:v*(budget.group(2)==null?1:1000)*100);
      }
      if (has('جهز|جهزلي') && has('نواقص|النواقص') && !has('ريال|الف|بالميزانيه|ميزانيه|لا')) return makePlan();
    }
    if (has('توقيع|التوقيع|توقيعي')) {
      return say('افتح طلباتي واضغط عرض التوقيع الإلكتروني تحت الطلب إذا أُرفق توقيع الاستلام.', link: 'orders');
    }
    if (has('لا|لاتضيف|لاتحذف|لاتشيل|لاتحط|لاتعدل|ماتضيف') && has('السله|ضيف|اضف|حط|شيل|احذف|عدل|زيد|نقص|لاتضيف|لاتحط|لاتحذف')) {
      return say('حاضر، تركت السلة كما هي.',link:'cart');
    }
    if (has('السله|سلتي') && !has('جهز|جهزلي|سوي|سويلي|اعمل|كرتون|كراتين|كرتونين|تموين|ميزانيه') && !has('ضيف|اضف|زيد|شيل|حط|عدل|احذف|حطلي|ضيفلي|خلي|امسح|اشتي|زود|نقص|اريد')) {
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
    if (q.length > 200 || q.isEmpty) return say(_scopeReply);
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
    pending = _parse(raw);
    if (pending.isNotEmpty && !has('كيف|هل|ممكن|لماذا|ليش|لا|تجنب')) {
      return runCart();
    }
    pending = [];
    if (has('سله|السله|كراتين|كرتون|ضيف|شملان|منتج|شراء|اشتري|اعطني|ابغي|اطلبلي|مياه|تموين')) {
      cloudQuestion = raw;
      return say('وضح لي الصنف والكمية، مثل «ضيف كرتونين مياه شملان». لم تتغير السلة.');
    }
    return say(_scopeReply);
  }

  Future<void> lowest(String name) async {
    final data = await ref.read(productsProvider(null).future).timeout(const Duration(seconds:14));
    if (!active) return;
    final ids = data.where((p)=>p['is_active']!=false && p['is_deleted']!=true)
        .map(ProductModel.fromMap).where((p)=>_packs(p).any((i)=>_matches(i,name)))
        .map((p)=>p.id).take(41).toList();
    if (ids.length>40) return say('حدّد الحجم أو الشركة حتى أقارن العبوات بدقة.',link:'shop');
    if (ids.isEmpty) return say('لم أجد هذه العبوة في المنتجات المحمّلة.',link:'shop');
    final live = await readLiveCatalog(ids);
    if (!active) return;
    final options = live.where((r)=>r['is_active']!=false && r['is_deleted']!=true)
      .map(ProductModel.fromMap).expand(_packs).where((i)=>i.unitLabel=='كرتون' &&
        _matches(i,name) && (i.selectedVariant?.stock??i.product.baseStock)>=1).toList()
        ..sort((a,b)=>a.unitPrice.compareTo(b.unitPrice));
    if (options.isEmpty) return say('لا توجد كراتين متاحة لهذا الصنف ضمن النتائج الحالية.',link:'shop');
    final i=options.first;
    return say('الأقل سعرًا للكرتون بين النتائج المتاحة • ${_description(i)}، ${ledgerMoney(i.unitPrice)} ر.ي.\n'
        'يضم ${i.selectedUnit!.qty} حبة. قد تختلف الأحجام والتعبئة.',link:'shop');
  }

  Future<void> makePlan({int? limit, bool repeat=false, String omit=''}) async {
    await ref.read(cartProvider.notifier).ready;
    if (!active) return;
    basedOn = ref.read(cartProvider);
    spendingLimit = limit;
    final subtotal = (ref.read(cartTotalProvider)*100).round();
    if (limit != null && subtotal >= limit) return say('السلة الحالية بلغت الميزانية بالفعل.',link:'cart');
    final lines = <RowData>[];
    if (repeat) {
      final history = ref.read(merchantOrdersProvider).where((x)=>x['status']=='delivered');
      if (history.isEmpty) return say('لم أجد طلبًا مسلّمًا في الطلبات المحمّلة.',link:'invoices');
      final items = await OrdersService.getOrderItems(history.first['id'].toString(),source:Source.server);
      if (!active) return;
      bool skipped = false;
      for(final i in items) {
        final n = val(i['quantity'])-val(i['returned_quantity']);
        if (n<=0) continue;
        if (omit.isNotEmpty && _normal(i['product_name']??'').contains(_term(omit))) {
          skipped = true; continue;
        }
        lines.add({...i,'quantity':n});
      }
      if (omit.isNotEmpty && !skipped) return say('لم أتأكد من الصنف المطلوب استبعاده. افتح السجل للمراجعة.',link:'invoices');
    } else {
      final low=s.catalog.where((i) => i['product']!=null &&
        (s.available(i)<=val(i['low']) || (_daysLeft(s,i)??99)<=2)).toList()
        ..sort((a,b)=>(_daysLeft(s,a)??999).compareTo(_daysLeft(s,b)??999));
      for(final i in low.take(40)) {
        lines.add({'product_id':i['product'],'variant_id':i['variant'],'unit_label':i['pack'],
            'unit_qty':i['per'],'quantity':_suggest(s,i)});
      }
    }
    if (lines.isEmpty) return say('لا توجد أصناف مرتبطة بوصال لهذا المقترح الآن.',link:'needs');
    final matches = await readLiveCatalog(lines.map((i)=>i['product_id']).whereType<String>());
    if (!active) return;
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
    if(plan.isEmpty) return say('لا توجد إضافة متاحة ضمن الشروط. راجع المخزون أو السلة.',link:'cart');
    await say('${repeat?'من آخر طلب مسلّم':'من نواقص متجرك'} • ${plan.length} من ${lines.length} أصناف.\n'
      'الإضافات ${money(used)} ر.ي • مع السلة ${money(subtotal+used)} ر.ي قبل التوصيل.'
      '${limit==null?'':'\nالميزانية ${money(limit)} ر.ي.'}\nراجع الأصناف والكميات قبل الإضافة.');
  }

  Future<void> applyPlan() async {
    final proposed = List<CartItem>.of(plan);
    plan = [];
    if (!s.own || !identical(basedOn, ref.read(cartProvider))) return say('تغيّرت السلة. اطلب اقتراحًا جديدًا.',link:'cart');
    final raw = await readLiveCatalog(proposed.map((i)=>i.product.id));
    if(!active || !identical(basedOn,ref.read(cartProvider))) return say('راجع السلة من جديد.',link:'cart');
    final fresh = {for(final row in raw)
      if(row['is_active']!=false && row['is_deleted']!=true)
        for(final item in _packs(ProductModel.fromMap(row))) item.cartKey:item};
    if(proposed.any((i)=>fresh[i.cartKey]?.unitPrice!=i.unitPrice ||
        fresh[i.cartKey]?.selectedUnit?.qty!=i.selectedUnit?.qty)) {
      return say('تغيّر سعر أو حجم عبوة. لم أعدّل السلة. اطلب اقتراحًا جديدًا.');
    }
    final basket = ref.read(cartProvider.notifier);
    final original = ref.read(cartProvider);
    for(final i in proposed) {
      final freshItem=fresh[i.cartKey]!;
      final old=original[i.cartKey];
      if(old!=null && (old.unitPrice!=freshItem.unitPrice || old.selectedUnit?.qty!=freshItem.selectedUnit?.qty)) {
        basket.undoAssistantEdit(ref.read(cartProvider),original);
        return say('تغيّرت أسعار السلة. راجعها قبل الإضافة.',link:'cart');
      }
      basket.addItem(freshItem.product,i.quantity,unit:freshItem.selectedUnit,variant:freshItem.selectedVariant);
      if (basket.quantityOf(i.cartKey)!=(old?.quantity??0)+i.quantity ||
          (spendingLimit!=null && (ref.read(cartTotalProvider)*100).round()>spendingLimit!)) {
        basket.undoAssistantEdit(ref.read(cartProvider),original);
        return say('تغيّر المتاح أو تجاوزت السلة الميزانية. لم أعتمد الإضافات.',link:'cart');
      }
    }
    before=original;
    after=ref.read(cartProvider);
    lastKey=proposed.last.cartKey;
    return say('جهزت السلة • ${ledgerMoney(ref.read(cartTotalProvider))} ر.ي قبل التوصيل. لم أرسل الطلب.',link:'cart');
  }

  Future<void> interpret(String raw) async {
    if (!s.own || s.offline || s.data['zazaCloud'] != true) return say('استخدم أوامر وصال المحلية الآن.');
    if (raw.length > 200 || RegExp(r'\d{6}').hasMatch(_normal(raw))) {
      return say('اكتب الأصناف من دون أرقام حسابات أو هواتف.');
    }
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('zazaIntent', options: HttpsCallableOptions(timeout: const Duration(seconds: 12)))
          .call({'text': raw, 'consent': 'openai-cart-once-v1'});
      if (!active) return;
      final data = obj(jsonDecode(jsonEncode(result.data)));
      final commands = rows(data['items']);
      if (commands.isEmpty || commands.length > 6) return say(_scopeReply);
      final safe = <_Instruction>[];
      for (final r in commands) {
        final name = _normal(r['name']?.toString() ?? '');
        final unit = _normal(r['unit']?.toString() ?? '');
        final count = val(r['quantity']);
        if (count < 1 || count > 99 || name.length < 2 ||
            !_normal(raw).contains(name) || !['كرتون','حبه','علبه',''].contains(unit)) {
          return say('لم أتأكد من الأصناف. اكتب الاسم والكمية من فضلك.');
        }
        safe.add(_Instruction('add', name, count, unit));
      }
      suggestions = safe;
      await say('هل هذا ما تقصده؟ لم تُضف أي بضاعة بعد.\n${safe.map((i)=>i.label).join('\n')}');
    } catch (_) {
      await say('الفهم الإضافي غير متاح الآن. تقدر تقول «ضيف كرتون حليب» أو تستخدم البحث.');
    }
  }

  Future<void> runCart({CartItem? choice, bool forceReview = false}) async {
    final cart = ref.read(cartProvider.notifier);
    await cart.ready;
    if (!active || !s.own) return;
    final snapshot = ref.read(cartProvider);
    final continuing = choice != null && identical(snapshot, after);
    final start = continuing ? before : snapshot;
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
      var candidates = first != null ? <CartItem>[first] : source.where((i) =>
          (cmd.unit.isEmpty || _normal(i.unitLabel) == cmd.unit) &&
          (cmd.name.isEmpty ? i.cartKey == lastKey : _matches(i, cmd.name))).take(9).toList();
      final explicit = first != null;
      first = null;
      if (candidates.isEmpty && !existing && RegExp(r'(^| )(صغير|كبير|وسط)( |$)').hasMatch(cmd.name)) {
        final brand = cmd.name.split(' ').where((w)=> !['صغير','كبير','وسط'].contains(w)).join(' ');
        if (brand.length >= 2) {
          candidates = source.where((i) => (cmd.unit.isEmpty || _normal(i.unitLabel)==cmd.unit) && _matches(i,brand)).take(9).toList();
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
      if (candidates.length > 1 || (forceReview && !explicit)) {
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
      before = start;
      after = ref.read(cartProvider);
    }
    if (choices.isNotEmpty) {
      return say('${notes.isEmpty ? '' : '${notes.join('\n')}\n'}أي عبوة تقصد؟ اختر باللمس أو قل الحجم.');
    }
    if (resolved.isEmpty && notes.isNotEmpty && heard.length < 200) cloudQuestion = heard;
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
}
