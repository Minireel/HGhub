part of 'main.dart';

class Player extends StatefulWidget {
  const Player({
    super.key,
    required this.index,
    required this.full,
    required this.onFull,
    this.more,
    this.sample,
    this.session,
  });
  final File? sample;
  final PlaybackSession? session;
  final int index;
  final bool full;
  final VoidCallback onFull;
  final VoidCallback? more;
  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  LocalPlayback? playback;
  double? drag;

  @override
  void initState() {
    super.initState();
    if (widget.sample != null || widget.session != null) {
      playback = LocalPlayback(widget.sample, widget.session)
        ..addListener(refresh);
    }
  }

  void refresh() => setState(() {});

  @override
  void dispose() {
    playback?.dispose();
    super.dispose();
  }

  bool previewPaused = false, previewMuted = false, star = false;
  double progress = .28;
  int episode = 3;
  String quality = '1080P', speed = '1.0×', source = sources.first;
  Widget action(String name, VoidCallback tap) =>
      button(label(name, 18, color: white, bold: true), tap, pad: 9);
  Widget menu(String title, List<String> items, ValueChanged<String> select) =>
      PopupMenuButton<String>(
        tooltip: title,
        onSelected: select,
        position: PopupMenuPosition.over,
        itemBuilder: (_) => [
          for (final s in items) PopupMenuItem(value: s, child: Text(s)),
        ],
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: label(title, 18, bold: true, color: white),
        ),
      );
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
      if (player == null) {
        setState(() => previewMuted = !previewMuted);
      } else {
        player.setVolume(muted ? 100 : 0);
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): toggle,
        const SingleActivator(LogicalKeyboardKey.keyM): mute,
        if (local != null) ...{
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              local.skip(-5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              local.skip(5),
        },
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onDoubleTap: widget.onFull,
              onTap: toggle,
              behavior: HitTestBehavior.opaque,
              child: IgnorePointer(child: local?.video ?? cover(widget.index)),
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x44000000),
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xbb000000),
                    ],
                    stops: [0, .17, .65, 1],
                  ),
                ),
              ),
            ),
            if (local?.error case final message?)
              Center(child: label('播放失败 · $message', 18, color: white))
            else if (state?.buffering == true)
              const Center(child: CircularProgressIndicator(color: white))
            else if (paused)
              Center(
                child: button(
                  const Icon(LucideIcons.play, color: white, size: 40),
                  toggle,
                  fill: Colors.black45,
                  radius: 50,
                  pad: 22,
                ),
              ),
            Positioned(
              left: 30,
              right: 30,
              bottom: 19,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label(
                              widget.session?.title ??
                                  widget.sample?.uri.pathSegments.last ??
                                  titles[widget.index],
                              36,
                              bold: true,
                              color: white,
                            ),
                            if (local == null) const SizedBox(height: 3),
                            if (local == null)
                              label(
                                '第 $episode 集 · ${episode == 3 ? "夏日来信" : "海边日记"}',
                                20,
                                color: white,
                              ),
                          ],
                        ),
                      ),
                      if (widget.more != null) action('看更多', widget.more!),
                      if (local == null) ...[
                        const SizedBox(width: 12),
                        menu(
                          '选集',
                          [for (int i = 1; i <= 12; i++) '第 $i 集'],
                          (s) => setState(() {
                            episode = int.parse(s.split(' ')[1]);
                            progress = 0;
                          }),
                        ),
                        const SizedBox(width: 12),
                        menu(
                          '换源',
                          [for (final s in sources) s == source ? '✓ $s' : s],
                          (s) =>
                              setState(() => source = s.replaceFirst('✓ ', '')),
                        ),
                        const SizedBox(width: 12),
                        icon(
                          star ? Icons.star : LucideIcons.star,
                          () => setState(() => star = !star),
                          '收藏',
                          color: white,
                          size: 25,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 8,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      trackShape: const RectangularSliderTrackShape(),
                    ),
                    child: Slider(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      value: value,
                      activeColor: white,
                      inactiveColor: Colors.white38,
                      onChanged: player == null
                          ? (p) => setState(() => progress = p)
                          : duration == Duration.zero
                          ? null
                          : (p) => setState(() => drag = p),
                      onChangeEnd: player == null
                          ? null
                          : (p) async {
                              await player.seek(duration * p);
                              if (mounted) setState(() => drag = null);
                            },
                    ),
                  ),
                  Row(
                    children: [
                      icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        toggle,
                        paused ? '播放' : '暂停',
                        color: white,
                        size: 32,
                      ),
                      const SizedBox(width: 16),
                      icon(
                        muted ? LucideIcons.volumeX : LucideIcons.volume2,
                        mute,
                        '音量',
                        color: white,
                        size: 27,
                      ),
                      const SizedBox(width: 23),
                      label(
                        '${clock(duration * value)} / ${clock(duration)}',
                        17,
                        color: white,
                      ),
                      const Spacer(),
                      if (local == null)
                        menu(quality, [
                          '720P',
                          '1080P',
                          '4K',
                        ], (s) => setState(() => quality = s)),
                      const SizedBox(width: 12),
                      menu(
                        state == null
                            ? speed
                            : "${state.rate.toStringAsFixed(1)}×",
                        ['0.5×', '1.0×', '1.5×', '2.0×'],
                        (s) {
                          if (player == null) {
                            setState(() => speed = s);
                          } else {
                            player.setRate(
                              double.parse(s.replaceFirst('×', '')),
                            );
                          }
                        },
                      ),
                      const SizedBox(width: 12),
                      icon(
                        widget.full
                            ? LucideIcons.minimize
                            : LucideIcons.maximize,
                        widget.onFull,
                        '全屏',
                        color: white,
                        size: 25,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
