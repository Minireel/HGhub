import 'package:flutter/material.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../skeleton.dart';
import '../../overlays.dart';
import '../../playback/session.dart';
import 'media_results.dart';
import 'search.dart';

class CloudLibrary extends StatefulWidget {
  const CloudLibrary({
    super.key,
    required this.host,
    required this.sources,
    required this.play,
    required this.onImport,
    this.manage,
  });
  final Hpp host;
  final List<Plugin> sources;
  final ValueChanged<PlaybackSession> play;
  final Future<void> Function() onImport;
  final VoidCallback? manage;
  @override
  State<CloudLibrary> createState() => _CloudLibraryState();
}

class _CloudLibraryState extends State<CloudLibrary> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final plugin =
        widget.sources.where((p) => p.id == selected).firstOrNull ??
        widget.sources.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<String>(
          isExpanded: true,
          underline: const SizedBox.shrink(),
          borderRadius: BorderRadius.circular(16),
          value: plugin.id,
          items: [
            for (final p in widget.sources)
              DropdownMenuItem(
                value: p.id,
                child: Text(p.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: widget.sources.length < 2
              ? null
              : (id) => setState(() => selected = id),
        ),
        Expanded(
          child: _CloudSource(
            widget,
            plugin,
            key: ValueKey((plugin.id, plugin.data['revision'])),
          ),
        ),
      ],
    );
  }
}

class _CloudSource extends StatefulWidget {
  const _CloudSource(this.library, this.plugin, {super.key});
  final CloudLibrary library;
  final Plugin plugin;
  @override
  State<_CloudSource> createState() => _CloudSourceState();
}

class _CloudSourceState extends State<_CloudSource> {
  Plugin get plugin => widget.plugin;
  Hpp get host => widget.library.host;
  String get id => plugin.id;
  String kind = 'favorites';
  String? folder, request, notice, error, account;
  bool login = false, saving = false;
  List<Json> folders = [];
  MediaResults? page;
  final unsupported = <String>{};
  final removed = <String>{};
  final imported = <String>{};
  Map<String, String> get kinds => {
    'favorites': '收藏',
    'likes': '点赞',
    'history': '历史',
    if (plugin.supports('library.listFollowing')) 'following': '关注',
  }..removeWhere((k, v) => unsupported.contains(k));

  @override
  void initState() {
    super.initState();
    init();
  }

  @override
  void dispose() {
    page?.close(host);
    if (request case final r?) host.cancel(r);
    super.dispose();
  }

  void failed(PluginFailure e) {
    error = e.toString();
    login = e.code == 'AUTH_EXPIRED' || e.code == 'AUTH_REQUIRED';
    if (login) account = null;
  }

  Future<void> init() async {
    if (request != null) return;
    setState(() {
      login = false;
      error = null;
      notice = null;
    });
    try {
      if (plugin.supports('auth.getProfile')) {
        final profile = await host.profile(id, request = host.requestId());
        if (!mounted) return;
        if (profile == null) {
          login = true;
          return;
        }
        account = profile['name'];
      }
      if (plugin.supports('library.listFolders')) {
        try {
          folders = await host.folders(id, request = host.requestId());
        } on PluginFailure catch (e) {
          if (e.code == 'AUTH_REQUIRED' || e.code == 'AUTH_EXPIRED') rethrow;
          if (e.code != 'UNSUPPORTED') notice = '目录加载失败 · $e';
        }
      }
      if (!mounted) return;
      start(kind);
    } on PluginFailure catch (e) {
      if (mounted) failed(e);
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  void start(String value, {String? directory}) {
    page?.close(host);
    kind = value;
    folder = directory;
    error = null;
    final result = page = MediaResults(
      plugin,
      assetField: kind == 'following' ? 'avatar' : 'cover',
    );
    load(result);
  }

  Future<void> load(MediaResults result) async {
    if (result.request != null) return;
    final task = result.load(
      host,
      (r) => kind == 'following'
          ? host.following(id, r, cursor: result.cursor)
          : host.cloudMedia(id, kind, r, cursor: result.cursor, folder: folder),
      () {
        if (mounted && page == result) setState(() {});
      },
    );
    setState(() {});
    await task;
    if (!mounted || page != result) return;
    if (result.failureCode == 'AUTH_REQUIRED' ||
        result.failureCode == 'AUTH_EXPIRED') {
      setState(() {
        login = true;
        account = null;
      });
    } else if (result.failureCode == 'UNSUPPORTED' && result.items.isEmpty) {
      if (folder != null) {
        folders = [];
        start(kind);
        return;
      }
      unsupported.add(kind);
      if (kinds.isEmpty) {
        setState(() {
          error = '当前账号暂无可用片库';
        });
      } else {
        start(kinds.keys.first);
      }
    }
  }

  Future<void> save(List<Json> items) async {
    if (saving) return;
    setState(() {
      saving = true;
      notice = null;
    });
    try {
      for (final item in items) {
        if (!mounted) break;
        await host.favorite(id, item, true);
        imported.add(item['id']);
      }
      if (mounted) notice = '已导入本地收藏';
    } on PluginFailure catch (e) {
      notice = '导入失败 · $e';
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await widget.library.onImport();
      }
    }
  }

  Future<void> unfollow(Json author) async {
    if (request != null) return;
    final r = host.requestId();
    setState(() => request = r);
    try {
      await host.follow(id, author['id'], false, r);
      removed.add(author['id']);
    } on PluginFailure catch (e) {
      if (e.code == 'UNSUPPORTED') {
        unsupported.add('unfollow');
      } else if (e.code == 'AUTH_REQUIRED' || e.code == 'AUTH_EXPIRED') {
        failed(e);
      } else {
        notice = e.toString();
      }
    } finally {
      if (mounted) setState(() => request = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (login || error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(login ? '请先登录 ${plugin.name}' : error!),
            if (login && widget.library.manage != null)
              TextButton(
                onPressed: widget.library.manage,
                child: const Text('前往插件中心'),
              ),
            TextButton(onPressed: init, child: const Text('重新加载')),
          ],
        ),
      );
    }
    final result = page;
    if (result == null) {
      return const SingleChildScrollView(child: SkeletonRows());
    }
    final options = kinds;
    final following = kind == 'following';
    final rows = result.items.values
        .where((e) => !following || !removed.contains(e['id']))
        .toList();
    final busy = request != null || saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (account != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(account!, overflow: TextOverflow.ellipsis),
          ),
        if (options.length > 1)
          HGSegments(
            options.values.toList(),
            options[kind]!,
            busy
                ? null
                : (name) {
                    notice = null;
                    start(options.keys.firstWhere((k) => options[k] == name));
                  },
          ),
        Expanded(
          child: ListView.builder(
            key: ValueKey((kind, folder)),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: rows.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kind == 'favorites' && folders.isNotEmpty)
                      DropdownButton<String>(
                        isExpanded: true,
                        value: folder ?? '',
                        borderRadius: BorderRadius.circular(16),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('全部收藏'),
                          ),
                          for (final f in folders)
                            DropdownMenuItem(
                              value: f['id'],
                              child: Text(
                                [f['label'], f['count']].nonNulls.join(' · '),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => start(kind, directory: v == '' ? null : v),
                      ),
                    if (!following && rows.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed:
                              busy ||
                                  rows.every(
                                    (item) => imported.contains(item['id']),
                                  )
                              ? null
                              : () => save(
                                  rows
                                      .where((e) => !imported.contains(e['id']))
                                      .toList(),
                                ),
                          icon: const Icon(LucideIcons.download, size: 16),
                          label: Text(
                            saving ? '正在导入…' : '导入已加载的 ${rows.length} 项到本地收藏',
                          ),
                        ),
                      ),
                    if (notice != null) Text(notice!),
                  ],
                );
              }
              if (i > rows.length) {
                if (result.initialLoading) {
                  return SkeletonRows(avatar: following);
                }
                if (result.request != null) {
                  return const LinearProgressIndicator();
                }
                if (result.error != null || result.cursor != null) {
                  return TextButton(
                    onPressed: busy ? null : () => load(result),
                    child: Text(
                      result.error == null ? '加载更多' : '${result.error} · 重试',
                    ),
                  );
                }
                return rows.isEmpty
                    ? const Center(child: Text('暂无内容'))
                    : const SizedBox.shrink();
              }
              final row = rows[i - 1];
              final url = result.covers[row['id']];
              final fallback = Icon(
                following ? LucideIcons.user : LucideIcons.film,
              );
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: url == null
                    ? fallback
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(following ? 22 : 7),
                        child: Image.network(
                          url,
                          width: 40,
                          height: following ? 40 : 54,
                          fit: BoxFit.cover,
                          cacheWidth: 144,
                          errorBuilder: (_, _, _) => fallback,
                        ),
                      ),
                title: Text(
                  row[following ? 'name' : 'title'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: row['description'] == null
                    ? null
                    : Text(
                        row['description'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: following
                    ? plugin.supports('interact.follow') &&
                              !unsupported.contains('unfollow')
                          ? TextButton(
                              onPressed: busy ? null : () => unfollow(row),
                              child: const Text('取消关注'),
                            )
                          : null
                    : IconButton(
                        tooltip: '导入本地收藏',
                        onPressed: busy || imported.contains(row['id'])
                            ? null
                            : () => save([row]),
                        icon: Icon(
                          imported.contains(row['id'])
                              ? LucideIcons.check
                              : LucideIcons.star,
                        ),
                      ),
                onTap: following || !plugin.supports('media.getDetail')
                    ? null
                    : () => selectMedia(
                        context,
                        host,
                        plugin,
                        row,
                        widget.library.play,
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}
