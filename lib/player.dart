part of 'main.dart';

class Player extends StatefulWidget {
  const Player({
    super.key,
    required this.index,
    required this.full,
    required this.onFull,
    this.more,
    this.active = true,
    this.sample,
    this.session,
    this.advance,
    this.nextWork,
    this.onLock,
    this.sourceName,
  });
  final VoidCallback? nextWork;
  final String? sourceName;
  final ValueChanged<bool>? onLock;
  final File? sample;
  final PlaybackSession? session;
  final ValueChanged<PlaybackSession>? advance;
  final int index;
  final bool full, active;
  final VoidCallback onFull;
  final VoidCallback? more;
  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  LocalPlayback? playback;
  double? drag;
  final focus = FocusNode();
  bool comments = false;
  Plugin? plugin;

  @override
  void initState() {
    super.initState();
    if (widget.active) focus.requestFocus();
    wake();
    previewPaused = !preferences.autoplay;
    previewMuted = preferences.muted;
    if (widget.session case final current?) {
      favorite(current, false);
      current.host.list().then((plugins) {
        if (!mounted) return;
        plugin = plugins.where((p) => p.id == current.key.plugin).firstOrNull;
        setState(() => comments = plugin?.supports('comments.list') == true);
      });
    }
    if (widget.sample != null || widget.session != null) {
      playback = LocalPlayback(
        widget.sample,
        widget.session,
        widget.advance,
        nextWork: widget.nextWork,
        active: widget.active,
      )..addListener(refresh);
    }
  }

  Future<void> favorite(PlaybackSession current, bool change) async {
    try {
      if (change) {
        await current.host.favorite(current.key.plugin, current.item, !star);
      }
      final entry = await current.host.entry(
        current.key.plugin,
        current.key.media,
      );
      if (mounted) setState(() => star = entry?['favorite'] == true);
    } catch (e) {
      if (mounted) {
        showHGDialog<void>(
          context: context,
          builder: (c) => HGDialog(
            content: Text('$e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      }
    }
  }

  void refresh() => setState(() {});

  @override
  void dispose() {
    focus.dispose();
    idle?.cancel();
    playback?.dispose();
    super.dispose();
  }

  bool previewPaused = false, previewMuted = false, star = false;
  double progress = .28;
  Timer? idle;
  bool locked = false, visible = true, fill = false;
  double rate = 1;
  void wake() {
    if (!visible) setState(() => visible = true);
    idle?.cancel();
    idle = Timer(const Duration(seconds: 3), () {
      if (mounted && drag == null && playback?.player.state.playing == true) {
        setState(() => visible = false);
      }
    });
  }

  @override
  void didUpdateWidget(Player oldWidget) {
    super.didUpdateWidget(oldWidget);
    playback?.nextWork = widget.nextWork;
    if (oldWidget.active != widget.active) {
      if (widget.active) focus.requestFocus();
      playback?.setActive(widget.active);
    }
    if ((oldWidget.more == null) != (widget.more == null)) wake();
    if (oldWidget.full != widget.full) {
      wake();
      if (!widget.full && locked) {
        locked = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onLock?.call(false);
        });
      }
    }
  }

  Future<void> episodes() => panel('选集');
  Future<void> panel(String tab) async {
    final session = widget.session!;
    final plugin = this.plugin;
    if (plugin == null) return;
    final result = await showMediaPanel(
      context: context,
      builder: (_) => EpisodePicker(
        hpp: session.host,
        plugin: plugin,
        item: session.item,
        initial: tab,
        playing: session.key,
        playback: playback,
      ),
    );
    if (result == null) return;
    if (!mounted) {
      await result.close();
      return;
    }
    widget.advance!(result);
  }

  @override
  Widget build(BuildContext context) {
    final local = playback;
    final player = local?.player;
    final state = player?.state;
    final paused = state == null
        ? previewPaused
        : !state.playing || state.completed;
    final muted = state == null ? previewMuted : state.volume == 0;
    final duration = state?.duration ?? const Duration(minutes: 30);
    final value =
        drag ??
        (state == null
            ? progress
            : duration == Duration.zero
            ? 0.0
            : (state.position.inMilliseconds / duration.inMilliseconds).clamp(
                0.0,
                1.0,
              ));
    String clock(Duration time) {
      String digits(int n) => n.toString().padLeft(2, '0');
      final hours = time.inHours > 0 ? '${time.inHours}:' : '';
      return '$hours${digits(time.inMinutes % 60)}:${digits(time.inSeconds % 60)}';
    }

    void toggle() {
      if (player == null) {
        setState(() => previewPaused = !previewPaused);
      } else {
        player.playOrPause();
      }
    }

    void mute() {
      preferences.muted = !muted;
      if (player == null) {
        setState(() => previewMuted = !previewMuted);
      } else {
        player.setVolume(muted ? 100 : 0);
      }
    }

    final full = widget.full;
    final shell = context.findAncestorStateOfType<_PreviewState>();
    final mini = shell?.mini == true;
    final compact = MediaQuery.sizeOf(context).width < 700;
    final win = Platform.isWindows && shell != null;
    final session = widget.session;
    final count =
        session?.item["totalEpisodes"] ?? session?.item["episodeCount"];
    final title =
        session?.title ??
        widget.sample?.uri.pathSegments.last ??
        titles[widget.index];
    const shade = Color(0x880e0e12);
    Widget pill(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: shade,
        borderRadius: BorderRadius.circular(40),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: child,
      ),
    );
    Widget control(IconData data, VoidCallback fn, String hint) => icon(
      data,
      () {
        wake();
        fn();
      },
      hint,
      color: white,
      size: 23,
    );
    final play = control(
      paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
      toggle,
      paused ? '播放' : '暂停',
    );
    final volume = control(
      muted ? LucideIcons.volumeX : LucideIcons.volume2,
      mute,
      '音量',
    );
    final screen = control(
      full ? LucideIcons.minimize : LucideIcons.maximize,
      widget.onFull,
      full ? '退出全屏' : '全屏',
    );
    final speed = PopupMenuButton<double>(
      tooltip: '倍速',
      popUpAnimationStyle: hgMenuMotion(context),
      onSelected: (v) {
        setState(() => rate = v);
        player?.setRate(v);
      },
      itemBuilder: (_) => [
        for (final v in [.5, .75, 1.0, 1.25, 1.5, 2.0, 3.0])
          hgMenuItem(v, '$v×', selected: v == (state?.rate ?? rate)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: label(
          '${(state?.rate ?? rate).toString().replaceFirst(RegExp(r'\.0$'), '')}×',
          16,
          color: white,
          bold: true,
        ),
      ),
    );
    final timeline = SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: SliderComponentShape.noOverlay,
        trackShape: const RectangularSliderTrackShape(),
      ),
      child: Slider(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
        value: value,
        activeColor: white,
        inactiveColor: Colors.white30,
        onChanged: duration == Duration.zero
            ? null
            : (p) => setState(() => drag = p),
        onChangeEnd: (p) async {
          await player?.seek(duration * p);
          if (mounted) {
            setState(() {
              progress = p;
              drag = null;
            });
            wake();
          }
        },
      ),
    );
    void skip(int seconds) {
      if (local != null) {
        local.skip(seconds);
      } else {
        setState(() => progress = (progress + seconds / 1800).clamp(0, 1));
      }
      wake();
    }

    final lock = control(locked ? LucideIcons.lock : LucideIcons.lockOpen, () {
      setState(() => locked = !locked);
      widget.onLock?.call(locked);
    }, locked ? '解锁' : '锁定');
    final show =
        (!full && widget.nextWork != null) ||
        visible ||
        paused ||
        local?.error != null;
    return CallbackShortcuts(
      bindings: {
        if (!locked) ...{
          const SingleActivator(
            LogicalKeyboardKey.space,
            includeRepeats: false,
          ): () {
            wake();
            toggle();
          },
          const SingleActivator(
            LogicalKeyboardKey.keyM,
            includeRepeats: false,
          ): () {
            wake();
            mute();
          },
          const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false):
              widget.onFull,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => skip(-5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => skip(5),
        },
      },
      child: Focus(
        focusNode: focus,
        child: MouseRegion(
          onHover: (_) => wake(),
          cursor: show ? MouseCursor.defer : SystemMouseCursors.none,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: locked ? null : widget.onFull,
                  onTap: () {
                    wake();
                    if (!locked) toggle();
                  },
                  onHorizontalDragUpdate: locked || duration == Duration.zero
                      ? null
                      : (d) {
                          wake();
                          setState(
                            () => drag =
                                ((drag ?? value) +
                                        d.delta.dx / context.size!.width)
                                    .clamp(0, 1),
                          );
                        },
                  onHorizontalDragCancel: () => setState(() => drag = null),
                  onHorizontalDragEnd: locked
                      ? null
                      : (_) async {
                          final p = drag;
                          if (p == null) return;
                          await player?.seek(duration * p);
                          if (mounted) {
                            setState(() {
                              progress = p;
                              drag = null;
                            });
                          }
                        },
                  child: IgnorePointer(
                    child:
                        local?.video(fill ? BoxFit.cover : BoxFit.contain) ??
                        cover(widget.index),
                  ),
                ),
                if (local?.error case final message?)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 130),
                      child: Text(
                        '播放失败 · $message',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: white),
                      ),
                    ),
                  )
                else if (state?.buffering == true)
                  const Center(
                    child: CircularProgressIndicator(
                      color: white,
                      strokeWidth: 2,
                    ),
                  )
                else if (paused && !locked)
                  Center(
                    child: button(
                      const Icon(
                        Icons.play_arrow_rounded,
                        color: white,
                        size: 42,
                      ),
                      toggle,
                      fill: shade,
                      radius: 50,
                      pad: 16,
                    ),
                  ),
                if (drag != null)
                  Center(
                    child: pill(
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: label(clock(duration * value), 20, color: white),
                      ),
                    ),
                  ),
                IgnorePointer(
                  ignoring: !show,
                  child: AnimatedOpacity(
                    opacity: show ? 1 : 0,
                    duration: const Duration(milliseconds: 190),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x60000000),
                                  Colors.transparent,
                                  Colors.transparent,
                                  Color(0xd9000000),
                                ],
                                stops: [0, .17, .69, 1],
                              ),
                            ),
                          ),
                        ),
                        if (locked)
                          Positioned(
                            right: compact ? 49 : 71,
                            bottom: compact ? 8 : 29,
                            child: lock,
                          )
                        else if (full || widget.more == null) ...[
                          Positioned(
                            top: full ? 20 : 0,
                            left: full ? 28 : 12,
                            right: full
                                ? 28
                                : mini
                                ? 8
                                : 0,
                            child: Row(
                              children: [
                                if (shell != null)
                                  windowButton(
                                    LucideIcons.arrowLeft,
                                    shell.back,
                                    '返回',
                                  ),
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: full
                                        ? null
                                        : (_) => window.invokeMethod('drag'),
                                    child: SizedBox(
                                      height: 35,
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: label(
                                          title,
                                          16,
                                          color: white,
                                          bold: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (session != null && !compact && !mini) ...[
                                  windowButton(
                                    LucideIcons.info,
                                    () => panel('详情'),
                                    '详情',
                                  ),
                                  if (comments)
                                    windowButton(
                                      LucideIcons.messageCircle,
                                      () => panel('评论'),
                                      '评论',
                                    ),
                                  windowButton(
                                    LucideIcons.listVideo,
                                    episodes,
                                    '选集',
                                  ),
                                ],
                                if (win) ...[
                                  windowButton(
                                    fill
                                        ? LucideIcons.shrink
                                        : LucideIcons.expand,
                                    () => setState(() => fill = !fill),
                                    fill ? '原始比例' : '适应窗口',
                                  ),
                                  windowButton(
                                    mini
                                        ? LucideIcons.maximize2
                                        : LucideIcons.pictureInPicture2,
                                    shell.toggleMini,
                                    mini ? '恢复窗口' : '迷你窗口',
                                  ),
                                  windowButton(
                                    shell.pinned
                                        ? Icons.push_pin_rounded
                                        : LucideIcons.pin,
                                    shell.togglePin,
                                    shell.pinned ? '取消置顶' : '置顶',
                                  ),
                                ],
                                if (!mini && !compact)
                                  Builder(
                                    builder: (anchor) => windowButton(
                                      LucideIcons.ellipsis,
                                      () async {
                                        final box =
                                            anchor.findRenderObject()!
                                                as RenderBox;
                                        final origin = box.localToGlobal(
                                          Offset.zero,
                                        );
                                        final choice = await showMenu<String>(
                                          context: context,
                                          popUpAnimationStyle: hgMenuMotion(
                                            context,
                                          ),
                                          position: RelativeRect.fromSize(
                                            (origin & box.size).shift(
                                              Offset(0, box.size.height),
                                            ),
                                            MediaQuery.sizeOf(context),
                                          ),
                                          items: [
                                            if (session != null)
                                              hgMenuItem(
                                                'star',
                                                star ? '取消收藏' : '收藏',
                                                icon: star
                                                    ? Icons.star
                                                    : LucideIcons.star,
                                              ),
                                            hgMenuItem(
                                              'fit',
                                              fill ? '原始比例' : '适应窗口',
                                              icon: LucideIcons.expand,
                                            ),
                                          ],
                                        );
                                        if (!mounted) return;
                                        if (choice == 'star' &&
                                            session != null) {
                                          favorite(session, true);
                                        }
                                        if (choice == 'fit') {
                                          setState(() => fill = !fill);
                                        }
                                      },
                                      '更多',
                                    ),
                                  ),
                                if (win && !full && !mini) ...[
                                  windowButton(
                                    LucideIcons.minus,
                                    () => window.invokeMethod('minimize'),
                                    '最小化',
                                    size: 20,
                                  ),
                                  windowButton(
                                    LucideIcons.x,
                                    () => window.invokeMethod('close'),
                                    '关闭窗口',
                                    size: 20,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Positioned(
                            left: compact ? 10 : 32,
                            right: compact ? 10 : 32,
                            bottom: compact ? 8 : 26,
                            child: compact
                                ? Row(
                                    children: [
                                      play,
                                      Expanded(child: timeline),
                                      volume,
                                      lock,
                                      screen,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      pill(
                                        Row(
                                          children: [
                                            control(
                                              Icons.replay_5_rounded,
                                              () => skip(-5),
                                              '后退 5 秒',
                                            ),
                                            play,
                                            control(
                                              Icons.forward_5_rounded,
                                              () => skip(5),
                                              '前进 5 秒',
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 18),
                                      label(
                                        clock(duration * value),
                                        16,
                                        color: white,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(child: timeline),
                                      const SizedBox(width: 12),
                                      label(clock(duration), 16, color: white),
                                      const SizedBox(width: 18),
                                      pill(speed),
                                      const SizedBox(width: 12),
                                      volume,
                                      lock,
                                      screen,
                                    ],
                                  ),
                          ),
                        ] else ...[
                          Positioned(
                            left: 36,
                            right: 36,
                            bottom: 18,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (plugin != null || widget.sourceName != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: label(
                                      plugin?.name ?? widget.sourceName!,
                                      15,
                                      color: Colors.white70,
                                    ),
                                  ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: label(
                                        title,
                                        26,
                                        bold: true,
                                        color: white,
                                      ),
                                    ),
                                    if (session != null) ...[
                                      control(
                                        star ? Icons.star : LucideIcons.star,
                                        () => favorite(session, true),
                                        star ? '取消收藏' : '收藏',
                                      ),
                                      control(
                                        LucideIcons.info,
                                        () => panel('详情'),
                                        '详情',
                                      ),
                                      if (comments)
                                        control(
                                          LucideIcons.messageCircle,
                                          () => panel('评论'),
                                          '评论',
                                        ),
                                      control(
                                        LucideIcons.listVideo,
                                        episodes,
                                        '选集',
                                      ),
                                    ],
                                  ],
                                ),
                                if (widget.more != null) ...[
                                  const SizedBox(height: 10),
                                  button(
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.smart_display_rounded,
                                          color: white,
                                          size: 19,
                                        ),
                                        const SizedBox(width: 9),
                                        label(
                                          '全屏观看',
                                          15,
                                          color: white,
                                          bold: true,
                                        ),
                                        if (count != null && count > 1)
                                          label(
                                            ' · $count 集',
                                            15,
                                            color: Colors.white70,
                                          ),
                                        const Spacer(),
                                        const Icon(
                                          LucideIcons.chevronRight,
                                          size: 17,
                                          color: Colors.white70,
                                        ),
                                      ],
                                    ),
                                    widget.more!,
                                    fill: const Color(0x9c303034),
                                    pad: 12,
                                    radius: 10,
                                  ),
                                ],
                                const SizedBox(height: 6),
                                timeline,
                                Row(
                                  children: [
                                    play,
                                    const SizedBox(width: 8),
                                    volume,
                                    const SizedBox(width: 14),
                                    label(
                                      '${clock(duration * value)}  /  ${clock(duration)}',
                                      14,
                                      color: Colors.white70,
                                    ),
                                    const Spacer(),
                                    speed,
                                    const SizedBox(width: 10),
                                    screen,
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
