import 'dart:async';

import 'package:hghub/features/hpp/search.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';
import 'package:hghub/preferences.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  final cloudCalls = <String>[];
  @override
  Future<void> interact(
    String id,
    String method,
    String media,
    bool on,
    String request, {
    String? folder,
  }) async {
    cloudCalls.add('$method:$media:$on:$folder');
    if (!on) throw PluginFailure({'code': 'NETWORK', 'message': '操作失败'});
  }

  @override
  Future<List<Json>> folders(String id, String request) async => [
    {'id': 'a', 'label': '电影'},
  ];
  @override
  Future<void> follow(
    String id,
    String author,
    bool on,
    String request,
  ) async => cloudCalls.add('follow:$author:$on');
  int ticks = 0;
  @override
  Future<Json> tickUpdates() async => {'changed': ++ticks == 1};

  Json? sentTarget;
  Json? likedComment;
  Json? sent;
  @override
  Future<Json> detail(String id, String media, String request) async => {
    'id': media,
    'title': '剧名',
    'description': '剧集简介',
    'author': {'id': 'author', 'name': '作者'},
    'playlists': [
      {
        'id': 'p',
        'episodes': [
          {'id': 'e', 'label': '第一集'},
        ],
      },
    ],
  };
  @override
  Future<Json> comments(
    String id,
    String media,
    String request, {
    String? episode,
    String? cursor,
  }) async => {
    'items': [
      {
        'id': 'c',
        'author': {'name': '观众'},
        'text': '测试评论',
      },
    ],
  };
  @override
  Future<Json> commentPage(
    String id,
    Json target,
    String request, {
    String? cursor,
  }) async => {
    'items': [
      {
        'id': 'c',
        'author': {'name': '观众'},
        'text': '测试评论',
      },
    ],
  };
  @override
  Future<Json?> sendComment(
    String id,
    Json target,
    String text,
    String request,
  ) async {
    sentTarget = target;
    sent = {'text': text};
    return {
      'id': 'mine',
      'author': {'name': '我'},
      'text': text,
    };
  }

  @override
  Future<void> likeComment(
    String id,
    String commentId,
    bool on,
    String request,
  ) async {
    likedComment = {'commentId': commentId, 'on': on};
  }

  final updates = Completer<Json>();
  @override
  Future<Json> startupUpdates() => updates.future;
  int serial = 0, lists = 0;
  @override
  void dispose() {}
  final requested = <String>[];
  final opened = <String>[];
  @override
  String requestId() => 'request-${++serial}';
  @override
  Future<List<Plugin>> list() async {
    lists++;
    return [
      for (final id in ['feed', 'restricted'])
        Plugin({
          'meta': {'id': id, 'name': id, 'mature': id == 'restricted'},
          'status': 'ready',
          'enabled': true,
          'methods': ['feed.list', 'home.getSections', 'media.resolvePlayback'],
        }),
    ];
  }

  @override
  Future<Json> recommendations(
    String id,
    String method,
    String request, {
    String? category,
    String? cursor,
  }) async {
    requested.add('$id/$method');
    return {
      'items': [
        for (final i in [1, 2, 2])
          {'id': '$i', 'title': 'title$i', 'entryEpisodeId': 'e$i'},
      ],
      'next': 'same',
    };
  }

  @override
  Future<Json?> progress(EpisodeKey key) async {
    opened.add(key.episode);
    throw PluginFailure({'code': 'TIMEOUT', 'message': 'timeout'});
  }
}

void main() {
  testWidgets(
    'Cloud actions select folders, keep confirmed state on failure and follow the author',
    (t) async {
      final host = _Host();
      final plugin = Plugin({
        'meta': {'id': 'p', 'name': '来源'},
        'enabled': true,
        'status': 'ready',
        'methods': [
          'interact.like',
          'interact.favorite',
          'interact.follow',
          'library.listFolders',
        ],
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EpisodePicker(
              hpp: host,
              plugin: plugin,
              item: {'id': 'm', 'title': '剧名'},
              initial: '详情',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final text in ['云端收藏', '电影', '作者关注', '关注作者', '云端点赞', '云端点赞']) {
        await t.tap(find.text(text));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(host.cloudCalls, [
        'interact.favorite:m:true:a',
        'follow:author:true',
        'interact.like:m:true:null',
        'interact.like:m:false:null',
      ]);
      expect(find.text('已关注'), findsOneWidget);
      expect(find.textContaining('操作失败'), findsOneWidget);
      expect(
        t.widget<FilterChip>(find.widgetWithText(FilterChip, '云端点赞')).selected,
        isTrue,
      );
    },
  );
  testWidgets(
    'Windows home starts during handwriting without waiting for updates',
    (t) async {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        window,
        (call) async => null,
      );
      final host = _Host();
      final signature = await t.runAsync(Signature.load);
      await t.pumpWidget(
        MaterialApp(
          home: Startup(
            signature: signature!,
            child: Preview(toggle: () {}, openHost: () async => host),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(host.lists, 1);
      expect(host.requested, isNotEmpty);
      expect(host.opened, hasLength(1));
      host.updates.complete({'changed': false});
      await t.pumpAndSettle();
      expect(host.opened, hasLength(1));
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(host.ticks, 1);
      expect(host.lists, 2);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
      expect(host.ticks, 1);
    },
  );
  testWidgets(
    'Android home starts behind handwriting with one source snapshot',
    (t) async {
      final host = _Host();
      final signature = await t.runAsync(Signature.load);
      preferences.set('mobileOrder', ['removed', 'restricted']);
      addTearDown(() => preferences.set('mobileOrder', <String>[]));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 640);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        MaterialApp(
          home: Startup(
            signature: signature!,
            child: MobilePreview(toggle: () {}, openHost: () async => host),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(host.lists, 1);
      expect(host.requested, isNotEmpty);
      expect(host.opened, hasLength(1));
      expect(
        t
            .widget<HomeFeed>(find.byType(HomeFeed))
            .initialPlugins!
            .map((p) => p.id),
        ['restricted', 'feed'],
      );
      expect(find.byTooltip('搜索').hitTestable(), findsNothing);
      host.updates.complete({'changed': false});
      await t.pump(const Duration(milliseconds: 1350));
      expect(t.takeException(), isNull);
      await t.pumpAndSettle();
      expect(host.opened, hasLength(1));
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(host.ticks, 1);
      expect(host.lists, 2);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
      expect(host.ticks, 1);
    },
  );
  testWidgets('Right panel switches media tabs and closes before player', (
    tester,
  ) async {
    final host = _Host();
    final plugin = Plugin({
      'meta': {'id': 'demo', 'name': '来源'},
      'methods': ['comments.list', 'comments.send', 'comments.like'],
      'enabled': true,
      'status': 'ready',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMediaPanel(
                context: context,
                builder: (_) => EpisodePicker(
                  hpp: host,
                  plugin: plugin,
                  item: {'id': 'm', 'title': '剧名'},
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(EpisodePicker)).dx, greaterThan(400));
    expect(find.text('第一集'), findsOneWidget);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('剧集简介'), findsOneWidget);
    expect(tester.getSize(find.byType(EpisodePicker)).height, lessThan(280));
    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();
    expect(find.text('测试评论'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新增评论');
    await tester.tap(find.byTooltip('发送评论'));
    await tester.pumpAndSettle();
    expect(find.text('新增评论'), findsOneWidget);
    expect(host.sentTarget, {'kind': 'media', 'mediaId': 'm'});
    await tester.tap(find.widgetWithText(TextButton, '点赞').first);
    await tester.pumpAndSettle();
    expect(host.likedComment, {'commentId': 'c', 'on': true});
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EpisodePicker), findsNothing);
    tester.view.physicalSize =
        const Size(360, 640) * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('剧集简介'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(EpisodePicker), findsNothing);
  });

  testWidgets(
    'Home waits for manual start, de-duplicates pages and turns only after settling',
    (tester) async {
      preferences.set('autoplay', false);
      addTearDown(() => preferences.set('autoplay', true));
      final host = _Host();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Material(
            child: HomeFeed(
              host: host,
              more: () {},
              full: false,
              onFull: () {},
              manage: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(host.requested, isEmpty);
      await tester.tap(find.text('开始首页播放'));
      await tester.pumpAndSettle();
      expect(host.requested, ['feed/feed.list', 'feed/feed.list']);
      expect(find.byType(Scrollbar), findsNothing);
      expect(host.opened, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(host.opened, hasLength(1));
      await tester.pumpAndSettle();
      expect(host.opened.toSet(), hasLength(2));
      expect(find.byTooltip('下一条'), findsNothing);
      await tester.tap(find.byTooltip('上一条'));
      await tester.pumpAndSettle();
      expect(host.opened.last, host.opened.first);
      expect(host.opened, hasLength(3));
    },
  );
}
