import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

class HGPress extends StatefulWidget {
  const HGPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = HGRadius.control,
    this.shape,
    this.fill,
    this.hoverFill,
    this.pressScale = .97,
    this.hoverScale = 1,
    this.padding = EdgeInsets.zero,
    this.tooltip,
    this.haptic = false,
    this.border,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final ShapeBorder? shape;
  final Color? fill;
  final Color? hoverFill;
  final double pressScale;
  final double hoverScale;
  final EdgeInsetsGeometry padding;
  final String? tooltip;
  final bool haptic;
  final BorderSide? border;

  @override
  State<HGPress> createState() => _HGPressState();
}

class _HGPressState extends State<HGPress> {
  bool _hovered = false;
  bool _pressed = false;
  Timer? _delay;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  void _setPressed(bool value) {
    _delay?.cancel();
    _delay = null;
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleDown(TapDownDetails _) {
    if (!_enabled) return;
    final inScrollable = Scrollable.maybeOf(context) != null;
    if (inScrollable) {
      _delay?.cancel();
      _delay = Timer(const Duration(milliseconds: 90), () {
        if (mounted) setState(() => _pressed = true);
      });
    } else {
      _setPressed(true);
    }
  }

  void _handleTap() {
    if (widget.haptic) HapticFeedback.selectionClick();
    widget.onTap?.call();
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final baseFill = widget.fill ?? Colors.transparent;
    final hoverOverlay =
        widget.hoverFill ??
        scheme.onSurface.withValues(alpha: dark ? .075 : .048);
    final pressOverlay = scheme.onSurface.withValues(alpha: dark ? .11 : .08);

    Color surfaceColor = baseFill;
    if (_enabled) {
      if (_pressed) {
        surfaceColor = Color.alphaBlend(pressOverlay, baseFill);
      } else if (_hovered) {
        surfaceColor = Color.alphaBlend(hoverOverlay, baseFill);
      }
    }

    final scale = !_enabled || reduce
        ? 1.0
        : _pressed
        ? widget.pressScale
        : _hovered
        ? widget.hoverScale
        : 1.0;

    final effectiveShape =
        widget.shape ??
        hgShape(widget.radius, side: widget.border ?? BorderSide.none);

    Widget content = AnimatedScale(
      scale: scale,
      duration: reduce
          ? Duration.zero
          : Duration(milliseconds: _pressed ? 95 : 190),
      curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        decoration: ShapeDecoration(color: surfaceColor, shape: effectiveShape),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: effectiveShape,
            splashFactory: NoSplash.splashFactory,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            onHover: _enabled
                ? (value) {
                    if (_hovered != value) setState(() => _hovered = value);
                  }
                : null,
            onTapDown: _enabled ? _handleDown : null,
            onTapUp: _enabled ? (_) => _setPressed(false) : null,
            onTapCancel: _enabled ? () => _setPressed(false) : null,
            onTap: widget.onTap != null ? _handleTap : null,
            onLongPress: widget.onLongPress,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      content = Tooltip(message: widget.tooltip!, child: content);
    }
    return content;
  }
}
