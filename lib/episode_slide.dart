part of 'main.dart';

// Keep the motion alive when the keyed player is replaced, without keeping
// the previous playback session alive.
class EpisodeSlide extends StatefulWidget {
  const EpisodeSlide({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  static Widget surface(
    BuildContext context,
    Widget child,
    Future<bool?> Function(int) change,
  ) {
    final motion = context.findAncestorStateOfType<_EpisodeSlideState>()!;
    return Listener(
      onPointerCancel: (_) => motion.cancel(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: motion.start,
        onVerticalDragUpdate: motion.drag,
        onVerticalDragEnd: (_) => motion.end(change),
        onVerticalDragCancel: motion.cancel,
        child: child,
      ),
    );
  }

  @override
  State<EpisodeSlide> createState() => _EpisodeSlideState();
}

class _EpisodeSlideState extends State<EpisodeSlide>
    with SingleTickerProviderStateMixin {
  late final offset = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  double? distance;
  int pending = 0;

  @override
  void dispose() {
    offset.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(EpisodeSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        widget.child.key != oldWidget.child.key) {
      distance = null;
      if (widget.enabled &&
          pending != 0 &&
          !MediaQuery.disableAnimationsOf(context)) {
        offset.value += pending;
        settle(0, 240);
      } else {
        offset.value = 0;
      }
      pending = 0;
    }
  }

  void start(DragStartDetails details) {
    if (pending != 0) return;
    offset.stop();
    distance = 0;
  }

  void drag(DragUpdateDetails details) {
    if (distance == null) return;
    distance = distance! + details.primaryDelta!;
    offset.value += details.primaryDelta! / context.size!.height;
  }

  void settle(double to, int ms) {
    offset.animateTo(
      to,
      duration: hgMotion(context, ms),
      curve: Curves.easeOutCubic,
    );
  }

  void cancel() {
    if (distance == null) return;
    distance = null;
    settle(0, 190);
  }

  Future<void> end(Future<bool?> Function(int) change) async {
    final pixels = distance;
    if (pixels == null) return;
    if (pixels.abs() < 48) {
      cancel();
      return;
    }
    distance = null;
    final direction = pixels < 0 ? 1 : -1;
    final key = widget.child.key;
    setState(() => pending = direction);
    settle(-direction * math.max(.7, offset.value.abs()), 220);
    final changed = await change(direction);
    if (!mounted ||
        widget.child.key != key ||
        pending == 0 ||
        changed == true) {
      return;
    }
    setState(() => pending = 0);
    settle(0, 230);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: offset,
    child: widget.child,
    builder: (context, child) {
      final dy = offset.value;
      final next = dy < 0;
      return ClipRect(
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (dy != 0 && (pending != 0 || distance != null))
                Align(
                  alignment: Alignment(0, next ? 1 + dy : -1 + dy),
                  child: Opacity(
                    opacity: (dy.abs() * 8).clamp(0.0, 1.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (pending != 0)
                          const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: white,
                            ),
                          )
                        else
                          Icon(
                            next ? LucideIcons.arrowUp : LucideIcons.arrowDown,
                            size: 18,
                            color: Colors.white70,
                          ),
                        Text(
                          next ? '下一集' : '上一集',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            decoration: TextDecoration.none,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              FractionalTranslation(translation: Offset(0, dy), child: child),
            ],
          ),
        ),
      );
    },
  );
}
