import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Device-local, opt-in. Protects every route including the merchant totals on
/// the home screen and a statement left open by the user.
class StorePrivacy extends StatefulWidget {
  final Widget child;
  const StorePrivacy({required this.child, super.key});
  @override
  State<StorePrivacy> createState() => _PrivacyState();
}

class _PrivacyState extends State<StorePrivacy> with WidgetsBindingObserver {
  static const _key = 'wissal_retail_screen_lock_v1';
  static const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));
  final auth = LocalAuthentication();
  bool loaded = false,
      enabled = false,
      locked = false,
      authenticating = false,
      failed = false;
  String issue = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final active = (await storage.read(key: _key)) == '1';
      if (!mounted) return;
      setState(() {
        enabled = active;
        locked = active;
        loaded = true;
        failed = false;
        issue = '';
      });
    } catch (_) {
      if (mounted)
        setState(() {
          failed = true;
          issue = 'تعذرت قراءة إعداد القفل. افتح الجهاز وأعد المحاولة.';
        });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (enabled &&
        !authenticating &&
        state == AppLifecycleState.paused &&
        mounted) setState(() => locked = true);
  }

  Future<bool> authenticate() async {
    if (authenticating) return false;
    setState(() => authenticating = true);
    try {
      final ok = await auth.authenticate(
          localizedReason: 'تأكيد الهوية لحماية دفتر الديون وأرصدة متجرك',
          options: const AuthenticationOptions(stickyAuth: true));
      if (ok && mounted)
        setState(() {
          locked = false;
          issue = '';
        });
      return ok;
    } catch (_) {
      if (mounted)
        setState(() => issue = 'تأكد من تفعيل قفل الشاشة على جهازك.');
      return false;
    } finally {
      if (mounted) setState(() => authenticating = false);
    }
  }

  Future<bool> toggle() async {
    if (!await authenticate() || !mounted) return false;
    try {
      await storage.write(key: _key, value: enabled ? '0' : '1');
      if (!mounted) return false;
      setState(() => enabled = !enabled);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final hide = !loaded || locked;
    return Stack(fit: StackFit.expand, children: [
      Offstage(
          offstage: hide,
          child: TickerMode(
              enabled: !hide,
              child: ExcludeFocus(excluding: hide, child: widget.child))),
      if (hide)
        Material(
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(26),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.lock_outline_rounded,
                          size: 58, color: Color(0xff0bb688)),
                      const SizedBox(height: 16),
                      if (!loaded && !failed)
                        const CircularProgressIndicator()
                      else ...[
                        Text(issue.isEmpty ? 'وصال مقفل' : issue,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                            onPressed: authenticating
                                ? null
                                : () {
                                    if (failed) {
                                      load();
                                    } else {
                                      authenticate();
                                    }
                                  },
                            icon: const Icon(Icons.fingerprint),
                            label: Text(failed
                                ? 'إعادة المحاولة'
                                : 'فتح ببصمة أو رمز الجهاز'))
                      ]
                    ]))))
    ]);
  }
}

class PrivacyButton extends StatelessWidget {
  const PrivacyButton({super.key});
  @override
  Widget build(BuildContext c) => IconButton(
      icon: const Icon(Icons.fingerprint),
      tooltip: 'خصوصية الدفتر',
      onPressed: () async {
        final p = c.findAncestorStateOfType<_PrivacyState>();
        if (p == null) return;
        final ok = await showDialog<bool>(
            context: c,
            builder: (ctx) => AlertDialog(
                    title: Text(
                        p.enabled ? 'إيقاف قفل وصال؟' : 'حماية الدفتر ووصال'),
                    content: const Text(
                        'يشمل قفل الجهاز جميع شاشات التطبيق لحماية أرصدة العملاء والملخصات عند العودة من الخلفية. يخص هذا الجهاز فقط.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(p.enabled ? 'إيقاف' : 'تفعيل'))
                    ]));
        if (ok != true || !p.mounted) return;
        final changed = await p.toggle();
        if (c.mounted)
          ScaffoldMessenger.of(c).showSnackBar(SnackBar(
              content: Text(changed
                  ? (p.enabled ? 'تم تفعيل القفل' : 'تم إيقاف القفل')
                  : 'لم يتغير الإعداد. تحقق من قفل جهازك.')));
      });
}
