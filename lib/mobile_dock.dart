part of 'main.dart';

class _MobileDock extends StatelessWidget {
  const _MobileDock({
    required this.tab,
    required this.select,
    required this.search,
    required this.toTop,
  });

  static const destinations = [(0, '首页'), (1, '分类'), (3, '我的')];
  final int tab;
  final ValueChanged<int> select;
  final VoidCallback search;
  final VoidCallback? toTop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (tab == 0) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                for (final (index, name) in destinations)
                  Expanded(
                    child: Semantics(
                      selected: index == 0,
                      button: true,
                      child: InkWell(
                        onTap: () => select(index),
                        child: Center(
                          child: label(
                            name,
                            preferences.tabIcons ? 16 : 14,
                            bold: index == 0,
                            color: index == 0 ? white : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    final dark = colors.brightness == Brightness.dark;
    final fg = colors.onSurface;
    final tint = colors.surfaceContainerHigh;
    final active = colors.primary;
    const diameter = 54.0;
    const spacing = 10.0;
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(36),
      color: tint.withValues(alpha: dark ? .84 : .88),
      border: Border.all(
        color: fg.withValues(alpha: dark ? .22 : .13),
        width: .75,
      ),
    );
    Widget surface(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: decoration.borderRadius,
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: DecoratedBox(decoration: decoration, child: child),
        ),
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 9),
          child: SizedBox(
            height: 56,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: toTop == null ? 0 : 1),
              duration: hgMotion(context, 250),
              curve: toTop == null
                  ? const Cubic(.22, 1.1, .4, 1.04)
                  : Curves.easeInOutCubic,
              child: surface(
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedAlign(
                        alignment: Alignment(tab == 3 ? 1 : tab - 1.0, 0),
                        curve: Curves.easeOutCubic,
                        duration: hgMotion(context, 240),
                        child: FractionallySizedBox(
                          widthFactor: 1 / 3,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              color: active,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final (index, name) in destinations)
                            Expanded(
                              child: Semantics(
                                selected: index == tab,
                                button: true,
                                child: InkResponse(
                                  onTap: () => select(index),
                                  containedInkWell: true,
                                  highlightShape: BoxShape.rectangle,
                                  borderRadius: BorderRadius.circular(28),
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 2,
                                        children: [
                                          if (preferences.tabIcons)
                                            Icon(
                                              nav[index == 3 ? 4 : index],
                                              size: 19,
                                              color: index == tab
                                                  ? colors.onPrimary
                                                  : fg,
                                            ),
                                          label(
                                            name,
                                            preferences.tabIcons ? 11.5 : 14,
                                            bold: index == tab,
                                            color: index == tab
                                                ? colors.onPrimary
                                                : fg,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              builder: (context, progress, capsule) {
                final t = progress.clamp(0.0, 1.0);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (t < 1)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: 0,
                        right: diameter + spacing,
                        child: IgnorePointer(
                          ignoring: toTop != null,
                          child: ExcludeSemantics(
                            excluding: toTop != null,
                            child: Transform.translate(
                              offset: Offset(
                                (diameter / 2 + spacing) * progress,
                                0,
                              ),
                              child: Transform.scale(
                                alignment: Alignment.centerRight,
                                scaleX: 1 - progress,
                                scaleY: 1 - .38 * t * t,
                                child: Opacity(
                                  opacity: 1 - t * t,
                                  child: capsule,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: surface(
                        SizedBox.square(
                          dimension: diameter,
                          child: IconButton(
                            key: const ValueKey('dock-action'),
                            tooltip: toTop == null ? '搜索' : '回到顶部',
                            onPressed: toTop ?? search,
                            icon: CustomPaint(
                              size: const Size.square(25),
                              painter: _SearchArrow(fg, t),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The lens opens into the two arms of the arrow. Its handle rotates into
/// the shaft, keeping a single continuous stroke through both states.
class _SearchArrow extends CustomPainter {
  const _SearchArrow(this.color, this.t);
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.scale(size.width / 24);
    canvas.translate(12, 12);
    canvas.rotate((t - 1) * math.pi / 4);
    final y = lerpDouble(-9.25, -8, t)!;
    final bottom = lerpDouble(4.75, -1.5, t)!;
    final x = 6.5 * t;
    for (final side in [-1, 1]) {
      final dx = side * lerpDouble(7, 3.25, t)!;
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..cubicTo(
            side * lerpDouble(3.87, 1, t)!,
            y + t,
            dx,
            lerpDouble(-6.12, -6, t)!,
            dx,
            lerpDouble(-2.25, -4.75, t)!,
          )
          ..cubicTo(
            side * lerpDouble(7, 4.4, t)!,
            lerpDouble(1.62, -3.6, t)!,
            side * lerpDouble(3.87, 5.5, t)!,
            bottom - t,
            side * x,
            bottom,
          ),
        paint,
      );
    }
    canvas.drawLine(
      Offset(0, lerpDouble(4.75, -8, t)!),
      Offset(0, lerpDouble(11, 8, t)!),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SearchArrow oldDelegate) =>
      t != oldDelegate.t || color != oldDelegate.color;
}
