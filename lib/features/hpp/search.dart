import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import '../../skeleton.dart';
import '../../overlays.dart';
import '../../ui/ui.dart';

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

import 'catalog_showcase.dart';
import 'media_results.dart';
import 'subtitle_selector.dart';
import '../../preferences.dart';
import '../../playback/session.dart';
import '../../playback/local_playback.dart';

part 'search_options.dart';
part 'source_switch.dart';

class SourceSearch extends StatefulWidget {
  const SourceSearch({
    super.key,
    required this.hpp,
    required this.plugins,
    required this.play,
    this.onBack,
    this.active = true,
  });
  final bool active;
  final Hpp hpp;
  final List<Plugin> plugins;
  final ValueChanged<PlaybackSession> play;
  final VoidCallback? onBack;
  @override
  State<SourceSearch> createState() => SourceSearchState();
}

Future<void> selectMedia(
  BuildContext context,
  Hpp hpp,
  Plugin plugin,
  Json item,
  ValueChanged<PlaybackSession> play,
) async {
  final session = await showMediaPanel(
    context: context,
    builder: (_) => EpisodePicker(hpp: hpp, plugin: plugin, item: item),
  );
  if (session == null) return;
  if (context.mounted) {
    play(session);
  } else {
    await session.close();
  }
}

class SourceSearchState extends State<SourceSearch> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final sources = <MediaResults>[];
  String query = '';
  String? historyError;
  MediaResults? _expanded;
  double offset = 0;
  Hpp get hpp => widget.hpp;
  bool get mobile => widget.onBack != null;
  List<Plugin> get selectedPlugins {
    final ids = mobile ? preferences.searchIds : null;
    return ids == null
        ? widget.plugins
        : widget.plugins.where((p) => ids.contains(p.id)).toList();
  }

  late _SearchExtras _extras;
  _Filters _filters = {};

  @override
  void initState() {
    super.initState();
    _initExtras();
  }

  void _initExtras() {
    _filters = {};
    _extras = _SearchExtras(hpp, selectedPlugins, () => setState(() {}));
    if (widget.active) _extras.start();
  }

  Future<void> chooseSources() async {
    FocusScope.of(context).unfocus();
    final draft = selectedPlugins.map((p) => p.id).toSet();
    final plugins = widget.plugins;
    var filter = '';
    final result = await showHGSheet<bool>(
      context: context,
      snap: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) {
          final scheme = Theme.of(context).colorScheme;
          final needle = filter.trim().toLowerCase();
          final visible = needle.isEmpty
              ? plugins
              : plugins
                    .where(
                      (p) =>
                          p.name.toLowerCase().contains(needle) ||
                          p.id.toLowerCase().contains(needle),
                    )
                    .toList();
          final wide = MediaQuery.sizeOf(context).width >= 520;
          return SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '搜索来源',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => update(() {
                        if (draft.length == plugins.length) {
                          draft.clear();
                        } else {
                          draft.addAll(plugins.map((p) => p.id));
                        }
                      }),
                      child: Text(draft.length == plugins.length ? '取消全选' : '全选'),
                    ),
                  ],
                ),
                if (plugins.length > 6) ...[
                  const SizedBox(height: 8),
                  TextField(
                    onChanged: (v) => update(() => filter = v),
                    decoration: InputDecoration(
                      hintText: '筛选来源',
                      isDense: true,
                      filled: true,
                      fillColor: HGSurface.subtle(context),
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(HGRadius.control),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Expanded(
                  child: GridView.builder(
                    primary: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: wide ? 3 : 2,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      mainAxisExtent: 54,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final p = visible[i];
                      final checked = draft.contains(p.id);
                      return HGPress(
                        radius: 14,
                        haptic: true,
                        fill: checked
                            ? scheme.primaryContainer
                            : HGSurface.card(context),
                        border: BorderSide(
                          color: checked
                              ? scheme.primary
                              : HGSurface.outline(context),
                          width: checked ? 1.4 : .6,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        onTap: () => update(() {
                          if (!draft.add(p.id)) draft.remove(p.id);
                        }),
                        child: Row(
                          children: [
                            HGSourceMark(p.name, size: 32, tonal: !checked),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: checked
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: checked
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                            Icon(
                              checked
                                  ? LucideIcons.squareCheck
                                  : LucideIcons.square,
                              size: 16,
                              color: checked
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已选 ${draft.length} / ${plugins.length} 项',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheet, true),
                      child: const Text('完成'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result != true || !mounted) return;
    if (setEquals(draft, selectedPlugins.map((p) => p.id).toSet())) return;
    preferences.set('searchIds', draft.toList());
    _extras.cancel();
    _initExtras();
    submit(query);
  }

  void reset() {
    for (final s in sources) {
      s.close(_extras.host);
    }
    sources.clear();
    _expanded = null;
  }

  @override
  void didUpdateWidget(SourceSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hpp != widget.hpp ||
        !listEquals(
          _extras.plugins.map((p) => (p.id, p.data['revision'])).toList(),
          selectedPlugins.map((p) => (p.id, p.data['revision'])).toList(),
        )) {
      _extras.cancel();
      reset();
      query = '';
      _initExtras();
    } else if (widget.active != oldWidget.active) {
      if (widget.active) {
        _extras.start();
      } else {
        _extras.cancel();
      }
    }
  }

  @override
  void dispose() {
    _extras.cancel();
    reset();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void submit(String text) {
    _extras.stopSuggestions();
    setState(() {
      reset();
      query = text.trim();
      if (query.isEmpty) return;
      for (final plugin in selectedPlugins) {
        sources.add(MediaResults(plugin));
      }
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    for (final source in sources) {
      _load(source);
    }
    if (sources.isNotEmpty) {
      _updateHistory(() => preferences.rememberSearch(query));
    }
  }

  void _updateHistory(VoidCallback save) {
    try {
      save();
      historyError = null;
    } on FileSystemException catch (e) {
      historyError = '搜索历史保存失败 · ${e.osError?.message ?? e.message}';
    }
    setState(() {});
  }

  Future<void> _clearHistory() async {
    final confirm = await showHGDialog<bool>(
      context: context,
      builder: (c) => HGDialog(
        danger: true,
        content: const Text('清空全部搜索历史？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (mounted && confirm == true) {
      _updateHistory(() => preferences.set('searchHistory', <String>[]));
    }
  }

  void _pickTerm(String term) {
    FocusScope.of(context).unfocus();
    input.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    submit(term);
  }

  Future<void> _filter() async {
    FocusScope.of(context).unfocus();
    final current = _extras;
    final next = await _chooseFilters(context, current.groups, _filters);
    if (!mounted ||
        current != _extras ||
        next == null ||
        (next.length == _filters.length &&
            next.entries.every((e) => listEquals(e.value, _filters[e.key])))) {
      return;
    }
    setState(() => _filters = next);
    if (query.isNotEmpty) submit(query);
  }

  Widget _retry(String label, String error, VoidCallback retry) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => setState(retry),
      icon: const Icon(LucideIcons.rotateCw, size: 15),
      label: Text(
        '$label · $error · 重试',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );

  Widget _words(String title, List<String> words, IconData icon) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Row(
          children: [
            Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final word in words)
            ActionChip(
              label: Text(word, maxLines: 1, overflow: TextOverflow.ellipsis),
              side: BorderSide.none,
              backgroundColor: ink.withValues(alpha: .065),
              onPressed: () => _pickTerm(word),
            ),
        ],
      ),
    ],
  );

  Widget _idle() {
    final recent = preferences.searchHistory;
    final prompt = widget.plugins.isEmpty
        ? '暂无支持搜索的片源'
        : selectedPlugins.isEmpty
        ? '请选择搜索来源'
        : null;
    final hint = Text(
      prompt ?? '输入片名搜索',
      style: TextStyle(color: ink.withValues(alpha: .55)),
    );
    final trends = _extras.plugins.where(
      (p) =>
          _extras.trending[p.id]?.isNotEmpty == true ||
          _extras.pending.containsKey('trending/${p.id}') ||
          _extras.errors.containsKey('trending/${p.id}'),
    );
    final suggestions = _extras.suggestions;
    final suggestError = _extras.errors['suggest'];
    if (recent.isEmpty &&
        suggestions.isEmpty &&
        suggestError == null &&
        trends.isEmpty) {
      return Center(child: hint);
    }
    final inset = mobile ? 14.0 : 22.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        inset,
        0,
        inset,
        MediaQuery.paddingOf(context).bottom + 16,
      ),
      children: [
        if (suggestions.isNotEmpty)
          _words('搜索联想', suggestions, LucideIcons.search)
        else if (suggestError != null)
          _retry(
            '搜索联想',
            suggestError,
            () => _extras.suggest(input.text.trim()),
          ),
        if (recent.isNotEmpty) ...[
          Row(
            children: [
              Text('搜索历史', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TextButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(LucideIcons.trash2, size: 15),
                label: const Text('清空'),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final term in recent)
                InputChip(
                  key: ValueKey(term),
                  label: Text(
                    term,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  side: BorderSide.none,
                  backgroundColor: ink.withValues(alpha: .065),
                  onPressed: prompt == null ? () => _pickTerm(term) : null,
                  deleteIcon: const Icon(LucideIcons.x, size: 15),
                  deleteButtonTooltipMessage: '删除搜索记录「$term」',
                  onDeleted: () => _updateHistory(
                    () => preferences.set(
                      'searchHistory',
                      preferences.searchHistory
                          .where((q) => q != term)
                          .toList(),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (prompt != null)
          Padding(padding: const EdgeInsets.only(top: 16), child: hint),
        for (final p in trends)
          if (_extras.errors['trending/${p.id}'] case final error?)
            _retry('${p.name} 热搜', error, () => _extras.loadTrends(p))
          else if (_extras.trending[p.id] case final words?)
            _words('${p.name} 热搜', words, LucideIcons.flame)
          else
            const SkeletonRows(cover: false, count: 2),
      ],
    );
  }

  void _load(MediaResults s, {int? advance}) {
    s.load(
      hpp,
      (id) => hpp.search(
        s.plugin.id,
        query,
        id,
        cursor: s.cursor,
        filters: _filters,
      ),
      () => setState(() {}),
      advance: advance,
    );
    setState(() {});
  }

  bool closeExpanded() {
    final source = _expanded;
    if (source == null) return false;
    _toggle(source);
    return true;
  }

  void _toggle(MediaResults s) {
    final opening = _expanded == null;
    if (opening) offset = scroll.offset;
    setState(() => _expanded = opening ? s : null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.jumpTo(
          opening ? 0 : offset.clamp(0, scroll.position.maxScrollExtent),
        );
      }
    });
  }

  Color get ink => Theme.of(context).colorScheme.onSurface;
  Widget _poster(MediaResults s, Json item) => s.poster(
    context,
    item,
    () => selectMedia(context, hpp, s.plugin, item, widget.play),
  );

  Widget arrow(bool next, VoidCallback? tap) => IconButton(
    tooltip: next ? '下一页' : '上一页',
    onPressed: tap,
    style: IconButton.styleFrom(
      backgroundColor: ink.withValues(alpha: .055),
      minimumSize: const Size.square(30),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(
      next ? LucideIcons.chevronRight : LucideIcons.chevronLeft,
      size: 17,
    ),
  );

  Widget _mobileStatus(MediaResults s) {
    if (s.request != null) {
      return const Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (s.error != null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              '搜索失败 · ${s.error}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: () => _load(s), child: const Text('重试')),
        ],
      );
    }
    if (s.cursor != null) {
      return Center(
        child: TextButton(onPressed: () => _load(s), child: const Text('加载更多')),
      );
    }
    return s.items.isEmpty
        ? const Center(child: Text('没有搜索结果'))
        : const SizedBox.shrink();
  }

  Widget _shelf(MediaResults s) {
    final rows = s.items.values.take(20).toList();
    return CatalogShelf(
      key: ValueKey((query, s.plugin.id)),
      compact: true,
      title: s.plugin.name,
      open: () => _toggle(s),
      length: rows.length,
      loading: s.initialLoading,
      empty: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: _mobileStatus(s),
      ),
      builder: (_, i) => s.shelfPoster(
        context,
        rows[i],
        () => selectMedia(context, hpp, s.plugin, rows[i], widget.play),
      ),
    );
  }

  List<MediaResults> get _orderedSources => [
    for (final s in sources)
      if (s.error == null) s,
    for (final s in sources)
      if (s.error != null) s,
  ];

  Widget _sourceAnchors() {
    final active = _orderedSources
        .where((s) => s.items.isNotEmpty || s.request != null)
        .toList();
    if (sources.length < 4 || active.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: mobile ? 14 : 22),
        itemCount: active.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final s = active[i];
          final selected = _expanded == s;
          final count = s.items.length;
          return Center(
            child: HGPress(
              radius: 18,
              haptic: true,
              fill: selected
                  ? scheme.primaryContainer
                  : HGSurface.card(context),
              border: BorderSide(
                color: selected ? scheme.primary : HGSurface.outline(context),
                width: selected ? 1.2 : .6,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onTap: () => _toggle(s),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HGSourceMark(s.plugin.name, size: 18, tonal: !selected),
                  const SizedBox(width: 6),
                  Text(
                    s.plugin.name,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                  if (count > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      '$count${s.cursor != null ? '+' : ''}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ] else if (s.request != null) ...[
                    const SizedBox(width: 5),
                    SizedBox.square(
                      dimension: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _mobileResults() {
    final s = _expanded;
    final bottom = MediaQuery.paddingOf(context).bottom + 12;
    if (s == null) {
      final ordered = _orderedSources;
      return ListView(
        controller: scroll,
        padding: EdgeInsets.only(bottom: bottom),
        children: [for (final source in ordered) _shelf(source)],
      );
    }
    final initialLoading = s.initialLoading;
    final rows = s.items.values.toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: LayoutBuilder(
        builder: (_, box) {
          final layout = posterGrid(
            box.maxWidth,
            preferences.columns,
            compact: true,
          );
          return Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: layout.width,
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Flexible(
                          child: TextButton.icon(
                            onPressed: () => _toggle(s),
                            icon: const Icon(LucideIcons.chevronLeft, size: 18),
                            label: Text(
                              s.plugin.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (rows.isNotEmpty)
                          Text(
                            '${rows.length}${s.cursor == null ? '' : '+'} 个结果',
                          ),
                      ],
                    ),
                  ),
                  SliverGrid.builder(
                    gridDelegate: layout.delegate,
                    itemCount: initialLoading
                        ? layout.delegate.crossAxisCount * 4
                        : rows.length,
                    itemBuilder: (_, i) => initialLoading
                        ? const Skeleton(child: PosterSkeleton())
                        : s.poster(
                            context,
                            rows[i],
                            () => selectMedia(
                              context,
                              hpp,
                              s.plugin,
                              rows[i],
                              widget.play,
                            ),
                            compact: true,
                          ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 12, bottom: bottom),
                      child: initialLoading ? null : _mobileStatus(s),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _section(MediaResults s, double width) {
    final grid = _expanded != null;
    final compact = width < 480;
    final gutter = compact ? 30.0 : 44.0;
    final gap = compact ? 8.0 : 22.0;
    final inset = EdgeInsets.symmetric(horizontal: grid ? 0 : gutter);
    final count = compact
        ? (width / 120).round().clamp(2, 4)
        : preferences.columns > 0
        ? preferences.columns
        : ((width - 2 * gutter) / 136).round().clamp(3, 10);
    final start = (s.start ~/ count) * count;
    final end = start + count;
    final total = s.items.length;
    final more = s.cursor != null;
    final initialLoading = s.initialLoading;
    final rows = s.items.values.toList();
    final height =
        ((width - 2 * gutter - gap * (count - 1)) / count - 10) * 1.38 + 5;
    final caption = 20 + MediaQuery.textScalerOf(context).scale(13) * 1.45;
    final loading = s.request != null;
    final next = end < total || more;
    void forward() {
      if (end < total) {
        setState(() => s.start = end);
      } else {
        _load(s, advance: end);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: inset,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: ink,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => _toggle(s),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (grid)
                            const Icon(LucideIcons.chevronLeft, size: 17),
                          Flexible(
                            child: Text(
                              s.plugin.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (!grid) ...[
                            const SizedBox(width: 5),
                            const Icon(LucideIcons.chevronRight, size: 16),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (loading && total > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: ink,
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                if (total > 0)
                  Text(
                    [
                      '$total${more ? '+' : ''} 个结果',
                      if (!grid && (next || start > 0))
                        '${start ~/ count + 1} / ${(total / count).ceil()}${more ? '+' : ''}',
                    ].join('   ·   '),
                    style: TextStyle(
                      fontSize: 12,
                      color: ink.withValues(alpha: .55),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (s.error != null)
            Padding(
              padding: inset,
              child: Row(
                children: [
                  const Icon(LucideIcons.circleAlert, size: 16),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '搜索失败 · ${s.error}',
                      style: TextStyle(color: ink.withValues(alpha: .72)),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: ink),
                    onPressed: () => _load(
                      s,
                      advance: !grid && total > 0 && end >= total ? end : null,
                    ),
                    icon: const Icon(LucideIcons.rotateCw, size: 15),
                    label: const Text('重试'),
                  ),
                ],
              ),
            )
          else if (!loading && total == 0 && !more)
            Padding(
              padding: inset,
              child: Text(
                '没有搜索结果',
                style: TextStyle(color: ink.withValues(alpha: .55)),
              ),
            ),
          if (initialLoading && !grid)
            Padding(
              padding: inset,
              child: SizedBox(
                height: math.max(60, height + caption),
                child: Skeleton(
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++) ...[
                        if (i > 0) SizedBox(width: gap),
                        const Expanded(child: PosterSkeleton()),
                      ],
                    ],
                  ),
                ),
              ),
            )
          else if (grid && (total > 0 || initialLoading))
            GridView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 208,
                mainAxisSpacing: 24,
                crossAxisSpacing: gap,
                childAspectRatio: .64,
              ),
              itemCount: initialLoading ? count * 2 : total,
              itemBuilder: (_, i) => initialLoading
                  ? const Skeleton(child: PosterSkeleton())
                  : _poster(s, rows[i]),
            )
          else if (total > 0)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 30,
                  height: height,
                  child: Center(
                    child: arrow(
                      false,
                      start == 0
                          ? null
                          : () => setState(() => s.start = start - count),
                    ),
                  ),
                ),
                SizedBox(width: gutter - 30),
                for (var i = start; i < end; i++) ...[
                  if (i > start) SizedBox(width: gap),
                  Expanded(
                    child: SizedBox(
                      height: height + caption,
                      child: i < total ? _poster(s, rows[i]) : null,
                    ),
                  ),
                ],
                SizedBox(width: gutter - 30),
                SizedBox(
                  width: 30,
                  height: height,
                  child: Center(
                    child: arrow(
                      true,
                      next && (!loading || end < total) ? forward : null,
                    ),
                  ),
                ),
              ],
            ),
          if ((grid || total == 0) && more && !loading && s.error == null)
            Center(
              child: TextButton(
                onPressed: () => _load(s),
                child: const Text('加载更多'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: mobile
            ? const EdgeInsets.fromLTRB(4, 8, 6, 10)
            : const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Row(
          children: [
            if (mobile)
              IconButton(
                tooltip: '返回',
                onPressed: widget.onBack,
                icon: const Icon(LucideIcons.chevronLeft),
              ),
            Expanded(
              child: TextField(
                controller: input,
                autofocus: true,
                onSubmitted: submit,
                textInputAction: TextInputAction.search,
                onChanged: (v) {
                  if (v.trim() == query && query.isNotEmpty) return;
                  if (query.isNotEmpty) submit('');
                  if (_extras.single?.supports('search.suggest') == true) {
                    setState(() => _extras.suggest(v.trim()));
                  }
                },
                cursorColor: Theme.of(context).colorScheme.primary,
                decoration: InputDecoration(
                  hintText: widget.plugins.length == 1
                      ? '搜索 ${widget.plugins.single.name}'
                      : '搜索影片',
                  prefixIcon: Icon(LucideIcons.search, color: ink, size: 19),
                  isDense: mobile,
                  filled: true,
                  fillColor: ink.withValues(alpha: .06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: input,
                    builder: (_, value, search) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (value.text.isNotEmpty)
                          IconButton(
                            tooltip: '清除搜索内容',
                            onPressed: () {
                              input.clear();
                              submit('');
                            },
                            icon: const Icon(LucideIcons.x, size: 17),
                          ),
                        search!,
                      ],
                    ),
                    child: IconButton(
                      tooltip: '搜索影片',
                      onPressed: selectedPlugins.isEmpty
                          ? null
                          : () {
                              FocusScope.of(context).unfocus();
                              submit(input.text);
                            },
                      icon: const Icon(LucideIcons.arrowRight, size: 19),
                    ),
                  ),
                ),
              ),
            ),
            if (mobile)
              IconButton(
                tooltip: '搜索来源',
                onPressed: widget.plugins.isEmpty ? null : chooseSources,
                icon: const Icon(LucideIcons.slidersHorizontal, size: 20),
              ),
          ],
        ),
      ),
      if (_extras.groups.isNotEmpty)
        Padding(
          padding: EdgeInsets.symmetric(horizontal: mobile ? 14 : 22),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: _filter,
                icon: const Icon(LucideIcons.listFilter, size: 17),
                label: const Text('筛选'),
              ),
              if (_filters.isNotEmpty) ...[
                Expanded(
                  child: Text(
                    [
                      for (final group in _extras.groups)
                        for (final option in group['options'])
                          if (_filters[group['id']]?.contains(option['id']) ==
                              true)
                            option['label'],
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() => _filters = {});
                    if (query.isNotEmpty) submit(query);
                  },
                  child: const Text('重置'),
                ),
              ],
            ],
          ),
        )
      else if (_extras.errors['filters'] case final error?)
        _retry('搜索筛选', error, _extras.loadFilters),
      if (historyError != null)
        Text(
          historyError!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (sources.isNotEmpty) ...[
        _sourceAnchors(),
        if (sources.length >= 4) const SizedBox(height: 6),
      ],
      Expanded(
        child: sources.isEmpty
            ? _idle()
            : mobile
            ? _mobileResults()
            : LayoutBuilder(
                builder: (_, bounds) => ListView(
                  controller: scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  children: [
                    for (final s in _orderedSources)
                      if (_expanded == null || _expanded == s)
                        _section(s, bounds.maxWidth - 44),
                  ],
                ),
              ),
      ),
    ],
  );
}

class EpisodePicker extends StatefulWidget {
  const EpisodePicker({
    super.key,
    required this.hpp,
    required this.plugin,
    required this.item,
    this.resume,
    this.initial = "选集",
    this.playing,
    this.playback,
    this.origin,
    this.onBack,
  });
  final Hpp hpp;
  final Plugin plugin;
  final Json item;
  final Json? resume;
  final String initial;
  final EpisodeKey? playing;
  final LocalPlayback? playback;
  final SourceSwitchOrigin? origin;
  final VoidCallback? onBack;
  @override
  State<EpisodePicker> createState() => _EpisodesState();
}

class _EpisodesState extends State<EpisodePicker> {
  late String tab = widget.initial;
  List<Plugin> alternatives = [];
  bool switching = false;
  String? rememberSite;
  String? interactionRequest, interactionError;
  bool? following;

  Future<void> interact(String method, bool on) async {
    if (interactionRequest != null) return;
    final requestId = hpp.requestId();
    setState(() {
      interactionRequest = requestId;
      interactionError = null;
    });
    final item = detail!;
    try {
      if (method == 'interact.follow') {
        await hpp.follow(source, item['author']['id'], on, requestId);
        following = on;
      } else {
        final favorite = method == 'interact.favorite';
        String? folder;
        if (favorite && on && widget.plugin.supports('library.listFolders')) {
          final folders = await hpp.folders(source, requestId);
          if (!mounted) return;
          if (folders.isNotEmpty) {
            final choice = await showHGDialog<int>(
              context: context,
              builder: (c) => HGDialog(
                title: const Text('收藏到云端'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('默认目录'),
                        onTap: () => Navigator.pop(c, -1),
                      ),
                      for (final (i, entry) in folders.indexed)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry['label']),
                          onTap: () => Navigator.pop(c, i),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('取消'),
                  ),
                ],
              ),
            );
            if (!mounted || choice == null) return;
            if (choice >= 0) folder = folders[choice]['id'];
          }
        }
        await hpp.interact(
          source,
          method,
          item['id'],
          on,
          requestId,
          folder: folder,
        );
        item['interaction'] = {
          ...?item['interaction'] as Json?,
          (favorite ? 'favorited' : 'liked'): on,
        };
      }
    } on PluginFailure catch (e) {
      if (e.code == 'AUTH_EXPIRED' || e.code == 'AUTH_REQUIRED') {
        item.remove('interaction');
        following = null;
        interactionError = '请到插件管理登录 ${widget.plugin.name}';
      } else {
        interactionError = e.toString();
      }
    } finally {
      if (mounted) setState(() => interactionRequest = null);
    }
  }

  Widget cloudActions(Json item) {
    final supports = widget.plugin.supports;
    final busy = interactionRequest != null;
    final liked = item['interaction']?['liked'] == true;
    final saved = item['interaction']?['favorited'] == true;
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (supports('interact.like'))
          FilterChip(
            label: const Text('云端点赞'),
            selected: liked,
            onSelected: busy ? null : (on) => interact('interact.like', on),
          ),
        if (supports('interact.favorite'))
          FilterChip(
            label: const Text('云端收藏'),
            selected: saved,
            onSelected: busy ? null : (on) => interact('interact.favorite', on),
          ),
        if (supports('interact.follow') && item['author'] != null)
          PopupMenuButton<bool>(
            enabled: !busy,
            onSelected: (on) => interact('interact.follow', on),
            itemBuilder: (_) => [
              if (following != true)
                const PopupMenuItem(value: true, child: Text('关注作者')),
              if (following != false)
                const PopupMenuItem(value: false, child: Text('取消关注')),
            ],
            child: Chip(
              label: Text(switch (following) {
                true => '已关注',
                false => '未关注',
                null => '作者关注',
              }),
              avatar: const Icon(LucideIcons.chevronDown, size: 16),
            ),
          ),
        if (busy)
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        if (interactionError != null)
          Text(
            interactionError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Future<void> findAlternatives() async {
    if (widget.origin != null) return;
    try {
      final plugins = await hpp.list();
      if (!mounted) return;
      final available = plugins
          .where(
            (p) =>
                p.id != source &&
                (preferences.complete || p.meta['mature'] != true) &&
                p.supports('media.getDetail') &&
                p.supports('media.resolvePlayback'),
          )
          .toList();
      final linked = available.any((p) => !p.supports('search.search'))
          ? (await hpp.linkedSources(
              source,
              widget.item['id'],
            )).map((e) => e['pluginId']).toSet()
          : const <String>{};
      if (mounted) {
        setState(
          () => alternatives = available
              .where(
                (p) => p.supports('search.search') || linked.contains(p.id),
              )
              .toList(),
        );
      }
    } on PluginFailure catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  SourceSwitchOrigin origin(Json item) {
    final current = widget.playback?.session;
    final lists =
        (current?.item['playlists'] ?? item['playlists'] ?? []) as List;
    final list = lists
        .where((p) => p['id'] == widget.playing?.playlist)
        .firstOrNull;
    final Json? row = (list?['episodes'] as List?)
        ?.where((e) => e['id'] == widget.playing?.episode)
        .firstOrNull;
    return (
      plugin: widget.plugin,
      item: item,
      episode: row,
      position: widget.playback?.player.state.position ?? Duration.zero,
    );
  }

  Future<bool?> confirmSwitch(
    Json episode,
    Json? prior,
    SourceSwitchOrigin from,
  ) {
    var carry = false;
    final sec = from.position.inSeconds;
    return showHGDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => HGDialog(
          title: Text('换到 ${widget.plugin.name}？'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  detail!['title'],
                  detail!['year'],
                  playlist['label'],
                  if (episode['season'] != null) '第 ${episode['season']} 季',
                  episode['label'] ?? episode['index'],
                ].nonNulls.join(' · '),
              ),
              if (prior != null)
                const Text('使用该来源已有的观看记录')
              else if (sec > 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: carry,
                  title: Text(
                    '沿用当前进度 ${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}',
                  ),
                  onChanged: (v) => update(() => carry = v!),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, carry),
              child: const Text('确认换源并播放'),
            ),
          ],
        ),
      ),
    );
  }

  String? request, error;
  Json? detail, choices;
  int index = 0;
  int rangeIndex = 0;
  bool reversed = false;
  Json? selected;
  final used = <(int, String)>{};
  Hpp get hpp => widget.hpp;
  String get source => widget.plugin.id;
  List<Json> get lists => (detail!['playlists'] as List).cast<Json>();
  Json get playlist => lists[index];
  @override
  void initState() {
    super.initState();
    findAlternatives();
    load();
  }

  @override
  void dispose() {
    if (request case final id?) hpp.cancel(id);
    if (interactionRequest case final id?) hpp.cancel(id);
    request = null;
    super.dispose();
  }

  Future<void> load({Json? episode, int? stream, String? resolver}) async {
    if (request != null) return;
    final h = hpp;
    final id = h.requestId();
    setState(() {
      request = id;
      error = null;
      selected = episode;
    });
    try {
      if (detail == null) {
        detail = await h.detail(source, widget.item['id'], id);
        if (request != id) return;
        final active = lists.indexWhere(
          (p) => p['id'] == widget.playing?.playlist,
        );
        if (active >= 0) index = active;
        if (matchEpisode(widget.origin?.episode, lists) case final match?) {
          index = match.$1;
        }
        if (widget.resume case final previous?) {
          final i = lists.indexWhere((p) => p['id'] == previous['playlistId']);
          if (i >= 0) {
            index = i;
            final episode = (playlist['episodes'] as List)
                .cast<Json>()
                .where((e) => e['id'] == previous['episodeId'])
                .firstOrNull;
            if (episode != null && episode['locked'] != true) {
              request = null;
              await load(episode: episode);
              return;
            }
          }
        }
      } else if (episode == null) {
        final String cursor = playlist['next'];
        final page = await h.episodes(
          source,
          detail!['id'],
          playlist['id'],
          cursor,
          id,
        );
        if (request != id) return;
        used.add((index, cursor));
        final List rows = playlist['episodes'];
        final ids = rows.map((e) => e['id']).toSet();
        rows.addAll((page['items'] as List).where((e) => ids.add(e['id'])));
        playlist['next'] = used.contains((index, page['next']))
            ? null
            : page['next'];
      } else {
        final key = EpisodeKey(
          source,
          detail!['id'],
          playlist['id'],
          episode['id'],
        );
        var prior = await h.progress(key);
        if (request != id || !mounted) return;
        final from = widget.origin;
        if (from != null) {
          final carry = await confirmSwitch(episode, prior, from);
          if (carry == null || request != id || !mounted) return;
          if (carry) {
            prior = {'positionSec': from.position.inMilliseconds / 1000};
          }
        }
        final warm = stream == null && resolver == null
            ? await widget.playback?.session?.takePrepared(key)
            : null;
        if (request != id || !mounted) {
          if (warm != null) await h.release(warm['sessionId']);
          return;
        }
        final media =
            warm ??
            await h.prepare(
              key,
              id,
              stream: stream,
              resolver: resolver,
              host: choices?['resolverRoute']?['host'],
            );
        if (request != id || !mounted) {
          await h.release(media['sessionId']);
          return;
        }
        final route = media['choices']?['resolverRoute'];
        final remember =
            resolver != null &&
            rememberSite != null &&
            route?['host'] == rememberSite &&
            route?['selectedId'] == resolver &&
            route?['forced'] == false;
        if (from != null || remember) {
          try {
            if (from != null) {
              await h.linkSources(from.plugin.id, from.item, source, detail!);
            }
            if (remember && mounted && request == id) {
              await h.rememberResolver(rememberSite!, resolver);
            }
          } catch (_) {
            await h.release(media['sessionId']);
            rethrow;
          }
          if (request != id || !mounted) {
            await h.release(media['sessionId']);
            return;
          }
        }
        final label = episode['label'] ?? episode['index'];
        final session = PlaybackSession(
          h,
          key,
          detail!,
          media,
          prior,
          '${detail!['title']} · $label',
          reportProgress: widget.plugin.supports('progress.report'),
        );
        request = null;
        Navigator.pop(context, session);
      }
    } catch (e) {
      error = e.toString();
      choices = e is PluginFailure ? e.fields['playbackChoices'] : null;
      if (choices?['resolverRoute']?['host'] != rememberSite) {
        rememberSite = null;
      }
    } finally {
      if (request == id) setState(() => request = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    final busy = request != null;
    final rows = detail == null
        ? <Json>[]
        : (playlist['episodes'] as List).cast<Json>();
    final seasons = <int?, List<Json>>{};
    for (final e in rows) {
      (seasons[e['season']] ??= []).add(e);
    }
    final item = detail ?? widget.item;
    if (switching) {
      return _SourceSwitcher(
        hpp,
        origin(item),
        alternatives,
        () => setState(() => switching = false),
      );
    }
    final matched = detail == null
        ? null
        : matchEpisode(widget.origin?.episode, lists);
    final playback = widget.playback;
    final tabs = [
      '详情',
      if (widget.plugin.supports('comments.list')) '评论',
      '选集',
    ];
    final meta = [
      item['year'],
      item['author']?['name'],
      if (item['score'] != null) "${item['score']} 分",
    ].nonNulls.join('  ·  ');
    final description = (item['description'] as String?)?.trim() ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (widget.onBack != null)
              IconButton(
                tooltip: '返回候选',
                onPressed: busy ? null : widget.onBack,
                icon: const Icon(LucideIcons.chevronLeft),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.item['title'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    widget.plugin.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: fg.withValues(alpha: .60),
                    ),
                  ),
                ],
              ),
            ),
            if (alternatives.isNotEmpty)
              TextButton(
                onPressed: busy ? null : () => setState(() => switching = true),
                child: const Text('换源'),
              ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              style: IconButton.styleFrom(
                backgroundColor: fg.withValues(alpha: .10),
                foregroundColor: fg,
              ),
              tooltip: '关闭',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(LucideIcons.x, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 18),
        HGSegments(tabs, tab, (v) => setState(() => tab = v)),
        const SizedBox(height: 16),
        Flexible(
          child: tab == '评论'
              ? _Comments(
                  host: hpp,
                  plugin: source,
                  media: item['id'],
                  episode: widget.playing?.episode,
                  canSend: widget.plugin.supports('comments.send'),
                  canLike: widget.plugin.supports('comments.like'),
                )
              : tab == '详情'
              ? ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    if (detail != null) cloudActions(item),
                    if (playback != null && playback.subtitles.isNotEmpty)
                      SubtitleSelector(playback),
                    if (meta.isNotEmpty) ...[
                      Text(
                        meta,
                        style: TextStyle(color: fg.withValues(alpha: .70)),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if ((item['tags'] as List?)?.isNotEmpty == true) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in item['tags'])
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: fg.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                t,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (busy && detail == null && description.isEmpty)
                      const SkeletonRows(cover: false, count: 2)
                    else
                      Text(
                        description.isEmpty ? '暂无简介' : description,
                        style: TextStyle(
                          fontSize: description.isEmpty ? 13 : 15,
                          height: 1.6,
                          color: description.isEmpty
                              ? fg.withValues(alpha: .54)
                              : fg,
                        ),
                      ),
                    if (busy && detail != null) const LinearProgressIndicator(),
                    if (error != null && detail == null)
                      TextButton(
                        onPressed: () => load(),
                        child: Text('$error · 重试'),
                      ),
                  ],
                )
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (busy && detail == null)
                        LayoutBuilder(
                          builder: (_, box) {
                            final columns = math.max(
                              1,
                              (box.maxWidth / 78).floor(),
                            );
                            return Skeleton(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (var i = 0; i < columns * 3; i++)
                                    Bone(
                                      width: (box.maxWidth + 8) / columns - 8,
                                      height: 40,
                                      radius: 20,
                                    ),
                                ],
                              ),
                            );
                          },
                        )
                      else if (busy)
                        const LinearProgressIndicator(),
                      if (error != null) ...[
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        if (detail == null)
                          TextButton(
                            onPressed: () => load(),
                            child: const Text('重试'),
                          ),
                        if (choices?['resolverRoute'] case {
                          'host': final String site,
                          'forced': false,
                          'resolvers': [_, ...],
                        })
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('记住 $site 的解析器'),
                            value: rememberSite == site,
                            onChanged: busy
                                ? null
                                : (v) => setState(
                                    () => rememberSite = v! ? site : null,
                                  ),
                          ),
                        if (selected != null)
                          Wrap(
                            children: [
                              for (final r
                                  in choices?['resolverRoute']?['resolvers'] ??
                                      [])
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => load(
                                          episode: selected,
                                          resolver: r['id'],
                                        ),
                                  child: Text(r['name']),
                                ),
                              for (final s
                                  in choices?['source']?['streams'] ?? [])
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => load(
                                          episode: selected,
                                          stream: s['index'],
                                        ),
                                  child: Text(
                                    s['label'] ?? '流 ${s['index'] + 1}',
                                  ),
                                ),
                            ],
                          ),
                      ],
                      if (detail != null) ...[
                        if (widget.origin != null)
                          if (matched == null)
                            const Text('请选择目标分集')
                          else
                            TextButton.icon(
                              icon: const Icon(LucideIcons.play, size: 16),
                              label: Text(
                                "匹配分集 · ${matched.$2['label'] ?? matched.$2['index']}",
                              ),
                              onPressed: busy
                                  ? null
                                  : () {
                                      index = matched.$1;
                                      load(episode: matched.$2);
                                    },
                            ),
                        if (lists.length > 1) ...[
                          if (lists.length <= 5)
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                spacing: 8,
                                children: [
                                  for (final (i, p) in lists.indexed)
                                    HGPress(
                                      radius: 12,
                                      haptic: true,
                                      fill: i == index
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primaryContainer
                                          : HGSurface.subtle(context),
                                      border: BorderSide(
                                        color: i == index
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : Colors.transparent,
                                        width: 1.2,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 7,
                                      ),
                                      onTap: busy
                                          ? null
                                          : () => setState(() {
                                              index = i;
                                              rangeIndex = 0;
                                              error = null;
                                              choices = null;
                                            }),
                                      child: Text(
                                        p['label'] ?? '播放列表 ${i + 1}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: i == index
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: i == index
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.onPrimaryContainer
                                              : fg,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            )
                          else
                            DropdownButton<int>(
                              borderRadius: BorderRadius.circular(18),
                              underline: const SizedBox.shrink(),
                              isExpanded: true,
                              value: index,
                              items: [
                                for (final (i, p) in lists.indexed)
                                  DropdownMenuItem(
                                    value: i,
                                    child: Text(p['label'] ?? '播放列表 ${i + 1}'),
                                  ),
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() {
                                      index = v!;
                                      rangeIndex = 0;
                                      error = null;
                                      choices = null;
                                    }),
                            ),
                          const SizedBox(height: 10),
                        ],
                        if (seasons.length == 1 && rows.length > 30) ...[
                          Row(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    spacing: 6,
                                    children: [
                                      for (
                                        var r = 0;
                                        r * 30 < rows.length;
                                        r++
                                      )
                                        HGPress(
                                          radius: 10,
                                          fill: rangeIndex == r
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primaryContainer
                                              : HGSurface.subtle(context),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          onTap: () =>
                                              setState(() => rangeIndex = r),
                                          child: Text(
                                            '${r * 30 + 1}-${math.min((r + 1) * 30, rows.length)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: rangeIndex == r
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: rangeIndex == r
                                                  ? Theme.of(context)
                                                        .colorScheme
                                                        .onPrimaryContainer
                                                  : fg,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: reversed ? '切换正序' : '切换倒序',
                                onPressed: () =>
                                    setState(() => reversed = !reversed),
                                icon: Icon(
                                  reversed
                                      ? LucideIcons.arrowUpNarrowWide
                                      : LucideIcons.arrowDownWideNarrow,
                                  size: 16,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        for (final group in seasons.entries) ...[
                          if (group.key != null) Text('第 ${group.key} 季'),
                          LayoutBuilder(
                            builder: (context, box) {
                              final columns = math.max(
                                1,
                                (box.maxWidth / 78).floor(),
                              );
                              final list = seasons.length == 1 && rows.length > 30
                                  ? (reversed
                                        ? group.value.reversed.toList()
                                        : group.value)
                                      .skip(rangeIndex * 30)
                                      .take(30)
                                      .toList()
                                  : group.value;
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final e in list)
                                    SizedBox(
                                      width: (box.maxWidth + 8) / columns - 8,
                                      child: Tooltip(
                                        message:
                                            e['lockReason'] ?? e['title'] ?? '',
                                        child: FilledButton.tonal(
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            backgroundColor:
                                                e['id'] ==
                                                        widget
                                                            .playing
                                                            ?.episode &&
                                                    playlist['id'] ==
                                                        widget.playing?.playlist
                                                ? fg
                                                : fg.withValues(alpha: .12),
                                            foregroundColor:
                                                e['id'] ==
                                                        widget
                                                            .playing
                                                            ?.episode &&
                                                    playlist['id'] ==
                                                        widget.playing?.playlist
                                                ? hgSurface(context)
                                                : fg,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                          onPressed: busy || e['locked'] == true
                                              ? null
                                              : () {
                                                  choices = null;
                                                  load(episode: e);
                                                },
                                          child: Text(
                                            '${e['label'] ?? e['index']}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                        if (playlist['next'] != null &&
                            widget.plugin.supports('media.listEpisodes'))
                          TextButton(
                            onPressed: busy ? null : () => load(),
                            child: const Text('加载更多分集'),
                          ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

Future<PlaybackSession?> showMediaPanel({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final narrow = MediaQuery.sizeOf(context).width < 600;
  Widget panel(BuildContext c) => Material(
    color: hgSurface(c),
    clipBehavior: Clip.antiAlias,
    shape: RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(narrow ? 0 : 24),
    ),
    child: AnimatedSize(
      alignment: Alignment.topCenter,
      duration: hgMotion(c, 210),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, narrow ? 0 : 20, 20, 20),
        child: Builder(builder: builder),
      ),
    ),
  );
  if (narrow) {
    return showHGSheet<PlaybackSession>(
      context: context,
      builder: (c) => SafeArea(top: false, child: panel(c)),
    );
  }
  return showHGDialog<PlaybackSession>(
    context: context,
    side: true,
    builder: (c) => Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(width: 392, child: panel(c)),
      ),
    ),
  );
}

class _Comments extends StatefulWidget {
  const _Comments({
    required this.host,
    required this.plugin,
    required this.media,
    required this.canSend,
    required this.canLike,
    this.episode,
  });
  final Hpp host;
  final String plugin, media;
  final bool canSend, canLike;
  final String? episode;
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  String scope = '作品评论';

  @override
  Widget build(BuildContext context) {
    final target = <String, dynamic>{
      'kind': 'media',
      'mediaId': widget.media,
      if (scope == '当前分集' && widget.episode != null)
        'episodeId': widget.episode,
    };
    return Column(
      children: [
        if (widget.episode != null) ...[
          HGSegments(
            const ['作品评论', '当前分集'],
            scope,
            (value) => setState(() => scope = value),
          ),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: _CommentList(
            key: ValueKey(scope),
            host: widget.host,
            plugin: widget.plugin,
            target: target,
            canSend: widget.canSend,
            canLike: widget.canLike,
          ),
        ),
      ],
    );
  }
}

class _CommentList extends StatefulWidget {
  const _CommentList({
    super.key,
    required this.host,
    required this.plugin,
    required this.target,
    required this.canSend,
    required this.canLike,
  });
  final Hpp host;
  final String plugin;
  final Json target;
  final bool canSend, canLike;

  @override
  State<_CommentList> createState() => _CommentListState();
}

class _CommentListState extends State<_CommentList> {
  final rows = <String, Json>{};
  final cursors = <String>{};
  final requests = <String>{};
  final liking = <String>{};
  final composer = TextEditingController();
  String? cursor, error;
  bool loading = false, sending = false;
  late bool canSend, canLike;
  final expandedReplies = <String>{};

  @override
  void initState() {
    super.initState();
    canSend = widget.canSend;
    canLike = widget.canLike;
    load();
  }

  @override
  void dispose() {
    for (final id in requests) {
      widget.host.cancel(id);
    }
    composer.dispose();
    super.dispose();
  }

  Future<void> load({bool reset = false}) async {
    if (loading) return;
    if (reset) {
      cursor = null;
      cursors.clear();
    }
    final currentCursor = cursor;
    if (currentCursor != null && cursors.contains(currentCursor)) return;
    final id = widget.host.requestId();
    requests.add(id);
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final page = await widget.host.commentPage(
        widget.plugin,
        widget.target,
        id,
        cursor: currentCursor,
      );
      if (!mounted) return;
      if (reset) rows.clear();
      for (final row in (page['items'] as List).cast<Json>()) {
        rows[row['id']] = row;
      }
      if (currentCursor != null) cursors.add(currentCursor);
      final next = page['next'] as String?;
      cursor = next != null && cursors.contains(next) ? null : next;
    } catch (e) {
      if (mounted) {
        if (e is PluginFailure && e.code == 'UNSUPPORTED') {
          canSend = false;
          canLike = false;
          cursor = null;
          error = '此来源不支持该类评论';
        } else {
          error = e.toString();
        }
      }
    } finally {
      requests.remove(id);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final text = composer.text.trim();
    if (sending || text.isEmpty || !canSend) return;
    final id = widget.host.requestId();
    requests.add(id);
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final comment = await widget.host.sendComment(
        widget.plugin,
        widget.target,
        text,
        id,
      );
      if (!mounted) return;
      composer.clear();
      if (comment case final Json row) {
        rows.putIfAbsent(row['id'], () => row);
      } else {
        await load(reset: true);
      }
    } catch (e) {
      if (mounted) {
        if (e is PluginFailure && e.code == 'UNSUPPORTED') {
          canSend = false;
          error = '此来源不支持发送评论';
        } else {
          error = e.toString();
        }
      }
    } finally {
      requests.remove(id);
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> toggleLike(Json row) async {
    if (liking.contains(row['id'])) return;
    final value = row['liked'] != true;
    final previousLikes = row['likes'] as int?;
    final id = widget.host.requestId();
    requests.add(id);
    liking.add(row['id']);
    setState(() {
      row['liked'] = value;
      if (previousLikes != null) {
        row['likes'] = (previousLikes + (value ? 1 : -1)).clamp(0, 1 << 30);
      }
    });
    try {
      await widget.host.likeComment(widget.plugin, row['id'], value, id);
    } catch (e) {
      if (mounted) {
        if (e is PluginFailure && e.code == 'UNSUPPORTED') {
          canLike = false;
        } else {
          row['liked'] = !value;
          if (previousLikes != null) row['likes'] = previousLikes;
          error = e.toString();
        }
      }
    } finally {
      requests.remove(id);
      liking.remove(row['id']);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isReplies = widget.target['kind'] == 'replies';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final row in rows.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  row['author']['name'],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (row['pinned'] == true)
                                const Text(
                                  '置顶',
                                  style: TextStyle(fontSize: 12),
                                ),
                              if (row['createdAt'] case final int time)
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text(
                                    MaterialLocalizations.of(
                                      context,
                                    ).formatShortDate(
                                      DateTime.fromMillisecondsSinceEpoch(time),
                                    ),
                                    style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            row['text'],
                            style: const TextStyle(height: 1.45),
                          ),
                          Wrap(
                            spacing: 4,
                            children: [
                              if (canLike)
                                TextButton.icon(
                                  onPressed: liking.contains(row['id'])
                                      ? null
                                      : () => toggleLike(row),
                                  icon: Icon(
                                    row['liked'] == true
                                        ? LucideIcons.heartOff
                                        : LucideIcons.heart,
                                    size: 16,
                                  ),
                                  label: Text('${row['likes'] ?? '点赞'}'),
                                ),
                              if (!isReplies)
                                TextButton.icon(
                                  onPressed: () => setState(() {
                                    if (!expandedReplies.add(row['id'])) {
                                      expandedReplies.remove(row['id']);
                                    }
                                  }),
                                  icon: const Icon(
                                    LucideIcons.messageCircle,
                                    size: 16,
                                  ),
                                  label: Text(
                                    expandedReplies.contains(row['id'])
                                        ? '收起回复'
                                        : '回复 ${row['replyCount'] ?? ''}',
                                  ),
                                ),
                            ],
                          ),
                          if (expandedReplies.contains(row['id']))
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 240,
                                ),
                                child: _CommentList(
                                  key: ValueKey('replies-${row['id']}'),
                                  host: widget.host,
                                  plugin: widget.plugin,
                                  target: {
                                    'kind': 'replies',
                                    'commentId': row['id'],
                                  },
                                  canSend: widget.canSend,
                                  canLike: widget.canLike,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (loading && rows.isEmpty)
                const SkeletonRows(avatar: true, count: 4)
              else if (error != null && rows.isEmpty)
                Center(
                  child: TextButton(
                    onPressed: () => load(),
                    child: Text('$error · 重试'),
                  ),
                )
              else if (rows.isEmpty && !loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('暂无评论')),
                ),
              if (error != null && rows.isNotEmpty)
                Text(error!, style: TextStyle(color: colors.error)),
              if (cursor != null)
                Center(
                  child: TextButton(
                    onPressed: loading ? null : () => load(),
                    child: Text(loading ? '正在加载…' : '加载更多'),
                  ),
                ),
            ],
          ),
        ),
        if (canSend)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: composer,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 5000,
                    enabled: !sending,
                    decoration: InputDecoration(
                      hintText: isReplies ? '写下回复' : '写下评论',
                      counterText: '',
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: isReplies ? '发送回复' : '发送评论',
                  onPressed: sending ? null : send,
                  icon: sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.send),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
