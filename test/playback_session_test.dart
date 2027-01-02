import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/playback/session.dart';
import 'package:hpp_flutter/hpp_flutter.dart';
import 'package:media_kit/media_kit.dart';

class _Host extends Fake implements Hpp {
  @override
  Future<void> reportProgress(
    EpisodeKey key,
    String event,
    double position,
    double duration,
  ) async {
    calls.add('${key.episode}:$event');
    if (event == 'heartbeat') {
      throw PluginFailure({'code': 'NETWORK', 'message': 'offline'});
    }
  }

  int serial = 0;
  bool fail = false;
  PluginFailure? failure;
  int warmTtlMs = 120000;
  Completer<Json>? pending;
  final preparing = Completer<void>();
  int? nextExpiresAt;
  Completer<Json>? delayedEpisodes;
  final calls = <String>[];
  final cancelled = <String>[];
  @override
  String requestId() => 'r${++serial}';
  @override
  Future<Json?> progress(EpisodeKey key) async {
    calls.add('progress:${key.episode}');
    return null;
  }

  @override
  Future<Json> episodes(
    String id,
    String media,
    String playlist,
    String cursor,
    String request,
  ) async {
    if (delayedEpisodes case final pending?) return pending.future;
    return {
      'items': [
        {'id': 'e2', 'index': 2, 'label': '02'},
      ],
      'next': null,
    };
  }

  @override
  Future<Json> prepareNext(EpisodeKey key, String request) async {
    calls.add('prepare:${key.episode}');
    if (pending != null) {
      preparing.complete();
      return pending!.future;
    }
    if (failure case final error?) throw error;
    if (fail) {
      throw PluginFailure({'code': 'NETWORK', 'message': 'unavailable'});
    }
    return {
      'sessionId': 'warm',
      'url': 'local://warm',
      'playback': {
        'resumeSec': 0,
        ...?nextExpiresAt == null ? null : {'expiresAt': nextExpiresAt},
      },
    };
  }

  @override
  Future<({int bytes, int ttlMs})> preload(
    String session,
    double position,
  ) async {
    calls.add('bytes:$session:$position');
    return (bytes: 2048, ttlMs: warmTtlMs);
  }

  @override
  Future<void> stopPreload(String session) async {
    calls.add('stop:$session');
  }

  @override
  Future<void> activity(Json media, bool playing) async {
    calls.add('activity:$playing');
  }

  @override
  Future<Json> prepare(
    EpisodeKey key,
    String request, {
    int? stream,
    String? server,
    String? resolver,
    String? host,
  }) async {
    calls.add('play:${key.episode}');
    return {'sessionId': 'cold', 'url': 'local://cold', 'playback': {}};
  }

  @override
  Future<void> release(String id) async {
    calls.add('release:$id');
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
  }

  @override
  Future<void> remember(String id, Json item) async {}
  @override
  Future<void> save(
    EpisodeKey key,
    double position,
    double duration,
    bool completed,
  ) async {}
}

void main() {
  test(
    'cloud reports follow playback, throttle heartbeats and isolate failures',
    () async {
      final host = _Host();
      final session = PlaybackSession(
        host,
        const EpisodeKey('src', 'm', 'p', 'e1'),
        {},
        {'playback': {}},
        null,
        'title',
        reportProgress: true,
      );
      void update(int second, {bool playing = true, bool completed = false}) {
        session.report(
          PlayerState(
            playing: playing,
            completed: completed,
            position: Duration(seconds: second),
          ),
          DateTime(2027, 1, 1, 0, 0, second),
        );
      }

      update(0);
      update(1);
      update(10, playing: false);
      update(11, playing: false);
      update(12);
      update(30);
      update(31);
      update(35, playing: false, completed: true);
      update(35, playing: false, completed: true);
      await Future<void>.delayed(Duration.zero);
      expect(host.calls, ['e1:start', 'e1:pause', 'e1:heartbeat', 'e1:end']);
    },
  );
  test('prepared next episode is promoted and not prepared twice', () async {
    final host = _Host();
    final Json playlist = {
      'id': 'p',
      'episodes': [
        {'id': 'e1', 'index': 1},
      ],
      'next': 'page-2',
    };
    final session = PlaybackSession(
      host,
      const EpisodeKey('src', 'm', 'p', 'e1'),
      {
        'id': 'm',
        'title': 'Title',
        'playlists': [playlist],
      },
      {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
      null,
      'Title · 1',
    );
    await session.warmNext();
    await Future<void>.delayed(Duration.zero);
    expect(host.calls, contains('prepare:e2'));
    expect(host.calls, contains('bytes:warm:0.0'));
    final next = await session.adjacentEpisode(1);
    expect(next?.key.episode, 'e2');
    expect(next?.media['sessionId'], 'warm');
    expect(host.calls, contains('stop:warm'));
    expect(host.calls, contains('activity:true'));
    expect(host.calls.where((e) => e == 'play:e2'), isEmpty);
    await session.close();
    await next?.close();
  });

  test(
    'failed speculative preparation falls back to ordinary playback',
    () async {
      final host = _Host()..fail = true;
      final Json playlist = {
        'id': 'p',
        'episodes': [
          {'id': 'e1', 'index': 1},
          {'id': 'e2', 'index': 2},
        ],
      };
      final session = PlaybackSession(
        host,
        const EpisodeKey('src', 'm', 'p', 'e1'),
        {
          'id': 'm',
          'title': 'Title',
          'playlists': [playlist],
        },
        {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
        null,
        'Title · 1',
      );
      await session.warmNext();
      expect(host.calls, contains('prepare:e2'));
      final next = await session.adjacentEpisode(1);
      expect(next?.media['sessionId'], 'cold');
      expect(host.calls, contains('play:e2'));
      await session.close();
      await next?.close();
    },
  );

  test(
    'near-expired speculative media is released and prepared cold',
    () async {
      final host = _Host()
        ..nextExpiresAt = DateTime.now().millisecondsSinceEpoch + 1000;
      final playlist = {
        'id': 'p',
        'episodes': [
          {'id': 'e1', 'index': 1},
          {'id': 'e2', 'index': 2},
        ],
      };
      final session = PlaybackSession(
        host,
        const EpisodeKey('src', 'm', 'p', 'e1'),
        {
          'id': 'm',
          'title': 'Title',
          'playlists': [playlist],
        },
        {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
        null,
        'Title · 1',
      );

      await session.warmNext();
      expect(host.calls, contains('release:warm'));
      final next = await session.adjacentEpisode(1);
      expect(next?.media['sessionId'], 'cold');
      expect(host.calls, contains('play:e2'));
      await session.close();
      await next?.close();
    },
  );

  test('closing during speculative page loading cancels the request', () async {
    final host = _Host()..delayedEpisodes = Completer<Json>();
    final session = PlaybackSession(
      host,
      const EpisodeKey('src', 'm', 'p', 'e1'),
      {
        'id': 'm',
        'title': 'Title',
        'playlists': [
          {
            'id': 'p',
            'episodes': [
              {'id': 'e1', 'index': 1},
            ],
            'next': 'page-2',
          },
        ],
      },
      {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
      null,
      'Title · 1',
    );

    final warming = session.warmNext();
    await Future<void>.delayed(Duration.zero);
    await session.close();
    expect(host.cancelled, contains('r1'));
    host.delayedEpisodes!.complete({
      'items': [
        {'id': 'e2', 'index': 2},
      ],
      'next': null,
    });
    await warming;
    expect(host.calls.where((call) => call.startsWith('prepare:')), isEmpty);
  });

  PlaybackSession fixture(_Host host) => PlaybackSession(
    host,
    const EpisodeKey('src', 'm', 'p', 'e1'),
    {
      'id': 'm',
      'title': 'Title',
      'playlists': [
        {
          'id': 'p',
          'episodes': [
            {'id': 'e1', 'index': 1},
            {'id': 'e2', 'index': 2},
          ],
        },
      ],
    },
    {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
    null,
    'Title · 1',
  );

  test('manual non-adjacent navigation releases speculative media', () async {
    final host = _Host();
    final session = fixture(host);
    await session.warmNext();
    expect(await session.adjacentEpisode(-1), isNull);
    expect(host.calls, contains('release:warm'));
    await session.close();
  });

  test(
    'manual skip cancels slow preparation and releases late result',
    () async {
      final host = _Host();
      final session = fixture(host);
      host.pending = Completer<Json>();
      final warming = session.warmNext();
      await host.preparing.future;
      expect(
        await session
            .takePrepared(const EpisodeKey('src', 'm', 'p', 'e3'))
            .timeout(const Duration(seconds: 1)),
        isNull,
      );
      expect(host.cancelled, ['r1']);
      host.pending!.complete({'sessionId': 'warm'});
      await warming;
      expect(host.calls, contains('release:warm'));
      await session.close();
    },
  );
}
