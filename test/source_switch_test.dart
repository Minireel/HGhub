import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/search.dart';
import 'package:hghub/playback/session.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _SwitchHost extends Fake implements Hpp {
  int serial = 0;
  bool failPrepare = false;
  bool chooseResolver = false;

  @override
  Future<void> rememberResolver(String site, String id) async =>
      calls.add('remember:$site:$id');
  bool delaySearch = false;
  Json? targetProgress;
  final calls = <String>[];
  final pendingSearch = <Completer<Json>>[];

  @override
  String requestId() => 'switch-${++serial}';

  @override
  Future<List<Plugin>> list() async => [originPlugin, targetPlugin];

  @override
  Future<List<Json>> linkedSources(String id, String media) async => [];

  @override
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
    Map<String, List<String>> filters = const {},
  }) async {
    calls.add('search:$id:${cursor ?? 'first'}');
    if (delaySearch) {
      final result = Completer<Json>();
      pendingSearch.add(result);
      return result.future;
    }
    return {
      'items': [
        {
          'id': cursor == null ? 'target-1' : 'target-2',
          'title': '同名作品',
          'type': 'movie',
          'year': 2020,
        },
      ],
      if (cursor == null) 'next': 'page-2',
    };
  }

  @override
  Future<Json> detail(String id, String media, String request) async {
    calls.add('detail:$id:$media');
    final target = id == targetPlugin.id;
    return {
      'id': media,
      'title': '同名作品',
      'year': 2020,
      'playlists': [
        {
          'id': 'main',
          'episodes': [
            {
              'id': target ? 'target-episode' : 'origin-episode',
              'index': 1,
              'label': target ? '目标第一集' : '原来源第一集',
              'season': 1,
              'episodeNumber': 1,
            },
          ],
        },
      ],
    };
  }

  @override
  Future<Json?> progress(EpisodeKey key) async {
    calls.add('progress:${key.plugin}:${key.media}:${key.episode}');
    return key.plugin == targetPlugin.id ? targetProgress : null;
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
    calls.add('prepare:${key.plugin}:${key.episode}');
    final route = {
      'host': 'video.example',
      'forced': false,
      'resolvers': [
        {'id': 'r', 'name': '解析服务'},
      ],
      'selectedId': ?resolver,
    };
    if (chooseResolver && resolver == null) {
      throw PluginFailure({
        'code': 'UNSUPPORTED',
        'message': '选择解析器',
        'playbackChoices': {'resolverRoute': route},
      });
    }
    if (failPrepare) {
      throw PluginFailure({'code': 'NETWORK', 'message': '准备失败'});
    }
    return {
      if (chooseResolver) 'choices': {'resolverRoute': route},
      'sessionId': 'session-${key.plugin}',
      'url': 'local://${key.plugin}',
      'playback': {},
    };
  }

  @override
  Future<void> linkSources(
    String from,
    Json item,
    String to,
    Json target,
  ) async {
    calls.add('link:$from:${item['id']}:$to:${target['id']}');
  }

  @override
  Future<void> release(String id) async => calls.add('release:$id');

  @override
  Future<void> cancel(String id) async => calls.add('cancel:$id');
}

Plugin _plugin(String id, String name) => Plugin({
  'meta': {'id': id, 'name': name, 'kind': 'source', 'version': '1.0.0'},
  'methods': ['media.getDetail', 'media.resolvePlayback', 'search.search'],
  'status': 'ready',
  'enabled': true,
});

final originPlugin = _plugin('origin', '原来源');
final targetPlugin = _plugin('target', '目标来源');

Widget _screen(_SwitchHost host) => MaterialApp(
  home: Scaffold(
    body: EpisodePicker(
      hpp: host,
      plugin: originPlugin,
      item: const {
        'id': 'origin-media',
        'title': '同名作品',
        'type': 'movie',
        'year': 2020,
      },
    ),
  ),
);

void main() {
  testWidgets(
    'resolver preference is opt-in and saved only after preparation',
    (t) async {
      final host = _SwitchHost()..chooseResolver = true;
      await t.pumpWidget(_screen(host));
      await t.pumpAndSettle();
      await t.tap(find.text('原来源第一集'));
      await t.pumpAndSettle();
      expect(
        t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      await t.tap(find.text('记住 video.example 的解析器'));
      await t.pumpAndSettle();
      expect(host.calls.where((s) => s.startsWith('remember:')), isEmpty);
      await t.tap(find.text('解析服务'));
      await t.pumpAndSettle();
      expect(host.calls.last, 'remember:video.example:r');
    },
  );
  testWidgets(
    'source switch keeps paging isolated and exposes the second page',
    (tester) async {
      final host = _SwitchHost();
      await tester.pumpWidget(_screen(host));
      await tester.pumpAndSettle();
      await tester.tap(find.text('换源'));
      await tester.pumpAndSettle();
      expect(find.text('目标第一集'), findsNothing);
      expect(find.text('目标来源 · 加载更多'), findsOneWidget);
      await tester.tap(find.text('目标来源 · 加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('同名作品'), findsWidgets);
      expect(host.calls, contains('search:target:first'));
      expect(host.calls, contains('search:target:page-2'));
    },
  );

  testWidgets('closing a switching source cancels its outstanding search', (
    tester,
  ) async {
    final host = _SwitchHost()..delaySearch = true;
    await tester.pumpWidget(_screen(host));
    await tester.pumpAndSettle();
    await tester.tap(find.text('换源'));
    await tester.pump();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(host.calls.where((call) => call.startsWith('cancel:')), isNotEmpty);
    for (final pending in host.pendingSearch) {
      if (!pending.isCompleted) {
        pending.complete({'items': <Json>[], 'next': null});
      }
    }
  });

  testWidgets('cancelled confirmation does not prepare or link a source', (
    tester,
  ) async {
    final host = _SwitchHost();
    await tester.pumpWidget(_screen(host));
    await tester.pumpAndSettle();
    await tester.tap(find.text('换源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同名作品').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标第一集'));
    await tester.pump();
    expect(find.text('确认换源并播放'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(host.calls.where((call) => call.startsWith('prepare:')), isEmpty);
    expect(host.calls.where((call) => call.startsWith('link:')), isEmpty);
  });

  testWidgets(
    'target progress is used and preparation failure stays in picker',
    (tester) async {
      final host = _SwitchHost()..targetProgress = {'positionSec': 12.0};
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      Future<PlaybackSession?> push(_SwitchHost current) =>
          navigator.currentState!.push<PlaybackSession>(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                body: EpisodePicker(
                  hpp: current,
                  plugin: originPlugin,
                  item: const {
                    'id': 'origin-media',
                    'title': '同名作品',
                    'type': 'movie',
                    'year': 2020,
                  },
                ),
              ),
            ),
          );
      final result = push(host);
      await tester.pumpAndSettle();
      await tester.tap(find.text('换源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同名作品').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标第一集'));
      await tester.pump();
      expect(find.text('使用该来源已有的观看记录'), findsOneWidget);
      await tester.tap(find.text('确认换源并播放'));
      await tester.pumpAndSettle();
      final session = await result;
      expect(session, isNotNull);
      expect(session!.resume, const Duration(seconds: 12));
      expect(host.calls, contains('link:origin:origin-media:target:target-1'));

      final failing = _SwitchHost()..failPrepare = true;
      unawaited(push(failing));
      await tester.pumpAndSettle();
      await tester.tap(find.text('换源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('同名作品').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标第一集'));
      await tester.pump();
      await tester.tap(find.text('确认换源并播放'));
      await tester.pump();
      expect(find.textContaining('准备失败'), findsOneWidget);
      expect(find.byType(EpisodePicker), findsWidgets);
    },
  );
}
