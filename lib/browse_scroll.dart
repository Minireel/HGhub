import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'overlays.dart';

/// Only the outer vertical list controls the dock. Horizontal shelves, the
/// carousel and drag gestures on the player never participate.
class BrowseScroll extends StatefulWidget {
  const BrowseScroll({
    super.key,
    required this.child,
    this.dock,
    this.enabled = true,
    this.page,
  });

  final Widget child;
  final Widget Function(VoidCallback? toTop)? dock;
  final bool enabled;
  final Object? page;

  @override
  State<BrowseScroll> createState() => _BrowseScrollState();
}

class _BrowseScrollState extends State<BrowseScroll> {
  ScrollableState? target;
  bool collapsed = false;
  ScrollPosition? returning;
  double travel = 0;

  @override
  void didUpdateWidget(BrowseScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page || oldWidget.enabled != widget.enabled) {
      target = null;
      returning = null;
      travel = 0;
      collapsed = false;
    }
  }

  void display(bool compact) {
    if (collapsed == compact) return;
    setState(() {
      collapsed = compact;
      travel = 0;
    });
  }

  void observe(
    BuildContext? source,
    ScrollMetrics metrics,
    int depth, {
    double delta = 0,
    bool drag = false,
  }) {
    if (!widget.enabled ||
        depth != 0 ||
        metrics.axis != Axis.vertical ||
        source == null ||
        !source.mounted) {
      return;
    }
    final list = Scrollable.maybeOf(source);
    if (list == null) return;
    final offset = metrics.extentBefore;
    final changed = target != list;
    if (changed) {
      target = list;
      returning = null;
      travel = 0;
    }
    if (widget.dock == null) {
      display(offset > metrics.viewportDimension * .65);
      return;
    }
    if (drag) returning = null;
    if (offset <= 32 || changed) {
      display(offset > 104);
      travel = 0;
      return;
    }
    if (returning != null || metrics.outOfRange || delta == 0) return;
    if ((travel < 0) != (delta < 0)) travel = 0;
    travel += delta;
    if (collapsed && travel <= -48) {
      display(false);
    } else if (!collapsed && offset > 104 && travel >= 42) {
      display(true);
    }
  }

  Future<void> toTop() async {
    final list = target;
    if (list == null || !list.mounted) {
      display(false);
      return;
    }
    final position = list.position;
    returning = position;
    final duration = hgMotion(context, 360);
    if (duration == Duration.zero) {
      position.jumpTo(position.minScrollExtent);
    } else {
      await position.animateTo(
        position.minScrollExtent,
        duration: duration,
        curve: Curves.easeInOutCubic,
      );
    }
    if (mounted && returning == position) {
      returning = null;
      if (list.mounted && list.position.extentBefore <= 32) display(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dock = widget.dock;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            observe(n.context, n.metrics, n.depth);
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification) {
                observe(
                  n.context,
                  n.metrics,
                  n.depth,
                  delta: n.scrollDelta ?? 0,
                  drag: n.dragDetails != null,
                );
              }
              return false;
            },
            child: widget.child,
          ),
        ),
        if (dock != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: dock(collapsed ? toTop : null),
          )
        else
          Positioned(
            bottom: 20,
            right: 20,
            child: IgnorePointer(
              ignoring: !collapsed,
              child: AnimatedScale(
                scale: collapsed ? 1 : 0,
                duration: hgMotion(context, 200),
                curve: Curves.easeOutCubic,
                child: collapsed
                    ? Material(
                        shape: const CircleBorder(),
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHigh,
                        elevation: 4,
                        shadowColor: Colors.black38,
                        child: IconButton(
                          tooltip: '回到顶部',
                          onPressed: toTop,
                          icon: const Icon(LucideIcons.arrowUp, size: 20),
                        ),
                      )
                    : const SizedBox.square(dimension: 48),
              ),
            ),
          ),
      ],
    );
  }
}
