part of 'main.dart';

// Pen centre lines in the original SVG's 220 × 62 viewBox, in path order.
class Signature {
  static const strokes = [
    'M4 20 Q18 6 31 7 L8 54 M61 2 L39 47 Q37 55 52 45',
    'M0 36 Q18 28 69 25',
    'M97 21 C112 -7 63 9 58 42 Q57 63 87 35 M73 32 L97 28 L81 55',
    'M122 2 L97 54 M99 50 Q140 2 125 40 Q115 65 145 34',
    'M152 21 Q124 79 170 23 M171 22 Q145 76 181 34',
    'M203 1 L177 54 M183 44 C208 10 223 31 199 48 Q190 54 182 47',
    'M79 60 Q136 53 211 59',
  ];
  final List<Path> shapes;
  final traces = [
    for (final d in strokes) parseSvgPathData(d).computeMetrics().toList(),
  ];
  late final length = traces
      .expand((m) => m)
      .fold<double>(0, (n, m) => n + m.length);
  Signature._(this.shapes);
  static Future<Signature> load() async {
    final svg = XmlDocument.parse(
      await rootBundle.loadString('assets/hghub.svg'),
    );
    final shapes = [
      for (final node in svg.findAllElements('path'))
        parseSvgPathData(node.getAttribute('d')!)
          ..fillType = PathFillType.evenOdd,
    ];
    assert(shapes.length == strokes.length);
    return Signature._(shapes);
  }
}

class Startup extends StatefulWidget {
  const Startup({super.key, required this.signature, required this.child});
  final Signature signature;
  final Widget child;
  static GlobalKey? target(BuildContext context) {
    final state = context.findAncestorStateOfType<_StartupState>();
    return state == null || state.controller.isCompleted ? null : state.target;
  }

  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> with SingleTickerProviderStateMixin {
  final target = GlobalKey();
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (Platform.isWindows) await window.invokeMethod<void>('waitForWindow');
      if (!mounted) return;
      await controller.forward();
      if (Platform.isWindows) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) FocusScope.of(context).nextFocus();
        });
      }
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        final t = controller.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: t < 1,
              child: AbsorbPointer(absorbing: t < 1, child: child),
            ),
            if (t < 1)
              AnnotatedRegion<SystemUiOverlayStyle>(
                value:
                    (dark
                            ? SystemUiOverlayStyle.light
                            : SystemUiOverlayStyle.dark)
                        .copyWith(
                          statusBarColor: Colors.transparent,
                          systemNavigationBarColor: dark ? Colors.black : white,
                          systemNavigationBarIconBrightness: dark
                              ? Brightness.light
                              : Brightness.dark,
                        ),
                child: CustomPaint(
                  painter: _IntroPainter(widget.signature, target, dark, t),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _IntroPainter extends CustomPainter {
  const _IntroPainter(this.signature, this.target, this.dark, this.t);
  final Signature signature;
  final GlobalKey target;
  final bool dark;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final fly = const Interval(
      .725,
      .96,
      curve: Curves.easeInOutCubic,
    ).transform(t);
    final fade = const Interval(.93, 1, curve: Curves.easeInOut).transform(t);
    canvas.drawColor(
      (dark ? Colors.black : white).withValues(alpha: 1 - fade),
      BlendMode.srcOver,
    );
    final w = math.min(340.0, size.width * .62);
    final start = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: w,
      height: w * 62 / 220,
    );
    var rect = start;
    final box = target.currentContext?.findRenderObject();
    if (fly > 0 && box is RenderBox) {
      final destination = Rect.fromPoints(
        box.localToGlobal(Offset.zero),
        box.localToGlobal(box.size.bottomRight(Offset.zero)),
      );
      rect = Rect.lerp(start, destination, fly)!;
    }
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.scale(rect.width / 220);
    final paint = Paint()
      ..color = Color.lerp(dark ? white : Colors.black, white, fade)!;
    double remaining = signature.length * math.min(1, t / .65);
    for (final (i, shape) in signature.shapes.indexed) {
      if (remaining <= 0) break;
      final metrics = signature.traces[i];
      final length = metrics.fold<double>(0, (n, m) => n + m.length);
      if (remaining >= length - .001) {
        canvas.drawPath(shape, paint);
        remaining -= length;
      } else {
        canvas.clipPath(shape);
        paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = i == 6 ? 8 : 16;
        for (final PathMetric metric in metrics) {
          if (remaining <= 0) break;
          canvas.drawPath(
            metric.extractPath(0, math.min(remaining, metric.length)),
            paint,
          );
          remaining -= metric.length;
        }
        break;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IntroPainter old) => t != old.t || dark != old.dark;
}
