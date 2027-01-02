import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/playback/session.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  int serial = 0;
  bool fail = false;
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
  Future<int> preload(String session, double position) async {
    calls.add('bytes:$session:$position');
    return 2048;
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

  test('manual non-adjacent navigation releases speculative media', () async {
    final host = _Host();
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
              {'id': 'e2', 'index': 2},
            ],
          },
        ],
      },
      {'sessionId': 'current', 'url': 'local://current', 'playback': {}},
      null,
      'Title · 1',
    );

    await session.warmNext();
    expect(await session.adjacentEpisode(-1), isNull);
    expect(host.calls, contains('release:warm'));
    await session.close();
  });
}
