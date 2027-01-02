import 'dart:async';

import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart';

abstract class MediaSession {
  MediaSession(this.host, this.media, this.title);
  final Hpp host;
  Json media;
  final String title;
  bool closed = false;
  String? refreshing;
  String get url => media['url'];
  Duration get resume;
  Future<void> activity(bool playing) => host.activity(media, playing);
  Future<void> beforeChange() async {}
  Future<Json> prepareStream(String request, {int? stream, String? server});

  Future<void> refresh() async {
    await beforeChange();
    if (closed) return;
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
    await beforeChange();
    if (closed) return false;
    final Json source = media['choices']['source'];
    tried.add(source['streamIndex']);
    final options = (source['streams'] as List).cast<Json>();
    for (final stream in options) {
      final int index = stream['index'];
      if (closed || !tried.add(index)) continue;
      final id = host.requestId();
      refreshing = id;
      try {
        final replacement = await prepareStream(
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

  Future<void> close() async {
    if (closed) return;
    closed = true;
    await beforeChange();
    if (refreshing case final id?) await host.cancel(id);
    await host.release(media['sessionId']);
  }
}

class LiveSession extends MediaSession {
  LiveSession(super.host, this.plugin, this.channel, super.media, super.title);
  final String plugin, channel;
  @override
  Duration get resume => Duration.zero;
  @override
  Future<Json> prepareStream(String request, {int? stream, String? server}) =>
      host.prepareLive(
        plugin,
        channel,
        request,
        stream: stream,
        server: server,
      );
}

class PlaybackSession extends MediaSession {
  PlaybackSession(
    super.host,
    this.key,
    this.item,
    super.media,
    Json? prior,
    super.title, {
    this.reportProgress = false,
  }) : resume = Duration(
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
  final EpisodeKey key;
  final bool reportProgress;
  DateTime? _lastReport;
  bool _running = false;
  bool _authFailed = false;
  Future<void> _reports = Future.value();

  void report(PlayerState state, DateTime now, {bool leaving = false}) {
    if (!reportProgress || _authFailed) return;
    final String event;
    if (state.completed) {
      if (_lastReport == null) return;
      event = 'end';
      _lastReport = null;
      _running = false;
    } else if (leaving || !state.playing) {
      if (!_running) return;
      event = 'pause';
      _running = false;
    } else {
      if (state.position <= Duration.zero) return;
      _running = true;
      if (_lastReport != null &&
          now.difference(_lastReport!) < const Duration(seconds: 30)) {
        return;
      }
      event = _lastReport == null ? 'start' : 'heartbeat';
      _lastReport = now;
    }
    final position = state.position.inMilliseconds / 1000;
    final duration = state.duration.inMilliseconds / 1000;
    _reports = _reports.then((_) async {
      if (_authFailed) return;
      try {
        await host.reportProgress(key, event, position, duration);
      } on PluginFailure catch (e) {
        // Do not retry an expired account on every heartbeat.
        _authFailed = e.code == 'AUTH_REQUIRED' || e.code == 'AUTH_EXPIRED';
      }
    });
  }

  final Json item;
  @override
  final Duration resume;
  Future<void> _writes = Future.value();
  Future<void>? _entry;
  @override
  Future<void> beforeChange() => cancelNext();
  @override
  Future<Json> prepareStream(String request, {int? stream, String? server}) =>
      host.prepare(key, request, stream: stream, server: server);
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

  _PreparedNext? _next;
  final _pages = <String>{};
  static const _prefetchTtl = Duration(minutes: 10);
  static const _expirySafety = Duration(seconds: 5);
  static const _prepareRetryDelay = Duration(seconds: 10);

  Future<Json?> _neighbor(int direction, _PreparedNext? job) async {
    if (closed || key.playlist == null) return null;
    final playlist = (item['playlists'] as List).cast<Json>().firstWhere(
      (p) => p['id'] == key.playlist,
    );
    final rows = (playlist['episodes'] as List).cast<Json>();
    final i = rows.indexWhere((e) => e['id'] == key.episode);
    if (i < 0) return null;
    final target = i + direction;
    while (target == rows.length && playlist['next'] != null) {
      final String cursor = playlist['next'];
      if (_pages.contains(cursor)) return null;
      final request = host.requestId();
      if (job == null) {
        refreshing = request;
      } else {
        job.request = request;
      }
      try {
        final page = await host.episodes(
          key.plugin,
          key.media,
          key.playlist!,
          cursor,
          request,
        );
        if (closed || job?.cancelled == true) return null;
        _pages.add(cursor);
        final seen = rows.map((e) => e['id']).toSet();
        rows.addAll(
          (page['items'] as List).cast<Json>().where((e) => seen.add(e['id'])),
        );
        playlist['next'] = _pages.contains(page['next']) ? null : page['next'];
        if (job != null) {
          break; // Never crawl an unbounded sequence of pages speculatively.
        }
      } finally {
        if (job == null) {
          refreshing = null;
        } else {
          job.request = null;
        }
      }
    }
    if (target < 0 || target >= rows.length || rows[target]['locked'] == true) {
      return null;
    }
    return rows[target];
  }

  Future<void> warmNext({bool nearEnd = false}) async {
    if (closed || key.playlist == null) return;
    final job = _next ??= _PreparedNext(host);
    if (job.ready == null) {
      job.begin(() => _prepareNext(job));
    } else {
      await job.ready;
      if (job != _next || closed) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (job.media != null && job.until > now + _expirySafety.inMilliseconds) {
        if (job.warmUntil == null ||
            nearEnd && !DateTime.now().isBefore(job.warmUntil!)) {
          unawaited(job.warm(job.position));
        }
        return;
      }
      if (!job.canRetry(DateTime.now(), nearEnd)) return;
      job.begin(() => _prepareNext(job));
    }
    await job.ready;
  }

  Future<void> _prepareNext(_PreparedNext job) async {
    try {
      if (job.key == null) {
        final row = await _neighbor(1, job);
        if (row == null || job.cancelled || closed) {
          job.empty();
          return;
        }
        job.key = EpisodeKey(key.plugin, key.media, key.playlist, row['id']);
      }
      final next = job.key!;
      job.key = next;
      final prior = await host.progress(next);
      if (job.cancelled || closed) return;
      final id = job.request = host.requestId();
      final prepared = await host.prepareNext(next, id);
      job.request = null;
      if (job.cancelled || closed) {
        await host.release(prepared['sessionId']);
        return;
      }
      job.media = prepared;
      final now = DateTime.now().millisecondsSinceEpoch;
      final int? deadline = prepared['playback']['expiresAt'];
      final ttl = now + _prefetchTtl.inMilliseconds;
      job.until =
          ((deadline == null ? ttl : deadline.clamp(now, ttl)) -
                  _expirySafety.inMilliseconds)
              .clamp(now, ttl);
      if (job.until <= now + _expirySafety.inMilliseconds) {
        await job.expire();
        job.fail(DateTime.now());
        return;
      }
      job.setReady(now);
      job.expiry = Timer(Duration(milliseconds: job.until - now), job.expire);
      final num position = prior == null
          ? prepared['playback']['resumeSec'] ?? 0
          : prior['completed'] == true
          ? 0
          : prior['positionSec'] ?? 0;
      unawaited(job.warm(position.toDouble()));
    } on PluginFailure catch (e) {
      // A speculative failure must never interrupt the active episode. Keep
      // the key so later near-end callbacks can retry after the cooldown.
      job.fail(DateTime.now(), e);
    } finally {
      job.request = null;
    }
  }

  Future<void> cancelNext() async {
    final job = _next;
    _next = null;
    await job?.dispose();
  }

  Future<Json?> takePrepared(EpisodeKey target) async {
    final job = _next;
    if (job == null) return null;
    if (job.key?.episode != target.episode ||
        key.playlist != target.playlist ||
        key.media != target.media ||
        key.plugin != target.plugin) {
      await cancelNext();
      return null;
    }
    await job.ready;
    if (job != _next || closed) return null;
    final media = job.media;
    if (media == null || DateTime.now().millisecondsSinceEpoch >= job.until) {
      await cancelNext();
      return null;
    }
    _next = null;
    job.detach();
    try {
      await host.stopPreload(media['sessionId']);
      await host.activity(media, true);
      if (!closed) return media;
    } on PluginFailure {
      // Removed or invalidated by a provider change. Resolve again for play.
    }
    await host.release(media['sessionId']);
    return null;
  }

  Future<PlaybackSession?> adjacentEpisode(int direction) async {
    if (direction != 1) {
      await cancelNext();
    } else {
      await _next?.ready;
    }
    final episode = await _neighbor(direction, null);
    if (episode == null || closed) return null;
    final next = EpisodeKey(key.plugin, key.media, key.playlist, episode['id']);
    final prior = await host.progress(next);
    if (closed) return null;
    final request = host.requestId();
    refreshing = request;
    try {
      final warm = await takePrepared(next);
      if (closed) {
        if (warm != null) await host.release(warm['sessionId']);
        return null;
      }
      final prepared = warm ?? await host.prepare(next, request);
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
        reportProgress: reportProgress,
      );
    } finally {
      refreshing = null;
    }
  }

  @override
  Future<void> close() async {
    await super.close();
    await _writes;
  }
}

class _PreparedNext {
  _PreparedNext(this.host);
  final Hpp host;
  Future<void>? ready;
  EpisodeKey? key;
  Json? media;
  String? request;
  bool cancelled = false;
  bool claimed = false;
  String status = 'idle';
  int attempts = 0;
  int warmFailures = 0, warmSuccesses = 0;
  bool terminal = false, nearEndRetried = false;
  bool warming = false;
  DateTime? retryAfter, warmUntil, warmAfter;
  double position = 0;
  int until = 0;
  Timer? expiry, retry;

  void begin(Future<void> Function() action) {
    status = 'pending';
    ready = action().whenComplete(() {
      if (status == 'pending') status = 'ready';
    });
  }

  void setReady(int now) {
    status = 'ready';
    attempts = 0;
    nearEndRetried = false;
    warmFailures = 0;
    warmSuccesses = 0;
    warmUntil = null;
    warmAfter = null;
    retryAfter = DateTime.fromMillisecondsSinceEpoch(
      now + const Duration(seconds: 30).inMilliseconds,
    );
  }

  void fail(DateTime now, [PluginFailure? error]) {
    status = 'failed';
    attempts++;
    terminal =
        error != null &&
        (error.fields['retryable'] == false ||
            const {
              'AUTH_REQUIRED',
              'AUTH_INVALID',
              'AUTH_EXPIRED',
              'NOT_FOUND',
              'CONTENT_LOCKED',
              'UPSTREAM_CHANGED',
              'INTERACTION_REQUIRED',
              'INVALID_ARGUMENT',
              'STORAGE_FULL',
              'UNSUPPORTED',
            }.contains(error.code));
    final num? seconds = error?.fields['retryAfterSec'];
    final delay = seconds != null
        ? Duration(milliseconds: (seconds * 1000).ceil())
        : error?.code == 'RATE_LIMITED'
        ? const Duration(seconds: 60)
        : PlaybackSession._prepareRetryDelay;
    retryAfter = now.add(
      delay < PlaybackSession._prepareRetryDelay
          ? PlaybackSession._prepareRetryDelay
          : delay,
    );
  }

  void empty() {
    status = 'empty';
    terminal = true;
  }

  bool canRetry(DateTime now, bool nearEnd) {
    if (cancelled ||
        terminal ||
        (status != 'failed' && status != 'expired') ||
        retryAfter != null && now.isBefore(retryAfter!)) {
      return false;
    }
    if (attempts < 3) return true;
    if (!nearEnd || nearEndRetried) return false;
    nearEndRetried = true;
    return true;
  }

  Future<void> warm(double position) async {
    if (cancelled ||
        media == null ||
        claimed ||
        warming ||
        warmFailures >= 3 ||
        warmSuccesses >= 12 ||
        warmAfter != null && DateTime.now().isBefore(warmAfter!)) {
      return;
    }
    this.position = position;
    warming = true;
    final prepared = media!;
    try {
      final result = await host.preload(prepared['sessionId'], position);
      if (cancelled || media != prepared) return;
      if (result.bytes > 0 && result.ttlMs > 0) {
        warmFailures = 0;
        warmSuccesses++;
        warmUntil = DateTime.now().add(Duration(milliseconds: result.ttlMs));
        warmAfter = DateTime.now().add(const Duration(seconds: 1));
      } else {
        _retryWarm(position);
      }
    } on PluginFailure {
      if (!cancelled && media == prepared) _retryWarm(position);
    } finally {
      warming = false;
    }
  }

  void _retryWarm(double position) {
    warmFailures++;
    warmAfter = DateTime.now().add(const Duration(seconds: 10));
    if (warmFailures < 3) {
      retry?.cancel();
      retry = Timer(const Duration(seconds: 10), () => warm(position));
    }
  }

  void detach() {
    cancelled = true;
    claimed = true;
    expiry?.cancel();
    retry?.cancel();
    media = null;
  }

  Future<void> expire() async {
    if (cancelled) return;
    expiry?.cancel();
    retry?.cancel();
    final prepared = media;
    media = null;
    status = 'expired';
    if (prepared != null) await host.release(prepared['sessionId']);
  }

  Future<void> dispose() async {
    if (cancelled) return;
    final prepared = media;
    detach();
    if (request case final id?) await host.cancel(id);
    if (prepared != null) await host.release(prepared['sessionId']);
  }
}
