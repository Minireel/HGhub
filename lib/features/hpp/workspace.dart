import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:media_kit/media_kit.dart' as kit;
// Use the same libmpv decoder query as the pinned VideoController.
// ignore: implementation_imports
import 'package:media_kit_video/src/utils/query_decoders.dart';

import '../../skeleton.dart';
import '../../preferences.dart';
import '../../playback/session.dart';
import '../../ui/ui.dart';
import 'plugin_center.dart';
import 'catalog.dart';
import 'catalog_showcase.dart';
import 'live.dart';
import 'search.dart';

Future<Hpp> openPlaybackHost(String directory, String library) async {
  kit.MediaKit.ensureInitialized();
  final probe = kit.Player();
  final List<String> codecs;
  try {
    final decoders = await queryDecoders(await probe.handle);
    codecs = [
      for (final codec in ['h264', 'hevc', 'av1'])
        if (decoders.contains(codec) && decoders.contains('aac')) codec,
    ];
  } finally {
    await probe.dispose();
  }
  return Hpp.open(
    directory,
    library: library,
    codecs: codecs,
    formats: codecs.isEmpty
        ? []
        : ['progressive', if (Platform.isAndroid || Platform.isWindows) 'hls'],
  );
}

class HppWorkspace extends StatefulWidget {
  const HppWorkspace({
    super.key,
    required this.host,
    required this.rail,
    required this.search,
    required this.toggle,
    required this.play,
    required this.manage,
    this.active = true,
    this.searchKey,
    this.catalogKey,
    this.onGroupsChanged,
  });
  final Hpp host;
  final double rail;
  final GlobalKey<SourceSearchState>? searchKey;
  final GlobalKey<CatalogState>? catalogKey;
  final bool search, active;
  final VoidCallback toggle, manage;
  final ValueChanged<PlaybackSession> play;
  final Future<void> Function()? onGroupsChanged;
  @override
  State<HppWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<HppWorkspace> {
  List<Plugin>? plugins;
  String? catalogId;
  String? error;
  Set<String>? selected;
  List<String> order = [];
  String sourceQuery = '';
  void save() {
    final prefs = preferences.sourcesFile;
    if (prefs == null) return;
    try {
      final next = File('${prefs.path}.tmp');
      next.writeAsStringSync(
        jsonEncode({'order': order, 'search': selected?.toList()}),
      );
      next.renameSync(prefs.path);
    } on FileSystemException catch (e) {
      setState(() => error = e.toString());
    }
  }

  void reorder(List<Plugin> group) {
    final ids = group.map((p) => p.id).toSet();
    var i = 0;
    setState(() {
      plugins = [
        for (final p in plugins!)
          if (ids.contains(p.id)) group[i++] else p,
      ];
      order = plugins!.map((p) => p.id).toList();
    });
    save();
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(HppWorkspace old) {
    super.didUpdateWidget(old);
    if (!old.active && widget.active) reload();
  }

  int generation = 0;
  Future<void> reload() async {
    final ticket = ++generation;
    try {
      final all = await widget.host.list();
      if (!mounted || ticket != generation) return;
      final prefs = preferences.sourcesFile;
      if (prefs != null && prefs.existsSync()) {
        final Json data = jsonDecode(prefs.readAsStringSync());
        order = (data['order'] as List).cast<String>();
        selected = (data['search'] as List?)?.cast<String>().toSet();
      }
      final visible = {
        for (final p in all)
          if (preferences.complete || p.meta['mature'] != true) p.id: p,
      };
      setState(() {
        plugins = [
          for (final id in order) ?visible.remove(id),
          ...visible.values,
        ];
        error = null;
      });
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final catalog = widget.catalogKey != null;
    if (!catalog && !widget.search && plugins != null && error == null) {
      return PluginCenter(
        hpp: widget.host,
        plugins: plugins!,
        reload: reload,
        onGroupsChanged: widget.onGroupsChanged,
        reorder: reorder,
        rail: widget.rail,
        toggle: widget.toggle,
      );
    }
    final available =
        plugins
            ?.where(
              (p) => catalog
                  ? canBrowse(p)
                  : p.supports('media.getDetail') &&
                        p.supports('search.search'),
            )
            .toList() ??
        [];
    final current =
        available.where((p) => p.id == catalogId).firstOrNull ??
        available.firstOrNull;
    final checked = available
        .where((p) => selected?.contains(p.id) ?? true)
        .toList();
    final full = checked.length == available.length;
    final ink = theme.colorScheme.primary;
    final needle = sourceQuery.trim().toLowerCase();
    final filtered = needle.isEmpty
        ? available
        : available
              .where(
                (p) =>
                    p.name.toLowerCase().contains(needle) ||
                    p.id.toLowerCase().contains(needle),
              )
              .toList();
    return Stack(
      children: [
        Positioned(
          left: 12,
          top: 142,
          width: widget.rail - 24,
          bottom: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 10, bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        catalog ? '分类来源' : '搜索来源',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (!catalog && available.isNotEmpty)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: ink),
                        onPressed: () {
                          setState(() => selected = full ? <String>{} : null);
                          save();
                        },
                        child: Text(full ? '取消全选' : '全选'),
                      ),
                  ],
                ),
              ),
              if (available.length > 8)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => sourceQuery = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: '筛选来源',
                      isDense: true,
                      filled: true,
                      fillColor: HGSurface.subtle(context),
                      prefixIcon: const Icon(LucideIcons.search, size: 15),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final p in filtered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: HGPress(
                          radius: 12,
                          pressScale: .98,
                          fill: (catalog ? current == p : checked.contains(p))
                              ? ink.withValues(alpha: .11)
                              : Colors.transparent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          onTap: () {
                            if (catalog) {
                              setState(() => catalogId = p.id);
                            } else {
                              setState(() {
                                selected ??= available
                                    .map((e) => e.id)
                                    .toSet();
                                if (!selected!.add(p.id)) {
                                  selected!.remove(p.id);
                                }
                              });
                              save();
                            }
                          },
                          child: Row(
                            children: [
                              HGSourceMark(
                                p.name,
                                size: 26,
                                tonal: catalog
                                    ? current == p
                                    : checked.contains(p),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: (catalog
                                            ? current == p
                                            : checked.contains(p))
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (catalog && current == p)
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 16,
                                  color: ink,
                                )
                              else if (!catalog)
                                Icon(
                                  checked.contains(p)
                                      ? LucideIcons.squareCheck
                                      : LucideIcons.square,
                                  size: 16,
                                  color: checked.contains(p)
                                      ? ink
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: dark ? '切换浅色' : '切换深色',
                onPressed: widget.toggle,
                icon: Icon(
                  dark ? LucideIcons.sun : LucideIcons.moon,
                  size: 19,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: widget.rail,
          right: 5,
          top: 51,
          bottom: 5,
          child: Material(
            color: HGSurface.page(context),
            clipBehavior: Clip.antiAlias,
            shape: hgShape(
              HGRadius.card,
              side: BorderSide(color: HGSurface.outline(context), width: .75),
            ),
            child: error != null
                ? Center(
                    child: TextButton(
                      onPressed: reload,
                      child: Text('$error · 重试'),
                    ),
                  )
                : plugins == null
                ? catalog || widget.search
                      ? BrowseSkeleton(compact: false, banner: catalog)
                      : const SingleChildScrollView(child: SkeletonRows())
                : available.isEmpty
                ? Center(
                    child: FilledButton(
                      onPressed: widget.manage,
                      child: Text(catalog ? '前往插件中心，添加分类来源' : '前往插件中心，添加搜索来源'),
                    ),
                  )
                : catalog
                ? SourceBrowser(
                    catalogKey: widget.catalogKey,
                    host: widget.host,
                    plugin: current!,
                    play: widget.play,
                  )
                : SourceSearch(
                    key: widget.searchKey,
                    active: widget.active,
                    hpp: widget.host,
                    plugins: checked,
                    play: widget.play,
                  ),
          ),
        ),
      ],
    );
  }
}
