import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart' as kit;
// Use the same libmpv decoder query as the pinned VideoController.
// ignore: implementation_imports
import 'package:media_kit_video/src/utils/query_decoders.dart';

import '../../preferences.dart';
import '../../playback/session.dart';
import 'plugin_center.dart';
import 'catalog.dart';
import 'search.dart';

Future<Hpp> openWindowsHost() async {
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
    '${Platform.environment['LOCALAPPDATA']!}\\HGhubFlutter\\hpp',
    library:
        '${File(Platform.resolvedExecutable).parent.path}\\hpp_flutter.dll',
    codecs: codecs,
    formats: codecs.isEmpty ? [] : ['progressive'],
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
  });
  final Hpp host;
  final double rail;
  final GlobalKey<SourceSearchState>? searchKey;
  final GlobalKey<CatalogState>? catalogKey;
  final bool search, active;
  final VoidCallback toggle, manage;
  final ValueChanged<PlaybackSession> play;
  @override
  State<HppWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<HppWorkspace> {
  List<Plugin>? plugins;
  String? catalogId;
  String? error;
  Set<String>? selected;
  List<String> order = [];
  final prefs = File(
    '${Platform.environment['LOCALAPPDATA']}\\HGhubFlutter\\sources.json',
  );

  void save() {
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
      if (prefs.existsSync()) {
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
        reorder: reorder,
        rail: widget.rail,
        toggle: widget.toggle,
      );
    }
    final available =
        plugins
            ?.where(
              (p) =>
                  p.supports('media.getDetail') &&
                  (catalog
                      ? p.supports('catalog.getCategories') &&
                            p.supports('catalog.list')
                      : p.supports('search.search')),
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
    final ink = dark ? Colors.white : const Color(0xff191919);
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
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 10, bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              catalog ? '分类来源' : '搜索来源',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (!catalog && available.isNotEmpty)
                            TextButton(
                              style: TextButton.styleFrom(foregroundColor: ink),
                              onPressed: () {
                                setState(
                                  () => selected = full ? <String>{} : null,
                                );
                                save();
                              },
                              child: Text(full ? '取消全选' : '全选'),
                            ),
                        ],
                      ),
                    ),
                    for (final p in available)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: (catalog ? current == p : checked.contains(p))
                              ? ink.withValues(alpha: .085)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          child: catalog
                              ? ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  title: Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: current == p
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                  trailing: current == p
                                      ? const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                        )
                                      : null,
                                  onTap: () => setState(() => catalogId = p.id),
                                )
                              : CheckboxListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  contentPadding: const EdgeInsets.only(
                                    left: 12,
                                    right: 2,
                                  ),
                                  activeColor: ink,
                                  checkColor: dark
                                      ? Colors.black
                                      : Colors.white,
                                  dense: true,
                                  title: Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  value: checked.contains(p),
                                  onChanged: (v) {
                                    setState(() {
                                      selected ??= available
                                          .map((p) => p.id)
                                          .toSet();
                                      if (v!) {
                                        selected!.add(p.id);
                                      } else {
                                        selected!.remove(p.id);
                                      }
                                    });
                                    save();
                                  },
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
                  dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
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
            color: dark ? const Color(0xff202023) : Colors.white,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(12),
            child: error != null
                ? Center(
                    child: TextButton(
                      onPressed: reload,
                      child: Text('$error · 重试'),
                    ),
                  )
                : plugins == null
                ? const Center(child: CircularProgressIndicator())
                : available.isEmpty
                ? Center(
                    child: FilledButton(
                      onPressed: widget.manage,
                      child: Text(catalog ? '前往插件中心，添加分类来源' : '前往插件中心，添加搜索来源'),
                    ),
                  )
                : catalog
                ? Catalog(
                    key: widget.catalogKey,
                    host: widget.host,
                    plugin: current!,
                    play: widget.play,
                  )
                : SourceSearch(
                    key: widget.searchKey,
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
