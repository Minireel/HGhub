part of 'main.dart';

// The preview references illustration regions in the supplied design boards.
Widget art(
  String asset,
  double x,
  double y,
  double width,
  double height, {
  bool invert = false,
  Size board = const Size(1586, 992),
}) => ClipRect(
  child: FittedBox(
    fit: BoxFit.cover,
    child: SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned(
            left: -x,
            top: -y,
            child: Image.asset(
              'assets/$asset.png',
              width: board.width,
              height: board.height,
              fit: BoxFit.fill,
              color: invert ? const Color(0xffdedfe0) : null,
              colorBlendMode: BlendMode.difference,
            ),
          ),
        ],
      ),
    ),
  ),
);
Widget cover(int i) => i == 0
    ? Image.asset('assets/coast.png', fit: BoxFit.cover)
    : art(
        'posters',
        [370, 611, 852, 1092, 1333][i - 1].toDouble(),
        632,
        218,
        281,
      );
Widget rounded(Widget child, {double r = 12}) =>
    ClipRRect(borderRadius: BorderRadius.circular(r), child: child);
const gap = SizedBox(height: 18, width: 14);

class Browse extends StatefulWidget {
  const Browse({
    super.key,
    required this.page,
    required this.toggle,
    required this.rail,
    required this.onPlay,
  });
  final int page;
  final VoidCallback toggle;
  final double rail;
  final ValueChanged<int> onPlay;
  @override
  State<Browse> createState() => _BrowseState();
}

class _BrowseState extends State<Browse> {
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  Color get foreground => dark ? white : ink;
  Color get panel => dark ? const Color(0xff202023) : white;
  Color get card => dark ? const Color(0xff323235) : paper;
  int selection = 0;
  bool grouped = true, editing = false;
  final enabled = {...sources.take(8)}, installed = {1, 3, 7};
  late final query = TextEditingController(
    text: widget.page == 2 ? titles.first : '',
  );
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  static const collections = ['继续观看', '我的收藏', '观看历史', '偏好设置'];
  static const genres = ['全部', '剧集', '电影', '纪录片', '动画'];
  static const feeds = ['南风片库', '星河精选', '山海计划'];
  static const marks = [
    LucideIcons.sailboat,
    LucideIcons.moon,
    LucideIcons.trees,
    LucideIcons.orbit,
    LucideIcons.mountain,
    LucideIcons.waves,
    LucideIcons.cloud,
    LucideIcons.sunset,
  ];
  int get page => widget.page;
  Widget field(String hint) => TextField(
    controller: query,
    onChanged: (_) => setState(() {}),
    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    decoration: InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: page == 2 ? panel : card,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide.none,
      ),
      prefixIcon: page == 3 ? const Icon(LucideIcons.search, size: 20) : null,
      suffixIcon: query.text.isEmpty
          ? null
          : icon(LucideIcons.x, () => setState(query.clear), '清空', size: 16),
      constraints: const BoxConstraints(maxHeight: 42),
    ),
  );
  Widget check(bool value) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      color: value ? foreground : panel,
      borderRadius: BorderRadius.circular(4),
    ),
    child: value ? Icon(LucideIcons.check, size: 12, color: panel) : null,
  );
  Widget side() {
    final mine = page == 4;
    final items = mine ? collections : genres;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              if (page == 2) ...[
                field('搜索影片'),
                const SizedBox(height: 24),
                button(
                  Row(
                    children: [
                      label('搜索来源', 17, bold: true),
                      const Spacer(),
                      label('全选  ', 15),
                      check(enabled.length == 8),
                    ],
                  ),
                  () => setState(() {
                    if (enabled.length == 8) {
                      enabled.clear();
                    } else {
                      enabled.addAll(sources.take(8));
                    }
                  }),
                  pad: 5,
                ),
                gap,
                for (final (i, s) in sources.take(8).indexed)
                  button(
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          const SizedBox(width: 5),
                          check(enabled.contains(s)),
                          gap,
                          Icon(marks[i], size: 21),
                          const SizedBox(width: 9),
                          Expanded(child: label(s, 15)),
                          label(
                            '${[247, 103, 76, 189, 118, 64, 92, 37][i]} 个结果 ',
                            13,
                            color: dark ? Colors.white70 : Colors.black54,
                          ),
                        ],
                      ),
                    ),
                    () => setState(() {
                      if (!enabled.add(s)) enabled.remove(s);
                    }),
                  ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 9, 20),
                  child: Row(
                    children: [
                      label(
                        mine
                            ? '我的片库'
                            : page == 3
                            ? '订阅源'
                            : '分类浏览',
                        22,
                        bold: true,
                      ),
                      const Spacer(),
                      if (page != 1) const Icon(LucideIcons.plus),
                    ],
                  ),
                ),
                if (page != 3) ...[
                  for (final (i, s) in items.indexed)
                    button(
                      Row(
                        children: [
                          const SizedBox(width: 12),
                          Icon(
                            (mine
                                ? [
                                    LucideIcons.play,
                                    LucideIcons.star,
                                    LucideIcons.history,
                                    LucideIcons.slidersHorizontal,
                                  ]
                                : [
                                    LucideIcons.layoutGrid,
                                    LucideIcons.tv,
                                    LucideIcons.film,
                                    LucideIcons.camera,
                                    LucideIcons.sparkles,
                                  ])[i],
                            size: 22,
                          ),
                          gap,
                          label(s, 18),
                        ],
                      ),
                      () => setState(() => selection = i),
                      fill: selection == i ? panel : null,
                      pad: 9,
                    ),
                  const SizedBox(height: 30),
                  Padding(
                    padding: const EdgeInsets.only(left: 10, bottom: 18),
                    child: label(mine ? '自建片单' : '精选片单', 22, bold: true),
                  ),
                ],
                for (int i = 0; i < (page == 3 ? 3 : 2); i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: button(
                      AspectRatio(
                        aspectRatio: 2.3,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            art(
                              'prints',
                              18,
                              [255, 416, 580][i].toDouble(),
                              332,
                              142,
                            ),
                            if (page != 3)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      i == 0
                                          ? const Color(0xffad4815)
                                          : const Color(0xff242424),
                                      i == 0
                                          ? const Color(0xffad4815)
                                          : const Color(0xff242424),
                                      Colors.transparent,
                                    ],
                                    stops: const [0, .46, .68],
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(15),
                                  child: label(
                                    i == 0 ? '夏日放映室' : '深夜剧场',
                                    20,
                                    bold: true,
                                    color: white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      () => setState(() => selection = page == 3 ? i : i + 1),
                      radius: 14,
                    ),
                  ),
              ],
            ],
          ),
        ),
        Row(
          children: [
            icon(
              dark ? LucideIcons.sun : LucideIcons.moon,
              widget.toggle,
              dark ? '切换浅色' : '切换深色',
              size: 25,
            ),
          ],
        ),
        gap,
      ],
    );
  }

  Widget segment(List<String> names) => Container(
    decoration: BoxDecoration(
      color: card,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      children: [
        for (final (i, s) in names.indexed)
          button(
            SizedBox(
              width: 98,
              height: 40,
              child: Center(
                child: label(
                  s,
                  17,
                  color: grouped == (i == 0) ? panel : foreground,
                ),
              ),
            ),
            () => setState(() => grouped = i == 0),
            fill: grouped == (i == 0) ? foreground : null,
            radius: 13,
          ),
      ],
    ),
  );
  Widget feature(bool mine) => button(
    SizedBox(
      height: ((MediaQuery.sizeOf(context).width - widget.rail) / 3.32).clamp(
        238.0,
        380.0,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 17),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 58, child: rounded(cover(0))),
            const SizedBox(width: 29),
            Expanded(
              flex: 39,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(titles.first, 33, bold: true),
                  label(
                    mine ? '第 3 集 · 夏日来信' : '2026 · 剧集 · 全 12 集',
                    19,
                    color: dark ? Colors.white70 : Colors.black54,
                  ),
                  if (mine)
                    Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: .28,
                            color: foreground,
                            backgroundColor: dark
                                ? Colors.white24
                                : Colors.black12,
                            minHeight: 7,
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                        ),
                        gap,
                        label(
                          MediaQuery.sizeOf(context).width < 1050
                              ? '08:24'
                              : '08:24 / 30:00',
                          16,
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        for (final i in marks.take(
                          MediaQuery.sizeOf(context).width < 1050 ? 1 : 4,
                        ))
                          CircleAvatar(
                            backgroundColor: panel,
                            radius: 18,
                            child: Icon(i, color: foreground, size: 21),
                          ),
                        gap,
                        Flexible(child: label('${enabled.length} 个来源  〉', 17)),
                      ],
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: foreground,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_arrow, color: panel),
                        gap,
                        label('继续播放', 18, color: panel),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    () => widget.onPlay(0),
    fill: card,
    radius: 20,
  );
  Widget films() {
    final mine = page == 4, search = page == 2;
    final showFeature = search
        ? query.text.trim() == titles.first && enabled.isNotEmpty
        : mine && selection == 0;
    final list = [
      for (int i = showFeature ? 1 : 0; i < 6; i++)
        if (search
            ? enabled.isNotEmpty &&
                  (showFeature || titles[i].contains(query.text.trim()))
            : selection == 0 || mine || i % 4 == selection - 1)
          i,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(21, 24, 21, 22),
      children: [
        Row(
          children: [
            label(
              search
                  ? '搜索结果'
                  : mine
                  ? collections[selection]
                  : '${genres[selection]}影片',
              33,
              bold: true,
            ),
            const Spacer(),
            if (search)
              segment(['聚合', '按来源'])
            else if (mine)
              button(
                label(editing ? '完成' : '编辑', 19),
                () => setState(() => editing = !editing),
                pad: 8,
              ),
          ],
        ),
        const SizedBox(height: 24),
        if (search && !grouped) ...[
          for (final s in enabled)
            button(
              ListTile(
                leading: const Icon(LucideIcons.play),
                title: Text('$s · ${query.text}'),
              ),
              () => widget.onPlay(0),
            ),
        ] else ...[
          if (showFeature) ...[
            feature(mine),
            const SizedBox(height: 22),
            Row(
              children: [
                label(mine ? '最近观看' : '相关影片', 27, bold: true),
                const Spacer(),
                if (mine)
                  button(
                    label('全部历史  〉', 17),
                    () => setState(() => selection = 2),
                  ),
              ],
            ),
            gap,
          ],
          if (list.isEmpty) Center(child: label('没有匹配的影片', 18)),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: preferences.columns == 0
                ? ((MediaQuery.sizeOf(context).width - widget.rail) / 185)
                      .floor()
                      .clamp(3, 10)
                : preferences.columns,
            mainAxisSpacing: 16,
            crossAxisSpacing: 13,
            childAspectRatio: mine ? .72 : .67,
            children: [
              for (final i in list)
                button(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: rounded(
                          Stack(
                            fit: StackFit.expand,
                            children: [
                              cover(i),
                              if (mine)
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  child: Container(
                                    color: Colors.black38,
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: LinearProgressIndicator(
                                            value:
                                                [28, 72, 41, 65, 28, 90][i] /
                                                100,
                                            color: white,
                                            backgroundColor: Colors.white30,
                                          ),
                                        ),
                                        gap,
                                        label(
                                          '${[28, 72, 41, 65, 28, 90][i]}%',
                                          13,
                                          color: white,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (editing)
                                const Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Icon(LucideIcons.circle, color: white),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      label(titles[i], 17, bold: true),
                    ],
                  ),
                  () => widget.onPlay(i),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget plugins() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Row(
        children: [
          for (final (i, s) in ['安装', '订阅'].indexed)
            button(
              Column(
                children: [
                  label(
                    s,
                    23,
                    bold: true,
                    color: grouped == (i == 1) ? foreground : Colors.grey,
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 5,
                    width: 48,
                    color: grouped == (i == 1)
                        ? foreground
                        : Colors.transparent,
                  ),
                ],
              ),
              () => setState(() => grouped = i == 1),
              pad: 9,
            ),
          const Spacer(),
          const Icon(LucideIcons.refreshCw, size: 20),
          gap,
          label('全部同步', 17),
        ],
      ),
      Divider(height: 10, color: card),
      gap,
      Row(
        children: [
          label(grouped ? feeds[selection] : '已安装', 32, bold: true),
          gap,
          label(
            '  |    ${grouped ? 9 : installed.length} 个插件',
            17,
            color: Colors.grey,
          ),
          gap,
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 285),
                child: field('查找插件'),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 26),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: ((MediaQuery.sizeOf(context).width - widget.rail) / 290)
            .floor()
            .clamp(2, 6),
        mainAxisExtent: 178,
        mainAxisSpacing: 11,
        crossAxisSpacing: 11,
        children: [
          for (final (i, s) in sources.indexed)
            if ((grouped || installed.contains(i)) && s.contains(query.text))
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: -4,
                      width: 175,
                      height: 91,
                      child: art(
                        'prints',
                        403 + 391.0 * (i % 3),
                        292 + 228.0 * (i ~/ 3),
                        218,
                        113,
                        invert: dark,
                      ),
                    ),
                    const Positioned(
                      top: 0,
                      right: 4,
                      child: Icon(LucideIcons.ellipsis),
                    ),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(s, 22, bold: true),
                          label(
                            [
                              'v1.2.0',
                              'v1.1.4',
                              'v2.0.1',
                              'v1.3.2',
                              'v1.2.3',
                              'v1.0.8',
                              'v1.1.0',
                              'v1.3.0',
                              'v1.0.5',
                            ][i],
                            15,
                          ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: button(
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 5,
                          ),
                          child: label(
                            installed.contains(i) ? '已安装' : '＋ 安装',
                            15,
                            color: panel,
                          ),
                        ),
                        () => setState(() {
                          if (!installed.add(i)) installed.remove(i);
                        }),
                        fill: installed.contains(i) ? Colors.grey : foreground,
                        radius: 20,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 12,
        width: widget.rail - 24,
        top: 142,
        bottom: 8,
        child: side(),
      ),
      Positioned(
        left: widget.rail,
        top: 51,
        right: 5,
        bottom: 5,
        child: rounded(
          ColoredBox(
            color: panel,
            child: page == 4 && selection == 3
                ? const SettingsPage()
                : page == 3
                ? plugins()
                : films(),
          ),
          r: 19,
        ),
      ),
    ],
  );
}
