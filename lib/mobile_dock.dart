part of 'main.dart';

class _MobileDock extends StatefulWidget {
  const _MobileDock({
    required this.tab,
    required this.morph,
    required this.select,
    required this.search,
    required this.toTop,
  });

  static const destinations = [(0, '首页'), (1, '分类'), (3, '我的')];
  final int tab;
  final double morph;
  final ValueChanged<int> select;
  final VoidCallback search;
  final VoidCallback? toTop;

  @override
  State<_MobileDock> createState() => _MobileDockState();
}

class _MobileDockState extends State<_MobileDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _indicator = AnimationController.unbounded(
    vsync: this,
    value: _slotOf(widget.tab).toDouble(),
  );
  bool _dragging = false;
  int _dragTarget = 0;

  static int _slotOf(int tab) => switch (tab) {
    0 => 0,
    1 => 1,
    _ => 2,
  };

  static double _rubberBand(double value, double min, double max) {
    if (value < min) return min - (min - value) * .28;
    if (value > max) return max + (value - max) * .28;
    return value;
  }

  void _springTo(double target, {double? velocity}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _indicator.value = target;
      return;
    }
    _indicator.animateWith(
      SpringSimulation(
        HGSpring.snappy,
        _indicator.value,
        target,
        velocity ?? _indicator.velocity,
      ),
    );
  }

  @override
  void didUpdateWidget(_MobileDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab && !_dragging) {
      _springTo(_slotOf(widget.tab).toDouble());
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final fg = colors.onSurface;
    final tint = colors.surfaceContainerHigh;
    final active = colors.primary;
    final morph = widget.morph;
    final tab = widget.tab;
    final toTop = widget.toTop;
    const diameter = 56.0;
    const spacing = 10.0;
    final glass = LiquidGlassScope.of(context);
    const shadows = [
      BoxShadow(color: Colors.black12, blurRadius: 16, offset: Offset(0, 5)),
    ];
    Widget fade(double opacity, Widget child) => glass
        ? LiquidGlassFade(
            opacity: AlwaysStoppedAnimation(opacity),
            child: child,
          )
        : Opacity(opacity: opacity, child: child);

    Widget surface(Widget child, BorderRadius radius) {
      if (glass) {
        return LiquidGlass(
          borderRadius: radius,
          style: LiquidGlassStyle(
            tint: colors.surface.withValues(alpha: dark ? .48 : .58),
            contrast: dark ? -.4 : .4,
            blur: 0,
            haze: .72,
            hazeBlur: 15.6,
            saturation: dark ? 1.925 : 2.1,
            rim: dark ? .35 : .6,
            hairline: dark ? 0 : .35,
          ),
          shadows: shadows,
          child: child,
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                color: tint.withValues(alpha: dark ? .84 : .88),
                border: Border.all(
                  color: fg.withValues(alpha: dark ? .22 : .13),
                  width: .75,
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    final radius = BorderRadius.circular(30 * morph);
    final pillFill = dark
        ? Colors.white.withValues(alpha: .16 * morph)
        : Colors.white.withValues(alpha: .76 * morph);
    final pillBorder = dark
        ? Colors.white.withValues(alpha: .18 * morph)
        : Colors.white.withValues(alpha: .9 * morph);

    Widget destination(int slot, int index, String name) {
      final selected = _dragging ? slot == _dragTarget : index == tab;
      final color = Color.lerp(
        index == 0 ? white : Colors.white70,
        selected ? active : fg.withValues(alpha: .78),
        morph,
      );
      return Expanded(
        child: Semantics(
          selected: index == tab,
          button: true,
          child: InkWell(
            onTap: () {
              if (index != tab) HapticFeedback.selectionClick();
              widget.select(index);
            },
            borderRadius: radius,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2 * morph,
                  children: [
                    if (preferences.tabIcons && morph > 0)
                      Icon(
                        nav[index == 3 ? 4 : index],
                        size: 19 * morph,
                        color: color,
                      ),
                    label(
                      name,
                      preferences.tabIcons ? lerpDouble(16, 11.5, morph)! : 14,
                      bold: selected,
                      color: color,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 9) * morph,
          child: SizedBox(
            height: 48 + 12 * morph,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: toTop == null ? 0 : 1),
              duration: hgMotion(context, 250),
              curve: toTop == null
                  ? const Cubic(.22, 1.1, .4, 1.04)
                  : Curves.easeInOutCubic,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final trackWidth = math.max(1.0, constraints.maxWidth - 10 * morph);
                  final slotWidth = trackWidth / 3;
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: morph < .5
                        ? null
                        : (_) {
                            _indicator.stop();
                            setState(() {
                              _dragging = true;
                              _dragTarget = _slotOf(tab);
                            });
                          },
                    onHorizontalDragUpdate: morph < .5
                        ? null
                        : (details) {
                            final next = _rubberBand(
                              _indicator.value + details.delta.dx / slotWidth,
                              0,
                              2,
                            );
                            _indicator.value = next;
                            final snapped = next.round().clamp(0, 2);
                            if (snapped != _dragTarget) {
                              HapticFeedback.selectionClick();
                              setState(() => _dragTarget = snapped);
                            }
                          },
                    onHorizontalDragEnd: morph < .5
                        ? null
                        : (details) {
                            final snapped = _indicator.value.round().clamp(0, 2);
                            final targetTab = _MobileDock.destinations[snapped].$1;
                            setState(() => _dragging = false);
                            _springTo(
                              snapped.toDouble(),
                              velocity: details.velocity.pixelsPerSecond.dx / slotWidth,
                            );
                            if (targetTab != tab) widget.select(targetTab);
                          },
                    onHorizontalDragCancel: () {
                      if (!_dragging) return;
                      setState(() => _dragging = false);
                      _springTo(_slotOf(tab).toDouble());
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            color: Colors.black.withValues(alpha: 1 - morph),
                          ),
                          child: morph == 0
                              ? null
                              : fade(morph, surface(const SizedBox.expand(), radius)),
                        ),
                        Padding(
                          padding: EdgeInsets.all(5 * morph),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (morph > 0)
                                AnimatedBuilder(
                                  animation: _indicator,
                                  builder: (_, child) {
                                    final pos = _indicator.value;
                                    final speed = _dragging
                                        ? (pos - pos.round()).abs() * .16
                                        : (_indicator.velocity.abs() * .018).clamp(0.0, .14);
                                    final sx = 1 + speed;
                                    final sy = 1 - speed * .35;
                                    return Align(
                                      alignment: Alignment((pos - 1.0), 0),
                                      child: FractionallySizedBox(
                                        widthFactor: 1 / 3,
                                        heightFactor: 1,
                                        child: Transform.scale(
                                          scaleX: sx,
                                          scaleY: sy,
                                          child: child,
                                        ),
                                      ),
                                    );
                                  },
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(25 * morph),
                                      color: pillFill,
                                      border: Border.all(
                                        color: pillBorder,
                                        width: .75,
                                      ),
                                      boxShadow: dark
                                          ? null
                                          : [
                                              BoxShadow(
                                                color: colors.primary.withValues(
                                                  alpha: .08 * morph,
                                                ),
                                                blurRadius: 8,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                    ),
                                  ),
                                ),
                              Row(
                                children: [
                                  for (final (slot, (index, name))
                                      in _MobileDock.destinations.indexed)
                                    destination(slot, index, name),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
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
                        right: (diameter + spacing) * morph,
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
                                child: fade(1 - t * t, capsule!),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (morph > 0)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Transform.scale(
                          alignment: Alignment.centerRight,
                          scale: morph,
                          child: fade(
                            morph,
                            surface(
                              SizedBox.square(
                                dimension: diameter,
                                child: IconButton(
                                  key: const ValueKey('dock-action'),
                                  tooltip: toTop == null ? '搜索' : '回到顶部',
                                  onPressed: tab == 0 ? null : toTop ?? widget.search,
                                  icon: CustomPaint(
                                    size: const Size.square(25),
                                    painter: _SearchArrow(fg, t),
                                  ),
                                ),
                              ),
                              BorderRadius.circular(diameter / 2),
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
