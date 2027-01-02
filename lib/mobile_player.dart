part of 'main.dart';

class MobilePlayer extends StatefulWidget {
  const MobilePlayer({
    super.key,
    required this.index,
    this.onMore,
    this.onSearch,
    this.onClean,
    this.session,
    this.advance,
    this.source,
    this.full = false,
    this.nextWork,
    this.forcedLandscape = false,
    this.onForcedLandscapeChanged,
  });
  final int index;
  final ValueChanged<bool>? onClean;
  final VoidCallback? onMore, onSearch;
  final PlaybackSession? session;
  final Plugin? source;
  final bool full, forcedLandscape;
  final VoidCallback? nextWork;
  final ValueChanged<PlaybackSession>? advance;
  final ValueChanged<bool>? onForcedLandscapeChanged;
  @override
  State<MobilePlayer> createState() => _MobilePlayerState();
}

class _MobilePlayerState extends State<MobilePlayer> {
  LocalPlayback? playback;
  Plugin? plugin;
  @override
  void initState() {
    super.initState();
    if (widget.session case final session?) {
      playback = LocalPlayback(
        null,
        session,
        widget.advance,
        nextWork: widget.nextWork,
      )..addListener(refresh);
      plugin = widget.source;
      if (plugin == null) {
        session.host
            .list()
            .then((plugins) {
              if (!mounted) return;
              setState(() {
                plugin = plugins
                    .where((p) => p.id == session.key.plugin)
                    .firstOrNull;
              });
            })
            .catchError((Object error) => playback?.report(error));
      }
      if (widget.onMore != null) loadFavorite();
    }
  }

  void refresh() => setState(() {});

  @override
  void didUpdateWidget(MobilePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.full != widget.full) {
      clean = locked = false;
      if (!widget.full) {
        _orientation.restore();
      }
    }
    playback?.nextWork = widget.nextWork;
  }

  Future<void> loadFavorite({bool change = false}) async {
    final session = widget.session!;
    try {
      if (change) {
        await session.host.favorite(
          session.key.plugin,
          session.item,
          !favorite,
        );
      }
      final entry = await session.host.entry(
        session.key.plugin,
        session.key.media,
      );
      if (mounted) setState(() => favorite = entry?['favorite'] == true);
    } catch (error) {
      if (mounted) playback!.report(error);
    }
  }

  void seek(double value) {
    final current = playback;
    if (current == null) {
      setState(() => previewProgress = value);
      return;
    }
    final duration = current.player.state.duration;
    current.player.seek(duration * value).catchError(current.report);
  }

  void rate(double value) {
    final current = playback;
    if (current == null) {
      setState(() => previewSpeed = value);
    } else {
      current.player.setRate(value).catchError(current.report);
    }
  }

  void skip(int seconds) {
    final current = playback;
    if (current == null) {
      seek((progress + seconds / 1800).clamp(0.0, 1.0));
    } else {
      current.skip(seconds);
    }
  }

  bool paused = false,
      muted = false,
      favorite = false,
      locked = false,
      fill = false;
  int episode = 3;
  double previewProgress = .28, previewSpeed = 1;
  double get progress {
    final state = playback?.player.state;
    if (state == null) return previewProgress;
    return state.duration == Duration.zero
        ? 0
        : (state.position.inMilliseconds / state.duration.inMilliseconds).clamp(
            0.0,
            1.0,
          );
  }

  double get speed => playback?.player.state.rate ?? previewSpeed;
  int get seconds => playback?.player.state.duration.inSeconds ?? 1800;
  String get title => widget.session?.title ?? _films[widget.index];
  String clock(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  late final PlayerOrientation _orientation = PlayerOrientation(
    forcedLandscape: widget.forcedLandscape,
    onForcedLandscapeChanged: (value) {
      if (mounted) setState(() {});
      final callback = widget.onForcedLandscapeChanged;
      if (callback == null) return;
      if (value) {
        callback(true);
      } else {
        scheduleMicrotask(() => callback(false));
      }
    },
  );
  void rotate(bool wide) => _orientation.setLandscape(wide);

  @override
  void dispose() {
    episodeHintTimer?.cancel();
    playback?.dispose();
    _orientation.dispose(
      preserveForcedLandscape:
          widget.session != null && (widget.onMore == null || widget.full),
    );
    super.dispose();
  }

  Future<void> episodes() async {
    if (widget.session case final session?) {
      final source = plugin;
      if (source == null) return;
      final next = await showMediaPanel(
        context: context,
        builder: (_) => EpisodePicker(
          hpp: session.host,
          plugin: source,
          item: session.item,
          playing: session.key,
          playback: playback,
        ),
      );
      if (next == null) return;
      if (mounted) {
        widget.advance!(next);
      } else {
        await next.close();
      }
      return;
    }
    await showHGSheet<void>(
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
                            previewProgress = 0;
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
  }

  Widget control(
    IconData data,
    VoidCallback tap,
    String text, {
    bool scrim = false,
  }) {
    final action = icon(data, tap, text, color: white, size: 22);
    return scrim
        ? DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
            ),
            child: action,
          )
        : action;
  }

  Widget get volume => control(
    (playback?.player.state.volume == 0 || (playback == null && muted))
        ? LucideIcons.volumeX
        : LucideIcons.volume2,
    () {
      final current = playback;
      if (current == null) {
        setState(() => muted = !muted);
      } else {
        current.player
            .setVolume(current.player.state.volume == 0 ? 100 : 0)
            .catchError(current.report);
      }
    },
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
      onChanged: seek,
    ),
  );
  void toggle() {
    final current = playback;
    if (current == null) {
      setState(() => paused = !paused);
    } else {
      current.player.playOrPause().catchError(current.report);
    }
  }

  bool clean = false, holding = false, pinned = false, seeking = false;
  double previousRate = 1;
  String? episodeHint;
  Timer? episodeHintTimer;

  Future<bool?> slideEpisodes(int direction) async {
    final changed = await playback!.changeEpisode(direction);
    if (!mounted || changed != false) return changed;
    episodeHintTimer?.cancel();
    setState(() => episodeHint = direction > 0 ? '没有可切换的下一集' : '没有可切换的上一集');
    episodeHintTimer = Timer(const Duration(milliseconds: 1600), () {
      setState(() => episodeHint = null);
    });
    return false;
  }

  Widget surface(Widget frame, {bool swipeEpisodes = false}) {
    final gestures = GestureDetector(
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
              seek(
                (progress + d.delta.dx / context.size!.width).clamp(0.0, 1.0),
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
              rate(2);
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
          if (episodeHint case final hint?)
            Align(
              alignment: const Alignment(0, -.5),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Text(hint, style: const TextStyle(color: white)),
                  ),
                ),
              ),
            ),
          if (holding || pinned || seeking)
            Align(
              alignment: const Alignment(0, -.55),
              child: button(
                label(
                  seeking
                      ? clock((progress * seconds).round())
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
                    rate(previousRate);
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
    return swipeEpisodes
        ? EpisodeSlide.surface(context, gestures, slideEpisodes)
        : gestures;
  }

  void releaseSpeed() {
    if (!holding && !pinned) return;
    setState(() {
      holding = false;
      if (!pinned) rate(previousRate);
    });
  }

  Widget playbackError(String error) {
    if (!error.contains('http://127.0.0.1:') || !error.contains('/hpp/')) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: white),
          ),
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '暂时无法播放此视频',
            style: TextStyle(
              color: white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () => showHGDialog<void>(
              context: context,
              builder: (sheet) => HGDialog(
                title: const Text('播放错误'),
                content: SingleChildScrollView(child: SelectableText(error)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(sheet),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
            child: const Text('查看详情'),
          ),
        ],
      ),
    );
  }

  Widget home() {
    final state = playback?.player.state;
    final width = state?.width, height = state?.height;
    return Stack(
      fit: StackFit.expand,
      children: [
        surface(
          playback?.video(
                width != null &&
                        height != null &&
                        width < height &&
                        MediaQuery.orientationOf(context) ==
                            Orientation.portrait
                    ? BoxFit.cover
                    : BoxFit.contain,
              ) ??
              (widget.index == 0
                  ? art('train', 24, 127, 592, 761, board: _train)
                  : _poster(widget.index)),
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
          if (playback?.error case final error?)
            playbackError(error)
          else if (playback?.player.state.buffering == true)
            const Center(child: CircularProgressIndicator(color: white))
          else if (playback == null ? paused : !playback!.player.state.playing)
            Center(child: control(LucideIcons.play, toggle, '播放')),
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
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: white,
                                fontSize: 23,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            label(
                              plugin?.name ?? '第 $episode 集 · 夏日来信',
                              14,
                              color: Colors.white70,
                            ),
                          ],
                        ),
                        widget.session == null ? widget.onMore! : episodes,
                        hint: widget.session == null ? '看更多' : '选集',
                      ),
                    ),
                    volume,
                    control(
                      favorite ? Icons.star : LucideIcons.star,
                      widget.session == null
                          ? () => setState(() => favorite = !favorite)
                          : () => loadFavorite(change: true),
                      '收藏',
                    ),
                    if (widget.session != null)
                      control(LucideIcons.list, episodes, '选集')
                    else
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
    );
  }

  Widget fullscreen() {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final forcedLandscape = _orientation.forcedLandscape;
    final compact = MediaQuery.sizeOf(context).shortestSide < 600;
    final showExitLandscape = forcedLandscape || (wide && compact);
    void exitBack() {
      if (forcedLandscape) {
        rotate(false);
      } else {
        (widget.onMore ?? () => Navigator.pop(context))();
      }
    }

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
      scrim: wide,
    );
    final rateButton = button(
      label('$speed×', 14, color: white),
      () => rate(speed == 2 ? 1 : speed + .5),
      pad: wide ? 12 : 9,
      fill: wide ? Colors.black54 : null,
      radius: 24,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: wide ? 8 : 0,
      children: [
        if (wide) lock else volume,
        control(LucideIcons.list, episodes, '选集', scrim: wide),
        if (showExitLandscape)
          control(
            LucideIcons.minimize,
            () => rotate(false),
            '退出横屏',
            scrim: true,
          )
        else if (!wide)
          rateButton,
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        control(LucideIcons.rotateCcw, () => skip(-5), '后退 5 秒'),
        control(
          (playback == null ? paused : !playback!.player.state.playing)
              ? LucideIcons.play
              : LucideIcons.pause,
          toggle,
          '播放暂停',
        ),
        control(LucideIcons.rotateCw, () => skip(5), '前进 5 秒'),
      ],
    );
    final bar = Row(
      children: [
        label(
          clock(
            playback?.player.state.position.inSeconds ??
                (progress * seconds).round(),
          ),
          13,
          color: white,
        ),
        const SizedBox(width: 10),
        Expanded(child: slider),
        const SizedBox(width: 10),
        label(clock(seconds), 13, color: white),
      ],
    );
    final current = playback;
    final frame =
        current?.video(fill ? BoxFit.cover : BoxFit.contain) ??
        (widget.index == 0 ? cover(0) : _poster(widget.index));
    return PopScope(
      canPop: !forcedLandscape,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && forcedLandscape) rotate(false);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              surface(
                current != null || fill
                    ? frame
                    : Center(
                        child: AspectRatio(aspectRatio: 16 / 9, child: frame),
                      ),
                swipeEpisodes: current != null && !locked,
              ),
              if (current?.error case final error?)
                playbackError(error)
              else if (current?.player.state.buffering == true)
                const Center(child: CircularProgressIndicator(color: white)),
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
                                  if (wide) ...[
                                    control(
                                      LucideIcons.chevronLeft,
                                      exitBack,
                                      '返回',
                                      scrim: true,
                                    ),
                                    const SizedBox(width: 8),
                                    expand,
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                        ),
                                        child: Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ] else ...[
                                    control(
                                      LucideIcons.chevronLeft,
                                      widget.onMore ??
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
                                          if (widget.session == null ||
                                              plugin != null)
                                            label(
                                              plugin?.name ??
                                                  'HD / 第 $episode 集',
                                              13,
                                              color: Colors.white60,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  actions,
                                ],
                              ),
                              const Spacer(),
                              if (wide)
                                Row(
                                  children: [
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      child: controls,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(child: bar),
                                    volume,
                                    rateButton,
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
      widget.onMore == null || widget.full ? fullscreen() : home();
}

class _MobilePlaybackRoute extends StatefulWidget {
  const _MobilePlaybackRoute(this.session);
  final PlaybackSession session;

  @override
  State<_MobilePlaybackRoute> createState() => _MobilePlaybackRouteState();
}

class _MobilePlaybackRouteState extends State<_MobilePlaybackRoute> {
  late PlaybackSession session = widget.session;
  bool forcedLandscape = false;

  @override
  void dispose() {
    if (forcedLandscape) {
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EpisodeSlide(
    child: MobilePlayer(
      key: ObjectKey(session),
      index: 0,
      session: session,
      forcedLandscape: forcedLandscape,
      onForcedLandscapeChanged: (value) {
        if (mounted) setState(() => forcedLandscape = value);
      },
      advance: (next) => setState(() => session = next),
    ),
  );
}
