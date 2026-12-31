part of 'main.dart';

class MobilePlayer extends StatefulWidget {
  const MobilePlayer({
    super.key,
    required this.index,
    this.onMore,
    this.onSearch,
    this.onClean,
  });
  final int index;
  final ValueChanged<bool>? onClean;
  final VoidCallback? onMore, onSearch;
  @override
  State<MobilePlayer> createState() => _MobilePlayerState();
}

class _MobilePlayerState extends State<MobilePlayer> {
  bool paused = false,
      muted = false,
      favorite = false,
      locked = false,
      fill = false;
  int episode = 3;
  double progress = .28, speed = 1;
  String get title => _films[widget.index];
  String clock(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  void rotate(bool wide) {
    SystemChrome.setPreferredOrientations(
      wide
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp],
    );
    SystemChrome.setEnabledSystemUIMode(
      wide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  @override
  void dispose() {
    if (widget.onMore == null) {
      SystemChrome.setPreferredOrientations([]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void episodes() => showHGSheet<void>(
    context: context,
    builder: (ctx) {
      final fg = Theme.of(ctx).colorScheme.onSurface;
      final bg = Theme.of(ctx).colorScheme.surface;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              label('选集 · 全 12 集', 19, bold: true),
              gap,
              GridView.extent(
                maxCrossAxisExtent: 92,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisExtent: 48,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (int i = 1; i <= 12; i++)
                    button(
                      Center(
                        child: label('$i', 16, color: i == episode ? bg : fg),
                      ),
                      () {
                        setState(() {
                          episode = i;
                          progress = 0;
                        });
                        Navigator.pop(ctx);
                      },
                      fill: i == episode ? fg : fg.withValues(alpha: .07),
                      radius: 14,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget control(IconData data, VoidCallback tap, String text) =>
      icon(data, tap, text, color: white, size: 22);
  Widget get volume => control(
    muted ? LucideIcons.volumeX : LucideIcons.volume2,
    () => setState(() => muted = !muted),
    '音量',
  );
  Widget get slider => SliderTheme(
    data: SliderThemeData(
      trackHeight: 3,
      overlayShape: SliderComponentShape.noOverlay,
      thumbShape: SliderComponentShape.noThumb,
    ),
    child: Slider(
      padding: const EdgeInsets.symmetric(vertical: 10),
      activeColor: white,
      inactiveColor: Colors.white30,
      value: progress,
      onChanged: (v) => setState(() => progress = v),
    ),
  );
  void toggle() => setState(() => paused = !paused);
  bool clean = false, holding = false, pinned = false, seeking = false;
  double previousRate = 1;
  Widget surface(Widget frame) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: locked
        ? null
        : () {
            setState(() => clean = !clean);
            widget.onClean?.call(clean);
          },
    onDoubleTap: locked ? null : toggle,
    onHorizontalDragUpdate: locked
        ? null
        : (d) => setState(() {
            seeking = true;
            progress = (progress + d.delta.dx / context.size!.width).clamp(
              0,
              1,
            );
          }),
    onHorizontalDragEnd: (_) => setState(() => seeking = false),
    onHorizontalDragCancel: () => setState(() => seeking = false),
    onLongPressStart: locked
        ? null
        : (_) => setState(() {
            holding = true;
            if (!pinned) previousRate = speed;
            pinned = false;
            speed = 2;
          }),
    onLongPressMoveUpdate: (d) =>
        setState(() => pinned = d.offsetFromOrigin.dy < -56),
    onLongPressEnd: (_) => releaseSpeed(),
    onLongPressCancel: () {
      if (holding) releaseSpeed();
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        frame,
        if (holding || pinned || seeking)
          Align(
            alignment: const Alignment(0, -.55),
            child: button(
              label(
                seeking
                    ? clock((progress * 1800).round())
                    : pinned
                    ? '2× · 点击恢复'
                    : '2× 快进',
                15,
                color: white,
                bold: true,
              ),
              () {
                setState(() {
                  pinned = false;
                  speed = previousRate;
                });
              },
              fill: Colors.black54,
              pad: 10,
              radius: 22,
            ),
          ),
      ],
    ),
  );
  void releaseSpeed() {
    if (!holding && !pinned) return;
    setState(() {
      holding = false;
      if (!pinned) speed = previousRate;
    });
  }

  Widget home() => ClipRRect(
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(23)),
    child: Stack(
      fit: StackFit.expand,
      children: [
        surface(
          widget.index == 0
              ? art('train', 24, 127, 592, 761, board: _train)
              : _poster(widget.index),
        ),
        if (!clean) ...[
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black45,
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black87,
                  ],
                  stops: [0, .23, .58, 1],
                ),
              ),
            ),
          ),
          if (paused) Center(child: control(LucideIcons.play, toggle, '播放')),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 5,
            left: 17,
            right: 10,
            child: Row(
              children: [
                AbsorbPointer(
                  key: widget.index == 0 ? Startup.target(context) : null,
                  child: _logo(white),
                ),
                const Spacer(),
                control(LucideIcons.search, widget.onSearch!, '搜索'),
              ],
            ),
          ),
          Positioned(
            bottom: 3,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: button(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label(title, 25, bold: true, color: white),
                            const SizedBox(height: 3),
                            label('第 $episode 集 · 夏日来信', 14, color: white),
                          ],
                        ),
                        widget.onMore!,
                        hint: '看更多',
                      ),
                    ),
                    volume,
                    control(
                      favorite ? Icons.star : LucideIcons.star,
                      () => setState(() => favorite = !favorite),
                      '收藏',
                    ),
                    control(LucideIcons.info, widget.onMore!, '详情'),
                  ],
                ),
                const SizedBox(height: 14),
                button(
                  Row(
                    children: [
                      const Icon(
                        LucideIcons.tvMinimalPlay,
                        color: white,
                        size: 20,
                      ),
                      gap,
                      label('全屏观看', 15, color: white),
                      const Spacer(),
                      const Icon(
                        LucideIcons.chevronRight,
                        color: white,
                        size: 18,
                      ),
                    ],
                  ),
                  widget.onMore!,
                  pad: 11,
                  fill: Colors.white12,
                  radius: 14,
                ),
                const SizedBox(height: 6),
                slider,
              ],
            ),
          ),
        ],
      ],
    ),
  );
  Widget fullscreen() {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final expand = button(
      label(fill ? '原始比例' : '放大铺满', 14, bold: true, color: white),
      () => setState(() => fill = !fill),
      pad: 12,
      fill: Colors.black45,
      radius: 25,
    );
    final lock = control(
      locked ? LucideIcons.lock : LucideIcons.lockOpen,
      () => setState(() => locked = !locked),
      '锁定',
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (wide) lock else volume,
        control(LucideIcons.list, episodes, '选集'),
        button(
          label('$speed×', 14, color: white),
          () => setState(() => speed = speed == 2 ? 1 : speed + .5),
          pad: 9,
        ),
        if (wide) control(LucideIcons.minimize, () => rotate(false), '退出横屏'),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        control(
          LucideIcons.rotateCcw,
          () => setState(() => progress = math.max(0, progress - 5 / 1800)),
          '后退 5 秒',
        ),
        control(paused ? LucideIcons.play : LucideIcons.pause, toggle, '播放暂停'),
        control(
          LucideIcons.rotateCw,
          () => setState(() => progress = math.min(1, progress + 5 / 1800)),
          '前进 5 秒',
        ),
      ],
    );
    final bar = Row(
      children: [
        label(clock((progress * 1800).round()), 13, color: white),
        const SizedBox(width: 10),
        Expanded(child: slider),
        const SizedBox(width: 10),
        label('30:00', 13, color: white),
      ],
    );
    final frame = widget.index == 0 ? cover(0) : _poster(widget.index);
    return PopScope(
      canPop: !wide,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) rotate(false);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              surface(
                fill
                    ? frame
                    : Center(
                        child: AspectRatio(aspectRatio: 16 / 9, child: frame),
                      ),
              ),
              if (!clean) ...[
                if (wide || fill)
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black54,
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black54,
                          ],
                          stops: [0, .28, .72, 1],
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: locked
                        ? Align(alignment: Alignment.centerLeft, child: lock)
                        : Column(
                            children: [
                              Row(
                                children: [
                                  if (wide)
                                    expand
                                  else ...[
                                    control(
                                      LucideIcons.chevronLeft,
                                      () => Navigator.pop(context),
                                      '返回',
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          label(
                                            title,
                                            17,
                                            bold: true,
                                            color: white,
                                          ),
                                          label(
                                            'HD / 第 $episode 集',
                                            13,
                                            color: Colors.white60,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (wide) const Spacer(),
                                  actions,
                                ],
                              ),
                              const Spacer(),
                              if (wide)
                                Row(
                                  children: [
                                    controls,
                                    Expanded(child: bar),
                                    volume,
                                  ],
                                )
                              else ...[
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    expand,
                                    button(
                                      label('⛶  横屏全屏', 15, color: white),
                                      () => rotate(true),
                                      pad: 12,
                                    ),
                                  ],
                                ),
                                gap,
                                bar,
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    lock,
                                    controls,
                                    control(
                                      LucideIcons.maximize,
                                      () => rotate(true),
                                      '横屏',
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.onMore == null ? fullscreen() : home();
}
