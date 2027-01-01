import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';
import 'package:hghub/preferences.dart';
import 'package:hghub/playback/session.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  final calls = <String>[];
  int serial = 0;
  int cleared = 0;
  @override
  Future<Json> storageUsage() async => {
    'disk': 2048,
    'library': 512,
    'media': 0,
    'http': cleared == 0 ? 128 : 0,
    'expired': 0,
    'plugins': [
      {'name': '测试源', 'disk': 1024},
    ],
  };
  @override
  Future<Json> clearCache() async {
    cleared++;
    return storageUsage();
  }

  @override
  String requestId() => 'r${serial++}';
  @override
  Future<List<Json>> library() async => [
    {
      'pluginId': 'demo',
      'mediaId': 'film',
      'favorite': true,
      'updatedAt': 3,
      'item': {'title': '记录'},
      'lastProgress': {'at': 2, 'positionSec': 20, 'durationSec': 60},
    },
  ];
  @override
  Future<List<Plugin>> list() async => [];
  @override
  Future<Json> updateState() async => {
    'policy': {'checkOnStartup': false, 'autoInstall': false},
  };
  @override
  Future<Json> proxy() async => {'mode': 'system'};
  @override
  Future<bool> strict() async => true;
  @override
  Future<Json> resolverPrefs() async => {};
  @override
  Future<Json?> progress(EpisodeKey key) async => null;
  @override
  Future<Json> prepare(
    EpisodeKey key,
    String request, {
    int? stream,
    String? server,
    String? resolver,
    String? host,
  }) async {
    calls.add('${key.episode}/$stream');
    return {
      'sessionId': 'new',
      'playback': {},
      'choices': {
        'source': {
          'streamIndex': 1,
          'streams': [
            {'index': 0},
            {'index': 1},
          ],
        },
      },
    };
  }

  @override
  Future<void> release(String id) async {
    calls.add('release/$id');
  }
}

void main() {
  testWidgets('Compact profile at phone width', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 640);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Profile(
            host: _Host(),
            rail: 0,
            compact: true,
            playing: false,
            toggle: () {},
            play: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('在看'), findsOneWidget);
    await t.tap(find.text('管理'));
    await t.pumpAndSettle();
    await t.tap(find.text('记录'));
    await t.pumpAndSettle();
    expect(find.text('删除所选 (1)'), findsOneWidget);
    await t.tap(find.text('收藏').last);
    await t.pumpAndSettle();
    expect(find.text('记录'), findsOneWidget);
    await t.tap(find.text('设置'));
    await t.pumpAndSettle();
    expect(find.text('底部导航显示图标'), findsOneWidget);
    expect(find.text('首页播放片源'), findsOneWidget);
  });
  test('App settings survive reopening', () {
    final dir = Directory.systemTemp.createTempSync('hghub-preferences-');
    addTearDown(() => dir.deleteSync(recursive: true));
    Preferences()
      ..open(dir.path)
      ..set('columns', 6)
      ..set('start', 4)
      ..set('mute', true);
    final restored = Preferences()..open(dir.path);
    expect([restored.columns, restored.start, restored.muted], [6, 4, true]);
  });
  test('Fallback visits another stream once and adjacent playback respects the playlist', () async {
    final host = _Host();
    final media = await host.prepare(
      const EpisodeKey('p', 'm', 'season', '1'),
      'initial',
    );
    final session = PlaybackSession(
      host,
      const EpisodeKey('p', 'm', 'season', '1'),
      {
        'title': '影片',
        'playlists': [
          {
            'id': 'season',
            'episodes': [
              {'id': '1'},
              {'id': '2', 'index': 2},
              {'id': '3', 'locked': true},
            ],
          },
        ],
      },
      media,
      null,
      '影片',
    );
    expect(await session.switchStream(), true);
    expect(await session.switchStream(), false);
    expect(await session.adjacentEpisode(-1), isNull);
    final next = await session.adjacentEpisode(1);
    expect(next!.key.episode, '2');
    expect(await next.adjacentEpisode(1), isNull);
    expect((await next.adjacentEpisode(-1))!.key.episode, '1');
    expect(host.calls, ['1/null', '1/0', 'release/new', '2/null', '1/null']);
  });
  testWidgets(
    'Profile keeps history for missing providers and shows settings',
    (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      t.view.physicalSize = const Size(1260, 750);
      final host = _Host();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Profile(
              host: host,
              rail: 260,
              toggle: () {},
              play: (_) {},
              playing: false,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('来源不可用'), findsOneWidget);
      await t.tap(find.text('偏好设置'));
      await t.pumpAndSettle();
      expect(find.text('1 部收藏  ·  1 条历史'), findsOneWidget);
      expect(find.text('严格安全模式'), findsOneWidget);
      expect(find.text('启动后打开'), findsOneWidget);
      expect(find.text('预加载下一集'), findsOneWidget);
      expect(find.text('离线缓存'), findsNothing);
      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await tap('存储占用');
      expect(find.text('测试源'), findsOneWidget);
      expect(find.text('插件网络响应'), findsOneWidget);
      await tap('完成');
      await tap('清理缓存');
      await tap('取消');
      expect(host.cleared, 0);
      await tap('清理缓存');
      await tap('清理缓存');
      expect(host.cleared, 1);
      expect(find.textContaining('已清理'), findsOneWidget);
    },
  );
}
