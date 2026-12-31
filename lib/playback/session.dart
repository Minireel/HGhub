import 'dart:async';

import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart';

class PlaybackSession {
  PlaybackSession(
    this.host,
    this.key,
    this.item,
    this.media,
    Json? prior,
    this.title,
  ) : resume = Duration(
        milliseconds:
            (((prior == null
                            ? media['playback']['resumeSec']
                            : prior['completed'] == true
                            ? 0
                            : prior['positionSec']) ??
                        0) *
                    1000)
                .round(),
      );
  final Hpp host;
  final EpisodeKey key;
  final Json item;
  Json media;
  final String title;
  final Duration resume;
  bool closed = false;
  String? refreshing;
  Future<void> _writes = Future.value();
  Future<void>? _entry;
  String get url => media['url'];
  Future<void> activity(bool playing) => host.activity(media, playing);
  Future<void> save(PlayerState state) {
    final position = state.position.inMilliseconds / 1000;
    final duration = state.duration.inMilliseconds / 1000;
    if (position <= 0 && !state.completed) return _writes;
    final done = state.completed || duration > 0 && position >= duration * .9;
    _writes = _writes.then((_) async {
      await (_entry ??= host.remember(key.plugin, item));
      await host.save(key, position, duration, done);
    });
    return _writes;
  }

  Future<void> refresh() async {
    final id = host.requestId();
    refreshing = id;
    try {
      media = await host.refresh(media, id);
    } finally {
      refreshing = null;
    }
  }

  final tried = <int>{};
  Future<bool> switchStream() async {
    final Json source = media['choices']['source'];
    tried.add(source['streamIndex']);
    final options = (source['streams'] as List).cast<Json>();
    for (final stream in options) {
      final int index = stream['index'];
      if (closed || !tried.add(index)) continue;
      final id = host.requestId();
      refreshing = id;
      try {
        final replacement = await host.prepare(
          key,
          id,
          stream: index,
          server: stream['serverId'],
        );
        if (closed) {
          await host.release(replacement['sessionId']);
          return false;
        }
        final previous = media;
        media = replacement;
        await host.release(previous['sessionId']);
        return true;
      } on PluginFailure catch (e) {
        if (!const {
          'NETWORK',
          'TIMEOUT',
          'UNSUPPORTED',
          'UPSTREAM_CHANGED',
        }.contains(e.code)) {
          rethrow;
        }
      } finally {
        refreshing = null;
      }
    }
    return false;
  }

  Future<PlaybackSession?> adjacentEpisode(int direction) async {
    if (key.playlist == null) return null;
    final playlist = (item['playlists'] as List).cast<Json>().firstWhere(
      (p) => p['id'] == key.playlist,
    );
    final rows = (playlist['episodes'] as List).cast<Json>();
    final i = rows.indexWhere((e) => e['id'] == key.episode);
    if (i < 0 || closed) return null;
    final target = i + direction;
    if (target == rows.length && playlist['next'] != null) {
      final request = host.requestId();
      refreshing = request;
      try {
        final page = await host.episodes(
          key.plugin,
          key.media,
          key.playlist!,
          playlist['next'],
          request,
        );
        if (closed) return null;
        final seen = rows.map((e) => e['id']).toSet();
        rows.addAll(
          (page['items'] as List).cast<Json>().where((e) => seen.add(e['id'])),
        );
        playlist['next'] = page['next'] == playlist['next']
            ? null
            : page['next'];
      } finally {
        refreshing = null;
      }
    }
    if (target < 0 || target >= rows.length || rows[target]['locked'] == true) {
      return null;
    }
    final episode = rows[target];
    final next = EpisodeKey(key.plugin, key.media, key.playlist, episode['id']);
    final prior = await host.progress(next);
    if (closed) return null;
    final request = host.requestId();
    refreshing = request;
    try {
      final prepared = await host.prepare(next, request);
      if (closed) {
        await host.release(prepared['sessionId']);
        return null;
      }
      return PlaybackSession(
        host,
        next,
        item,
        prepared,
        prior,
        "${item['title']} · ${episode['label'] ?? episode['index']}",
      );
    } finally {
      refreshing = null;
    }
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (refreshing case final id?) await host.cancel(id);
    await host.release(media['sessionId']);
    await _writes;
  }
}
