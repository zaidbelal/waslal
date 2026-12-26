part of 'shop.dart';

class WissalLensButton extends StatelessWidget {
  const WissalLensButton({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      child: Transform.translate(
        offset: const Offset(0, -5),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Semantics(
            label: 'عدسة وصال، مسح صنف أو بيع متواصل',
            button: true,
            child: Material(
              color: pine, elevation: 5, shadowColor: pine.withValues(alpha: .48),
              shape: const CircleBorder(), clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  go(context, 'lens');
                },
                child: Ink(
                  height: 48, width: 48,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(begin: Alignment.topRight,
                      end: Alignment.bottomLeft, colors: [Color(0xff0aa678), pine]),
                  ),
                  child: const Icon(Icons.qr_code_scanner_rounded, size: 29, color: Colors.white),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Flexible(child: ExcludeSemantics(child: FittedBox(
            child: Text('عدسة وصال', style: TextStyle(
              color: context.isDark ? mint : pine, fontSize: 11, fontWeight: FontWeight.w800)),
          ))),
        ]),
      ),
    );
  }
}

// Removing this widget releases the camera for product details, search and
// checkout. A frame containing different codes never chooses one at random.
class _LensCamera extends StatefulWidget {
  final ValueChanged<String> onRead;
  const _LensCamera({required this.onRead});

  @override
  State<_LensCamera> createState() => _LensCameraState();
}

class _LensCameraState extends State<_LensCamera> {
  final controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 300,
    returnImage: false,
    facing: CameraFacing.back,
  );
  bool multiple = false;
  Timer? hideMessage;

  @override
  void dispose() {
    hideMessage?.cancel();
    controller.dispose();
    super.dispose();
  }

  void detect(BarcodeCapture capture) {
    if (!mounted || !TickerMode.of(context) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final codes = <String>{
      for (final b in capture.barcodes)
        if ((b.rawValue ?? '').trim().isNotEmpty) digits(b.rawValue!),
    };
    if (codes.length > 1) {
      if (!multiple) setState(() => multiple = true);
      hideMessage?.cancel();
      hideMessage = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => multiple = false);
      });
      return;
    }
    if (codes.isEmpty) return;
    if (multiple) setState(() => multiple = false);
    widget.onRead(codes.single);
  }

  Future<void> toggleLight() async {
    try {
      await controller.toggleTorch();
    } catch (_) {
      if (mounted) toast(context, 'تعذّر تشغيل الإضاءة على هذا الجهاز.');
    }
  }

  @override
  Widget build(BuildContext c) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: ColoredBox(
        color: const Color(0xff102521),
        child: LayoutBuilder(builder: (context, size) {
          final frame = Rect.fromCenter(
            center: Offset(size.maxWidth / 2, size.maxHeight / 2),
            width: size.maxWidth * .81, height: size.maxHeight * .46,
          );
          return Stack(fit: StackFit.expand, children: [
            MobileScanner(
              controller: controller,
              scanWindow: frame,
              onDetect: detect,
              errorBuilder: (_, error, __) => Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 38),
                  child: Text(error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'فعّل إذن الكاميرا من الإعدادات أو ابحث يدويًا.'
                      : 'تعذّر تشغيل الكاميرا. استخدم البحث أو اكتب الباركود.',
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                ),
              ),
            ),
            IgnorePointer(child: CustomPaint(painter: _LensFrame(frame))),
            PositionedDirectional(top: 8, end: 8, child: AnimatedBuilder(
              animation: controller,
              builder: (ctx, _) {
                final state = controller.value.torchState;
                if (state == TorchState.unavailable) return const SizedBox.shrink();
                final on = state == TorchState.on;
                return IconButton(
                  tooltip: on ? 'إطفاء الضوء' : 'تشغيل الضوء',
                  style: IconButton.styleFrom(backgroundColor: Colors.black45, foregroundColor: Colors.white),
                  icon: Icon(on ? Icons.flash_on_rounded : Icons.flash_off_rounded),
                  onPressed: toggleLight,
                );
              },
            )),
            Positioned(bottom: 12, left: 10, right: 10, child: Text(
              multiple ? 'ضع باركودًا واحدًا داخل الإطار' : 'وجّه العدسة نحو الباركود',
              textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: multiple ? gold : Colors.white,
                  fontWeight: FontWeight.w700, fontSize: 13),
            )),
          ]);
        }),
      ),
    );
  }
}

class _LensFrame extends CustomPainter {
  final Rect frame;
  const _LensFrame(this.frame);

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(frame, const Radius.circular(16));
    final mask = Path()..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)..addRRect(hole);
    canvas.drawPath(mask, Paint()..color = const Color(0x88041311));
    final edge = Paint()..color = const Color(0xff58e5b3)
      ..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeWidth = 3.5;
    for (final corner in [frame.topLeft, frame.topRight, frame.bottomLeft, frame.bottomRight]) {
      final x = corner.dx == frame.left ? 1.0 : -1.0;
      final y = corner.dy == frame.top ? 1.0 : -1.0;
      canvas.drawPath(Path()
        ..moveTo(corner.dx + 30*x, corner.dy)
        ..lineTo(corner.dx + 16*x, corner.dy)
        ..quadraticBezierTo(corner.dx, corner.dy, corner.dx, corner.dy + 16*y)
        ..lineTo(corner.dx, corner.dy + 30*y), edge);
    }
  }

  @override
  bool shouldRepaint(_LensFrame oldDelegate) => oldDelegate.frame != frame;
}
