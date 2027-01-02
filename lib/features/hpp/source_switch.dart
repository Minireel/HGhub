part of 'search.dart';

typedef SourceSwitchOrigin = ({
  Plugin plugin,
  Json item,
  Json? episode,
  Duration position,
});

String _normalized(String title) => String.fromCharCodes(
  title.runes.map((c) => c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c),
).toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

double sourceScore(Json reference, Json item) {
  final a = _normalized(reference['title']), b = _normalized(item['title']);
  if (a.isEmpty || b.isEmpty) return 0;
  final compatible = ['type', 'year'].every(
    (k) => reference[k] == null || item[k] == null || reference[k] == item[k],
  );
  if (a == b) return compatible ? 1000 : 500;
  Set<String> pairs(String title) {
    final chars = title.runes.toList();
    return {
      for (var i = 0; i < chars.length; i++)
        String.fromCharCodes(chars.skip(i).take(2)),
    };
  }

  final x = pairs(a), y = pairs(b);
  return 200 * x.intersection(y).length / (x.length + y.length) +
      (compatible ? 10 : 0);
}

(int, Json)? matchEpisode(Json? previous, List<Json> lists) {
  if (previous?['episodeNumber'] == null ||
      lists.any((l) => l['next'] != null)) {
    return null;
  }
  final matches = [
    for (final (i, list) in lists.indexed)
      for (final row in (list['episodes'] as List).cast<Json>())
        if (row['season'] == previous!['season'] &&
            row['episodeNumber'] == previous['episodeNumber'])
          (i, row),
  ];
  return matches.length == 1 && matches.single.$2['locked'] != true
      ? matches.single
      : null;
}

class _SourceSwitcher extends StatefulWidget {
  const _SourceSwitcher(this.host, this.origin, this.plugins, this.back);
  final Hpp host;
  final SourceSwitchOrigin origin;
  final List<Plugin> plugins;
  final VoidCallback back;
  @override
  State<_SourceSwitcher> createState() => _SourceSwitcherState();
}

class _SourceSwitcherState extends State<_SourceSwitcher> {
  late final sources = widget.plugins
      .map((p) => MediaResults(p, assetField: null))
      .toList();
  final linked = <(String, String)>{};
  (Plugin, Json)? chosen;
  String? error;
  @override
  void initState() {
    super.initState();
    loadLinks();
    for (final source in sources) {
      if (source.plugin.supports('search.search')) search(source);
    }
  }

  Future<void> loadLinks() async {
    try {
      final origin = widget.origin;
      final entries = await widget.host.linkedSources(
        origin.plugin.id,
        origin.item['id'],
      );
      if (!mounted) return;
      for (final e in entries) {
        final source = sources
            .where((s) => s.plugin.id == e['pluginId'])
            .firstOrNull;
        if (source == null) continue;
        linked.add((source.plugin.id, e['mediaId'] as String));
        source.items.putIfAbsent(e['mediaId'], () => e['item']);
      }
      setState(() {});
    } on PluginFailure catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  void search(MediaResults s) {
    s.load(
      widget.host,
      (id) => widget.host.search(
        s.plugin.id,
        widget.origin.item['title'],
        id,
        cursor: s.cursor,
      ),
      () {
        if (mounted) setState(() {});
      },
    );
    setState(() {});
  }

  @override
  void dispose() {
    for (final s in sources) {
      s.close(widget.host);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (chosen case final target?) {
      return EpisodePicker(
        hpp: widget.host,
        plugin: target.$1,
        item: target.$2,
        origin: widget.origin,
        onBack: () => setState(() => chosen = null),
      );
    }
    final rows =
        [
          for (final s in sources)
            for (final row in s.items.values)
              (
                s.plugin,
                row,
                linked.contains((s.plugin.id, row['id'])),
                sourceScore(widget.origin.item, row),
              ),
        ]..sort(
          (a, b) => a.$3 == b.$3
              ? b.$4.compareTo(a.$4)
              : a.$3
              ? -1
              : 1,
        );
    final loading = sources.any((s) => s.request != null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: widget.back,
              icon: const Icon(LucideIcons.chevronLeft),
            ),
            Expanded(
              child: Text(
                "换源 · ${widget.origin.item['title']}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (loading && rows.isNotEmpty) const LinearProgressIndicator(),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              if (error != null) Text(error!),
              if (loading && rows.isEmpty)
                const SkeletonRows(cover: false, count: 4),
              for (final (plugin, item, known, _) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: HGPress(
                    radius: 14,
                    haptic: true,
                    fill: HGSurface.card(context),
                    border: BorderSide(
                      color: known
                          ? Theme.of(context).colorScheme.primary
                          : HGSurface.outline(context),
                      width: known ? 1.2 : .5,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    onTap: () => setState(() => chosen = (plugin, item)),
                    child: Row(
                      children: [
                        HGSourceMark(plugin.name, size: 34, tonal: known),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['title'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  plugin.name,
                                  item['year'],
                                  item['type'],
                                  if (known) '已关联',
                                ].nonNulls.join(' · '),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(LucideIcons.chevronRight, size: 17),
                      ],
                    ),
                  ),
                ),
              if (!loading && rows.isEmpty) const Center(child: Text('暂无匹配来源')),
              for (final s in sources)
                if (s.request == null && (s.cursor != null || s.error != null))
                  TextButton(
                    onPressed: () => search(s),
                    child: Text(
                      "${s.plugin.name} · ${s.error == null ? '加载更多' : '${s.error} · 重试'}",
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
