part of 'main.dart';

class Player extends StatefulWidget {
  const Player({
    super.key,
    required this.index,
    required this.full,
    required this.onFull,
    this.more,
  });
  final int index;
  final bool full;
  final VoidCallback onFull;
  final VoidCallback? more;
  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  bool paused = false, muted = false, star = false;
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
    final time = (progress * 1800).round();
    final clock =
        '${(time ~/ 60).toString().padLeft(2, '0')}:${(time % 60).toString().padLeft(2, '0')}';
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onDoubleTap: widget.onFull,
          onTap: () => setState(() => paused = !paused),
          child: cover(widget.index),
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
        if (paused)
          Center(
            child: button(
              const Icon(LucideIcons.play, color: white, size: 40),
              () => setState(() => paused = false),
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
                          titles[widget.index],
                          36,
                          bold: true,
                          color: white,
                        ),
                        const SizedBox(height: 3),
                        label(
                          '第 $episode 集 · ${episode == 3 ? "夏日来信" : "海边日记"}',
                          20,
                          color: white,
                        ),
                      ],
                    ),
                  ),
                  if (widget.more != null) action('看更多', widget.more!),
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
                  menu('换源', [
                    for (final s in sources) s == source ? '✓ $s' : s,
                  ], (s) => setState(() => source = s.replaceFirst('✓ ', ''))),
                  const SizedBox(width: 12),
                  icon(
                    star ? Icons.star : LucideIcons.star,
                    () => setState(() => star = !star),
                    '收藏',
                    color: white,
                    size: 25,
                  ),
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
                  value: progress,
                  activeColor: white,
                  inactiveColor: Colors.white38,
                  onChanged: (p) => setState(() => progress = p),
                ),
              ),
              Row(
                children: [
                  icon(
                    paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    () => setState(() => paused = !paused),
                    paused ? '播放' : '暂停',
                    color: white,
                    size: 32,
                  ),
                  const SizedBox(width: 16),
                  icon(
                    muted ? LucideIcons.volumeX : LucideIcons.volume2,
                    () => setState(() => muted = !muted),
                    '音量',
                    color: white,
                    size: 27,
                  ),
                  const SizedBox(width: 23),
                  label('$clock / 30:00', 17, color: white),
                  const Spacer(),
                  menu(quality, [
                    '720P',
                    '1080P',
                    '4K',
                  ], (s) => setState(() => quality = s)),
                  const SizedBox(width: 12),
                  menu(speed, [
                    '0.5×',
                    '1.0×',
                    '1.5×',
                    '2.0×',
                  ], (s) => setState(() => speed = s)),
                  const SizedBox(width: 12),
                  icon(
                    widget.full ? LucideIcons.minimize : LucideIcons.maximize,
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
    );
  }
}
