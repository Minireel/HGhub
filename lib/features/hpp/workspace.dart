import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart' as kit;
// Use the same libmpv decoder query as the pinned VideoController.
// ignore: implementation_imports
import 'package:media_kit_video/src/utils/query_decoders.dart';

import '../../playback/session.dart';
import 'plugin_center.dart';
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
  });
  final Hpp host;
  final double rail;
  final bool search;
  final VoidCallback toggle, manage;
  final ValueChanged<PlaybackSession> play;
  @override
  State<HppWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<HppWorkspace> {
  List<Plugin>? plugins;
  String? selected, error;
  @override
  void initState() {
    super.initState();
    reload();
  }

  int generation = 0;
  Future<void> reload() async {
    final ticket = ++generation;
    try {
      final all = await widget.host.list();
      if (!mounted || ticket != generation) return;
      setState(() {
        plugins = all.where((p) => p.meta['mature'] != true).toList();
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
    if (!widget.search && plugins != null && error == null) {
      return PluginCenter(
        hpp: widget.host,
        plugins: plugins!,
        reload: reload,
        rail: widget.rail,
        toggle: widget.toggle,
      );
    }
    final available =
        plugins
            ?.where(
              (p) =>
                  p.supports('search.search') && p.supports('media.getDetail'),
            )
            .toList() ??
        [];
    final current =
        available.where((p) => p.id == selected).firstOrNull ??
        available.firstOrNull;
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
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        '搜索来源',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    for (final p in available)
                      ListTile(
                        selected: p == current,
                        selectedTileColor: theme.colorScheme.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => setState(() => selected = p.id),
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
            borderRadius: BorderRadius.circular(19),
            child: error != null
                ? Center(
                    child: TextButton(
                      onPressed: reload,
                      child: Text('$error · 重试'),
                    ),
                  )
                : plugins == null
                ? const Center(child: CircularProgressIndicator())
                : current == null
                ? Center(
                    child: FilledButton(
                      onPressed: widget.manage,
                      child: const Text('前往插件中心，添加搜索来源'),
                    ),
                  )
                : SourceSearch(
                    key: ValueKey((current.id, current.data['revision'])),
                    hpp: widget.host,
                    plugin: current,
                    play: widget.play,
                  ),
          ),
        ),
      ],
    );
  }
}
