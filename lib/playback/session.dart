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

  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (refreshing case final id?) await host.cancel(id);
    await host.release(media['sessionId']);
    await _writes;
  }
}
