import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../skeleton.dart';
import '../../overlays.dart';
import '../../ui/ui.dart';
import '../../playback/local_playback.dart';
import '../../playback/session.dart';
import 'catalog.dart';
import 'media_results.dart';
import 'subtitle_selector.dart';

bool _hasLive(Plugin p) =>
    p.supports('live.getGroups') &&
    p.supports('live.listChannels') &&
    p.supports('live.resolve');
bool _hasCatalog(Plugin p) =>
    p.supports('media.getDetail') &&
    p.supports('catalog.getCategories') &&
    p.supports('catalog.list');
bool canBrowse(Plugin p) => _hasLive(p) || _hasCatalog(p);

class SourceBrowser extends StatefulWidget {
  const SourceBrowser({
    super.key,
    required this.host,
    required this.plugin,
    required this.play,
    this.catalogKey,
    this.compact = false,
    this.header,
  });
  final Hpp host;
  final Plugin plugin;
  final ValueChanged<PlaybackSession> play;
  final GlobalKey<CatalogState>? catalogKey;
  final bool compact;
  final Widget? header;
  @override
  State<SourceBrowser> createState() => _SourceBrowserState();
}

class _SourceBrowserState extends State<SourceBrowser> {
  bool live = false;
  @override
  void didUpdateWidget(SourceBrowser old) {
    super.didUpdateWidget(old);
    if (old.plugin.id != widget.plugin.id) live = false;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plugin;
    final vod = _hasCatalog(p), channels = _hasLive(p);
    final showLive = channels && (!vod || live);
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?widget.header,
        if (vod && channels)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 288),
                child: HGSegments(
                  const ['点播', '直播'],
                  live ? '直播' : '点播',
                  (value) => setState(() => live = value == '直播'),
                ),
              ),
            ),
          ),
      ],
    );
    if (!showLive) {
      return Catalog(
        key: widget.catalogKey,
        host: widget.host,
        plugin: p,
        play: widget.play,
        compact: widget.compact,
        header: header,
      );
    }
    return Column(
      children: [
        header,
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 14 : 0),
            child: _Channels(
              key: ValueKey((p.id, p.data['revision'])),
              host: widget.host,
              plugin: p,
            ),
          ),
        ),
      ],
    );
  }
}

class _Channels extends StatefulWidget {
  const _Channels({super.key, required this.host, required this.plugin});
  final Hpp host;
  final Plugin plugin;
  @override
  State<_Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<_Channels> {
  late final host = widget.host;
  late final plugin = widget.plugin;
  List<Json> groups = [];
  String? group, groupRequest, groupError;
  late MediaResults page;
  @override
  void initState() {
    super.initState();
    readGroups();
    page = MediaResults(plugin, assetField: 'logo');
    load();
  }

  @override
  void dispose() {
    page.close(host);
    if (groupRequest case final id?) host.cancel(id);
    super.dispose();
  }

  Future<void> readGroups() async {
    final id = groupRequest = host.requestId();
    try {
      groups = await host.liveGroups(plugin.id, id);
      groupError = null;
    } on PluginFailure catch (e) {
      groupError = e.toString();
    } finally {
      groupRequest = null;
      if (mounted) setState(() {});
    }
  }

  void load() {
    page.load(
      host,
      (id) => host.channels(plugin.id, id, group: group, cursor: page.cursor),
      () {
        if (mounted) setState(() {});
      },
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final rows = page.items.values.toList();
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 600 ? 0 : 24,
      ),
      child: Column(
        children: [
          if (groups.isNotEmpty)
            DropdownButton<String>(
              isExpanded: true,
              value: group ?? '',
              borderRadius: BorderRadius.circular(16),
              items: [
                const DropdownMenuItem(value: '', child: Text('全部频道')),
                for (final g in groups)
                  DropdownMenuItem(
                    value: g['id'],
                    child: Text(g['label'], overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                page.close(host);
                group = v == '' ? null : v;
                page = MediaResults(plugin, assetField: 'logo');
                load();
              },
            )
          else if (groupError != null)
            TextButton(
              onPressed: groupRequest == null ? readGroups : null,
              child: Text('$groupError · 重试分组'),
            )
          else
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('直播频道'),
            ),
          Expanded(
            child: ListView.builder(
              key: ValueKey(group),
              itemCount: rows.length + 1,
              itemBuilder: (context, i) {
                if (i == rows.length) {
                  if (page.initialLoading) {
                    return const SkeletonRows(avatar: true);
                  }
                  if (page.request != null) {
                    return const LinearProgressIndicator();
                  }
                  if (page.error != null || page.cursor != null) {
                    return TextButton(
                      onPressed: load,
                      child: Text(
                        page.error == null ? '更多频道' : '${page.error} · 重试',
                      ),
                    );
                  }
                  return rows.isEmpty
                      ? const Center(child: Text('暂无频道'))
                      : const SizedBox.shrink();
                }
                final row = rows[i];
                final logo = page.covers[row['id']];
                const icon = Icon(LucideIcons.tv);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: logo == null
                      ? icon
                      : Image.network(
                          logo,
                          width: 44,
                          height: 44,
                          fit: BoxFit.contain,
                          cacheWidth: 144,
                          errorBuilder: (_, _, _) => icon,
                        ),
                  title: Text(
                    [row['number'], row['name']].nonNulls.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: row['now'] == null
                      ? null
                      : Text(
                          row['now'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: const Icon(LucideIcons.play, size: 18),
                  onTap: () => Navigator.push(
                    context,
                    HGPageRoute<void>(
                      builder: (_) =>
                          _LiveViewer(host: host, plugin: plugin, channel: row),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveViewer extends StatefulWidget {
  const _LiveViewer({
    required this.plugin,
    required this.host,
    required this.channel,
  });
  final Hpp host;
  final Plugin plugin;
  final Json channel;
  @override
  State<_LiveViewer> createState() => _LiveViewerState();
}

class _LiveViewerState extends State<_LiveViewer> {
  late final host = widget.host;
  late final plugin = widget.plugin;
  late final String channel = widget.channel['id'];
  LocalPlayback? playback;
  String? request, error;
  Json? choices;
  bool rotated = false;
  @override
  void initState() {
    super.initState();
    play();
  }

  @override
  void dispose() {
    playback?.dispose();
    if (request case final id?) host.cancel(id);
    if (rotated) rotate(false);
    super.dispose();
  }

  void rotate(bool wide) {
    rotated = wide;
    SystemChrome.setPreferredOrientations(
      wide
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp],
    );
    SystemChrome.setEnabledSystemUIMode(
      wide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  Future<void> play({String? server, int? stream}) async {
    if (request != null) return;
    final id = host.requestId();
    setState(() {
      request = id;
      error = null;
    });
    try {
      final media = await host.prepareLive(
        plugin.id,
        channel,
        id,
        server: server,
        stream: stream,
      );
      if (!mounted) {
        await host.release(media['sessionId']);
        return;
      }
      final current = LiveSession(
        host,
        plugin.id,
        channel,
        media,
        widget.channel['name'],
      );
      final old = playback;
      try {
        playback = LocalPlayback(null, current, null);
      } catch (_) {
        await current.close();
        rethrow;
      }
      old?.dispose();
      choices = null;
    } catch (e) {
      error = e.toString();
      choices = e is PluginFailure ? e.fields['playbackChoices'] : null;
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  void details() {
    showHGSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        top: false,
        child: _ChannelDetails(host, plugin, channel, playback),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = playback;
    final source =
        choices?['source'] ?? current?.mediaSession?.media['choices']['source'];
    final servers = (source?['servers'] as List?)?.cast<Json>() ?? [];
    final streams = (source?['streams'] as List?)?.cast<Json>() ?? [];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
        const SingleActivator(LogicalKeyboardKey.space): () {
          current?.player.playOrPause();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (current != null) current.video(BoxFit.contain),
              if (request != null)
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              if (current != null)
                ListenableBuilder(
                  listenable: current,
                  builder: (c, _) =>
                      current.player.state.buffering && request == null
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : const SizedBox.shrink(),
                ),
              SafeArea(
                child: Column(
                  children: [
                    ColoredBox(
                      color: Colors.black54,
                      child: Row(
                        children: [
                          BackButton(color: Colors.white),
                          Expanded(
                            child: Text(
                              widget.channel['name'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (plugin.supports('live.getProgrammes') ||
                              current?.subtitles.isNotEmpty == true)
                            IconButton(
                              tooltip: '详情',
                              onPressed: details,
                              icon: const Icon(
                                LucideIcons.info,
                                color: Colors.white,
                              ),
                            ),
                          if (Platform.isAndroid || Platform.isIOS)
                            IconButton(
                              tooltip: '切换方向',
                              onPressed: () => rotate(!rotated),
                              icon: const Icon(
                                LucideIcons.rotateCw,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (error != null) _failure(error!),
                    if (current != null)
                      ListenableBuilder(
                        listenable: current,
                        builder: (c, _) => current.error == null
                            ? const SizedBox.shrink()
                            : _failure(current.error!),
                      ),
                    ColoredBox(
                      color: Colors.black54,
                      child: Row(
                        children: [
                          if (current != null)
                            ListenableBuilder(
                              listenable: current,
                              builder: (context, _) => Row(
                                children: [
                                  IconButton(
                                    tooltip: '播放暂停',
                                    onPressed: current.player.playOrPause,
                                    icon: Icon(
                                      current.player.state.playing
                                          ? LucideIcons.pause
                                          : LucideIcons.play,
                                      color: Colors.white,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '静音',
                                    onPressed: () => current.player.setVolume(
                                      current.player.state.volume == 0
                                          ? 100
                                          : 0,
                                    ),
                                    icon: Icon(
                                      current.player.state.volume == 0
                                          ? LucideIcons.volumeX
                                          : LucideIcons.volume2,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Spacer(),
                          if (servers.length > 1)
                            PopupMenuButton<String>(
                              tooltip: '播放线路',
                              enabled: request == null,
                              icon: const Icon(
                                LucideIcons.radio,
                                color: Colors.white,
                              ),
                              onSelected: (id) => play(server: id),
                              itemBuilder: (_) => [
                                for (final server in servers)
                                  CheckedPopupMenuItem(
                                    value: server['id'],
                                    checked: server['id'] == source['serverId'],
                                    child: Text(
                                      server['label'] ?? server['id'],
                                    ),
                                  ),
                              ],
                            ),
                          if (streams.length > 1)
                            PopupMenuButton<int>(
                              tooltip: '清晰度',
                              enabled: request == null,
                              icon: const Icon(
                                LucideIcons.slidersHorizontal,
                                color: Colors.white,
                              ),
                              onSelected: (index) => play(
                                stream: index,
                                server:
                                    streams.firstWhere(
                                      (s) => s['index'] == index,
                                    )['serverId'] ??
                                    source['serverId'],
                              ),
                              itemBuilder: (_) => [
                                for (final stream in streams)
                                  CheckedPopupMenuItem(
                                    value: stream['index'],
                                    checked:
                                        stream['index'] ==
                                        source['streamIndex'],
                                    child: Text(
                                      stream['label'] ??
                                          '播放流 ${stream['index'] + 1}',
                                    ),
                                  ),
                              ],
                            ),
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
    );
  }

  Widget _failure(String message) => ColoredBox(
    color: Colors.black87,
    child: TextButton(
      onPressed: request == null ? () => play() : null,
      child: Text('$message · 重试', style: const TextStyle(color: Colors.white)),
    ),
  );
}

class _ChannelDetails extends StatefulWidget {
  const _ChannelDetails(this.host, this.plugin, this.channel, this.playback);
  final Hpp host;
  final Plugin plugin;
  final String channel;
  final LocalPlayback? playback;
  @override
  State<_ChannelDetails> createState() => _ChannelDetailsState();
}

class _ChannelDetailsState extends State<_ChannelDetails> {
  List<Json>? rows;
  String? request, error;
  @override
  void initState() {
    super.initState();
    if (widget.plugin.supports('live.getProgrammes')) load();
  }

  Future<void> load() async {
    final from = DateTime.now().millisecondsSinceEpoch;
    final id = widget.host.requestId();
    setState(() {
      request = id;
      error = null;
    });
    try {
      rows = await widget.host.programmes(
        widget.plugin.id,
        widget.channel,
        from,
        from + const Duration(days: 1).inMilliseconds,
        id,
      );
    } on PluginFailure catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  @override
  void dispose() {
    if (request case final id?) widget.host.cancel(id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String clock(int time) =>
        TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(time))
            .format(context);
    final current = widget.playback;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        if (current != null && current.subtitles.isNotEmpty)
          SubtitleSelector(current),
        if (widget.plugin.supports('live.getProgrammes')) ...[
          Text('节目单', style: Theme.of(context).textTheme.titleMedium),
          if (request != null)
            const SkeletonRows(cover: false, count: 4)
          else if (error != null)
            TextButton(onPressed: load, child: Text('$error · 重试'))
          else if (rows?.isEmpty == true)
            const Text('暂无节目单')
          else
            for (final row in rows ?? <Json>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row['title']),
                subtitle: Text(
                  "${clock(row['startAt'])} – ${clock(row['endAt'])}",
                ),
              ),
        ],
      ],
    );
  }
}
