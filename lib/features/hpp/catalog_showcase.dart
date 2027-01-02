import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../skeleton.dart';
import '../../overlays.dart';
import '../../ui/ui.dart';

class CatalogHeader extends StatelessWidget {
  const CatalogHeader({
    super.key,
    this.names = const [],
    this.current = 0,
    this.select,
  });
  final List<String> names;
  final int current;
  final ValueChanged<int>? select;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
    child: Row(
      children: [
        const Text(
          '分类',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 24),
        if (names.isNotEmpty)
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: HGPress(
                tooltip: '切换片源',
                radius: 20,
                haptic: true,
                fill: HGSurface.card(context),
                border: BorderSide(
                  color: HGSurface.outline(context),
                  width: .6,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                onTap: () async {
                  final picked = await showSourcePickerSheet(
                    context: context,
                    title: '切换片源',
                    names: names,
                    current: current,
                  );
                  if (picked != null && picked != current) {
                    select?.call(picked);
                  }
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HGSourceMark(names[current], size: 22),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        names[current],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(LucideIcons.chevronDown, size: 15),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

ScrollBehavior _drag(BuildContext context) =>
    ScrollConfiguration.of(context).copyWith(
      scrollbars: false,
      dragDevices: {
        ...ScrollConfiguration.of(context).dragDevices,
        PointerDeviceKind.mouse,
      },
    );

class CatalogSlide {
  const CatalogSlide({
    required this.title,
    required this.image,
    required this.open,
    this.artwork,
    this.fallback,
  });
  final String title;
  final ImageProvider image;
  final ImageProvider? fallback;
  final Widget? artwork;
  final VoidCallback open;
}

class CatalogShowcase extends StatefulWidget {
  const CatalogShowcase({
    super.key,
    required this.compact,
    required this.header,
    required this.slides,
    this.loading = false,
  });
  final bool compact;
  final Widget header;
  final List<CatalogSlide> slides;
  final bool loading;

  @override
  State<CatalogShowcase> createState() => _CatalogShowcaseState();
}

class _CatalogShowcaseState extends State<CatalogShowcase>
    with WidgetsBindingObserver {
  static const origin = 1200;
  late final pages = PageController(
    initialPage: origin,
    viewportFraction: widget.compact ? .744 : .64,
    keepPage: false,
  );
  int page = origin;
  int get index => (page - origin) % widget.slides.length;
  final palette = <ImageProvider, Future<Color?>>{};
  ScrollPosition? vertical;
  Timer? rotation;
  bool active = false, paused = false, hovered = false, dragging = false;
  bool get visible =>
      vertical == null ||
      !vertical!.hasPixels ||
      vertical!.pixels < (widget.compact ? 156 : 270);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    paused = WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (vertical != scroll) {
      vertical?.removeListener(scrollChanged);
      vertical = scroll?..addListener(scrollChanged);
    }
    active =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    schedule();
  }

  @override
  void didUpdateWidget(CatalogShowcase old) {
    super.didUpdateWidget(old);
    if (widget.slides.length != old.slides.length) schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    paused = state != AppLifecycleState.resumed;
    schedule();
  }

  void scrollChanged() {
    if (!visible && rotation != null || visible && rotation == null) schedule();
  }

  void schedule() {
    rotation?.cancel();
    rotation = null;
    if (!active ||
        paused ||
        hovered ||
        dragging ||
        !visible ||
        widget.slides.length < 2) {
      return;
    }
    rotation = Timer(const Duration(seconds: 6), () {
      rotation = null;
      if (pages.hasClients && !pages.position.isScrollingNotifier.value) {
        go(page + 1);
      }
    });
  }

  void go(int next) {
    final duration = hgMotion(context, 420);
    if (duration == Duration.zero) {
      pages.jumpToPage(next);
    } else {
      pages.animateToPage(
        next,
        duration: duration,
        curve: Curves.easeInOutCubic,
      );
    }
    schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    vertical?.removeListener(scrollChanged);
    rotation?.cancel();
    pages.dispose();
    super.dispose();
  }

  Future<Color?> extract(ImageProvider image) async {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: image,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      );
      final tone = HSLColor.fromColor(scheme.primary);
      return tone.withLightness(.52).toColor();
    } on Exception {
      // A missing image must not prevent opening the title.
      return null;
    }
  }

  Widget ambience() {
    final slide = widget.slides[index];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FutureBuilder<Color?>(
      future: palette.putIfAbsent(slide.image, () => extract(slide.image)),
      builder: (_, snapshot) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: snapshot.data ?? Colors.transparent),
        duration: hgMotion(context, 430),
        builder: (_, color, _) => AnimatedBuilder(
          animation: vertical!,
          builder: (_, child) {
            final top = vertical!.hasPixels ? vertical!.pixels : 0.0;
            return Opacity(
              opacity: (1 - top / (widget.compact ? 176 : 300)).clamp(0.0, 1.0),
              child: child,
            );
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-.10, -.10),
                radius: .66,
                colors: [
                  (color ?? Colors.transparent).withValues(
                    alpha: (color?.a ?? 0) * (dark ? .68 : .35),
                  ),
                  (color ?? Colors.transparent).withValues(
                    alpha: (color?.a ?? 0) * (dark ? .26 : .12),
                  ),
                  Colors.transparent,
                ],
                stops: const [0, .56, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget card(CatalogSlide slide, int number) {
    final multi = widget.slides.length > 1;
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: const Center(child: Icon(LucideIcons.film, size: 30)),
    );
    final content = Material(
      borderRadius: BorderRadius.circular(widget.compact ? 13 : 20),
      clipBehavior: Clip.antiAlias,
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          slide.artwork ??
              Image(
                image: slide.image,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -.43),
                errorBuilder: (_, _, _) => slide.fallback == null
                    ? placeholder
                    : Image(
                        image: slide.fallback!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xb9000000)],
                stops: [.42, 1],
              ),
            ),
          ),
          if (number == page)
            Positioned(
              left: widget.compact ? 13 : 26,
              right: 14,
              bottom: widget.compact ? 10 : 20,
              child: Text(
                slide.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: widget.compact ? 20 : 29,
                  height: 1.28,
                  fontWeight: FontWeight.w700,
                  shadows: const [
                    Shadow(blurRadius: 12, color: Colors.black54),
                  ],
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.compact ? 13 : 20),
              side: const BorderSide(color: Colors.white30, width: .85),
            ),
            child: InkWell(
              onTap: () {
                if (number == page) {
                  slide.open();
                } else {
                  go(number);
                }
              },
            ),
          ),
        ],
      ),
    );
    if (!multi) return content;
    return AnimatedBuilder(
      animation: pages,
      child: content,
      builder: (_, child) {
        final offset =
            (number -
                    (pages.hasClients && pages.position.hasContentDimensions
                        ? pages.page!
                        : page))
                .clamp(-1.0, 1.0);
        final distance = offset.abs();
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, .0006)
          ..rotateY(-offset * .22)
          ..scaleByDouble(1 - .18 * distance, 1 - .24 * distance, 1, 1);
        return ExcludeSemantics(
          excluding: number != page,
          child: FractionalTranslation(
            translation: Offset(-offset * .09, 0),
            child: Transform(
              transform: matrix,
              alignment: Alignment.center,
              child: ImageFiltered(
                enabled: distance > .04,
                imageFilter: ImageFilter.blur(
                  sigmaX: distance * 1.3,
                  sigmaY: distance * 1.3,
                ),
                child: Opacity(opacity: 1 - .29 * distance, child: child),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget carousel(double width) {
    final slides = widget.slides;
    final multi = slides.length > 1;
    return MouseRegion(
      onEnter: (_) {
        hovered = true;
        schedule();
      },
      onExit: (_) {
        hovered = false;
        schedule();
      },
      child: Column(
        children: [
          SizedBox(
            height: _bannerHeight(width, widget.compact),
            child: !multi
                ? Center(
                    child: FractionallySizedBox(
                      widthFactor: widget.compact ? .93 : .82,
                      heightFactor: 1,
                      child: card(slides.first, page),
                    ),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: width * (widget.compact ? .046 : .026),
                        ),
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (rect) => const LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.black,
                              Colors.black,
                              Colors.transparent,
                            ],
                            stops: [0, .035, .965, 1],
                          ).createShader(rect),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (n) {
                              if (n is ScrollStartNotification ||
                                  n is ScrollEndNotification) {
                                dragging = n is ScrollStartNotification;
                                schedule();
                              }
                              return false;
                            },
                            child: PageView.builder(
                              controller: pages,
                              scrollBehavior: _drag(context),
                              onPageChanged: (i) => setState(() => page = i),
                              itemBuilder: (_, i) =>
                                  card(slides[(i - origin) % slides.length], i),
                            ),
                          ),
                        ),
                      ),
                      if (!widget.compact)
                        for (final side in [-1, 1])
                          Positioned(
                            left: side < 0 ? 23 : null,
                            right: side > 0 ? 23 : null,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black45,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: side < 0 ? '上一张' : '下一张',
                              onPressed: () => go(page + side),
                              icon: Icon(
                                side < 0
                                    ? LucideIcons.chevronLeft
                                    : LucideIcons.chevronRight,
                              ),
                            ),
                          ),
                    ],
                  ),
          ),
          if (multi)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (i, slide) in slides.indexed)
                  Semantics(
                    label: slide.title,
                    button: true,
                    selected: i == index,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => go(page + i - index),
                      child: SizedBox(
                        width: widget.compact ? 14 : 20,
                        height: widget.compact ? 24 : 31,
                        child: Center(
                          child: AnimatedContainer(
                            duration: hgMotion(context, 200),
                            width: 5.5,
                            height: 5.5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Theme.of(context).colorScheme.onSurface
                                  .withValues(alpha: i == index ? .98 : .34),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (widget.slides.isNotEmpty && vertical != null)
        Positioned.fill(child: IgnorePointer(child: ambience())),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.header,
          if (widget.slides.isNotEmpty)
            LayoutBuilder(builder: (_, box) => carousel(box.maxWidth))
          else if (widget.loading)
            _BannerSkeleton(compact: widget.compact),
        ],
      ),
    ],
  );
}

double _bannerHeight(double width, bool compact) =>
    (width * (compact ? .744 : .64) / (compact ? 2.2 : 2.25)).clamp(
      110.0,
      compact ? 236.0 : 360.0,
    );

class _BannerSkeleton extends StatelessWidget {
  const _BannerSkeleton({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 14 : 24,
        0,
        compact ? 14 : 24,
        compact ? 36 : 43,
      ),
      child: Skeleton(
        child: Bone(height: _bannerHeight(box.maxWidth, compact), radius: 18),
      ),
    ),
  );
}

class BrowseSkeleton extends StatelessWidget {
  const BrowseSkeleton({super.key, required this.compact, this.banner = true});
  final bool compact, banner;
  @override
  Widget build(BuildContext context) => ListView(
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    children: [
      if (banner) _BannerSkeleton(compact: compact),
      for (var i = 0; i < 3; i++) CatalogShelf.placeholder(compact: compact),
    ],
  );
}

class CatalogShelf extends StatefulWidget {
  const CatalogShelf({
    super.key,
    required this.compact,
    required this.title,
    required this.length,
    required VoidCallback this.open,
    required IndexedWidgetBuilder this.builder,
    this.empty,
    this.loading = false,
  });
  const CatalogShelf.placeholder({super.key, required this.compact})
    : loading = true,
      title = '',
      length = 0,
      open = null,
      builder = null,
      empty = null;

  final bool compact;
  final String title;
  final int length;
  final VoidCallback? open;
  final bool loading;
  final IndexedWidgetBuilder? builder;
  final Widget? empty;

  @override
  State<CatalogShelf> createState() => _CatalogShelfState();
}

class _CatalogShelfState extends State<CatalogShelf> {
  final controller = ScrollController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(int direction, double width) {
    final position = controller.position;
    final step = (position.viewportDimension / width).floor() * width;
    final target = (position.pixels + direction * step).clamp(
      0.0,
      position.maxScrollExtent,
    );
    final duration = hgMotion(context, 300);
    if (duration == Duration.zero) {
      controller.jumpTo(target);
    } else {
      controller.animateTo(
        target,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = widget.compact;
      final gutter = compact ? 14.0 : 24.0;
      final gap = compact ? 9.0 : 16.0;
      final width = compact
          ? (box.maxWidth * .264).clamp(86.0, 145.0)
          : ((box.maxWidth - 2 * gutter + gap) /
                        ((box.maxWidth - 2 * gutter + gap) / 172).round().clamp(
                          2,
                          12,
                        ) -
                    gap)
                .clamp(112.0, 205.0);
      final scaler = MediaQuery.textScalerOf(context);
      final height =
          width * 1.27 + scaler.scale(14) * 1.35 + scaler.scale(12) * 1.3 + 10;
      return Padding(
        padding: EdgeInsets.only(bottom: compact ? 11 : 26),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, compact ? 4 : 9),
              child: Row(
                children: [
                  if (widget.open == null)
                    SizedBox(
                      height: compact ? 42 : 46,
                      child: const Align(
                        alignment: Alignment.centerLeft,
                        child: Skeleton(child: Bone(width: 116, height: 18)),
                      ),
                    )
                  else
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: widget.open,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: compact ? 42 : 46,
                          ),
                          child: Row(
                            children: [
                              Flexible(
                                fit: compact ? FlexFit.tight : FlexFit.loose,
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact ? 19 : 21,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),

                              const Icon(LucideIcons.chevronRight, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (!compact &&
                      widget.length * (width + gap) >
                          box.maxWidth - 2 * gutter + gap + .5)
                    for (final side in [-1, 1])
                      IconButton(
                        tooltip: side < 0 ? '上一页' : '下一页',
                        onPressed: () => move(side, width + gap),
                        icon: Icon(
                          side < 0
                              ? LucideIcons.chevronLeft
                              : LucideIcons.chevronRight,
                          size: 19,
                        ),
                      ),
                ],
              ),
            ),
            if (widget.loading)
              SizedBox(
                height: height,
                child: Skeleton(
                  child: ListView.separated(
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    itemCount: (box.maxWidth / (width + gap)).ceil(),
                    separatorBuilder: (_, _) => SizedBox(width: gap),
                    itemBuilder: (_, _) => SizedBox(
                      width: width,
                      child: const PosterSkeleton(subtitle: true),
                    ),
                  ),
                ),
              )
            else
              SizedBox(
                height: widget.length == 0 ? math.min(height, 92) : height,
                child: widget.length == 0
                    ? widget.empty
                    : Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 0 : gutter,
                        ),
                        child: ScrollConfiguration(
                          behavior: _drag(context),
                          child: ListView.separated(
                            key: PageStorageKey(widget.key ?? widget.title),
                            controller: controller,
                            scrollDirection: Axis.horizontal,
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? gutter : 0,
                            ),
                            separatorBuilder: (_, _) => SizedBox(width: gap),
                            itemCount: widget.length,
                            itemBuilder: (context, i) => SizedBox(
                              width: width,
                              child: widget.builder!(context, i),
                            ),
                          ),
                        ),
                      ),
              ),
          ],
        ),
      );
    },
  );
}

class CatalogPoster extends StatelessWidget {
  const CatalogPoster({
    super.key,
    required this.title,
    required this.caption,
    required this.image,
    required this.open,
  });
  final String title;
  final String? caption;
  final Widget image;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => HGPress(
    onTap: open,
    radius: HGRadius.poster,
    pressScale: .97,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: hgShape(HGRadius.poster)),
            child: image,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            height: 1.35,
          ),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
        const SizedBox(height: 2),
        Text(
          caption ?? '',
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            height: 1.3,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
