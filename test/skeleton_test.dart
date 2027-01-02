import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/catalog.dart';
import 'package:hghub/features/hpp/search.dart';
import 'package:hghub/main.dart';
import 'package:hghub/skeleton.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _SlowHost extends Fake implements Hpp {
  final plugins = Completer<List<Plugin>>();
  final groups = Completer<List<Json>>();
  final entries = Completer<List<Json>>();
  final pages = <Completer<Json>>[];
  @override
  String requestId() => 'req-${pages.length}';
  @override
  Future<List<Plugin>> list() => plugins.future;
  @override
  Future<List<Json>> library() => entries.future;
  @override
  Future<List<Json>> categories(String id, String request) => groups.future;
  @override
  Future<Json> detail(String id, String media, String request) => pending();
  @override
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
    Map<String, List<String>> filters = const {},
  }) => pending();
  @override
  Future<Json> catalogPage(
    String id,
    String category,
    String request, {
    String? cursor,
    String? sort,
    Map<String, List<String>> filters = const {},
  }) => pending();
  Future<Json> pending() {
    final page = Completer<Json>();
    pages.add(page);
    return page.future;
  }
}

void main() {
  final plugin = Plugin({
    'meta': {'id': 'slow', 'name': '慢来源'},
    'methods': ['search.search', 'media.getDetail', 'catalog.list'],
    'status': 'ready',
    'enabled': true,
  });

  Widget screen(Widget child, {bool compact = true}) => MaterialApp(
    home: Scaffold(
      body: SizedBox(width: compact ? 360 : 780, child: child),
    ),
  );

  testWidgets('Mobile library replaces its grid with the empty state', (
    t,
  ) async {
    final host = _SlowHost()..plugins.complete([]);
    await t.pumpWidget(
      screen(
        Profile(
          host: host,
          compact: true,
          rail: 0,
          toggle: () {},
          play: (_) {},
          playing: false,
        ),
      ),
    );
    expect(find.byType(PosterSkeleton), findsWidgets);
    host.entries.complete([]);
    await t.pumpAndSettle();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text('暂无观看记录'), findsOneWidget);
  });

  testWidgets('Home waits for sources without a playback spinner', (t) async {
    final host = _SlowHost();
    await t.pumpWidget(
      screen(HomeFeed(host: host, full: false, onFull: () {}, manage: () {})),
    );
    expect(find.byType(HomeSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    host.plugins.complete([]);
    await t.pumpAndSettle();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text('添加片源'), findsOneWidget);
  });

  testWidgets('Catalog tree, shelf and grid settle to an empty result', (
    t,
  ) async {
    final host = _SlowHost();
    await t.pumpWidget(
      screen(Catalog(host: host, plugin: plugin, compact: true, play: (_) {})),
    );
    expect(find.byType(PosterSkeleton), findsWidgets);
    host.groups.complete([
      {'id': 'all', 'label': '全部'},
    ]);
    await t.pump();
    await t.pump();
    expect(find.byType(PosterSkeleton), findsWidgets);
    await t.tap(find.text('全部'));
    await t.pump();
    expect(
      find.descendant(
        of: find.byType(SliverGrid),
        matching: find.byType(PosterSkeleton),
      ),
      findsWidgets,
    );
    host.pages.single.complete({'items': []});
    await t.pumpAndSettle();
    expect(find.byType(Skeleton), findsNothing);
    expect(find.text('暂无内容'), findsOneWidget);
  });

  for (final compact in [true, false]) {
    testWidgets(
      'Search keeps existing posters while paging, compact=$compact',
      (t) async {
        final host = _SlowHost();
        await t.pumpWidget(
          screen(
            SourceSearch(
              hpp: host,
              plugins: [plugin],
              play: (_) {},
              onBack: compact ? () {} : null,
            ),
            compact: compact,
          ),
        );
        await t.enterText(find.byType(TextField), 'test');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pump();
        expect(find.byType(PosterSkeleton), findsWidgets);
        expect(find.text('没有搜索结果'), findsNothing);
        host.pages.single.completeError(
          PluginFailure({'code': 'TIMEOUT', 'message': '超时'}),
        );
        await t.pumpAndSettle();
        expect(find.byType(Skeleton), findsNothing);
        await t.tap(find.text('重试'));
        await t.pump();
        expect(find.byType(PosterSkeleton), findsWidgets);
        host.pages.last.complete({
          'items': [
            {'id': '1', 'title': '作品一'},
          ],
          'next': 'page2',
        });
        await t.pumpAndSettle();
        await t.tap(find.text('慢来源'));
        await t.pumpAndSettle();
        await t.tap(find.text('加载更多'));
        await t.pump();
        expect(find.byType(Skeleton), findsNothing);
        expect(find.text('作品一'), findsOneWidget);
        host.pages.last.complete({
          'items': [
            {'id': '2', 'title': '作品二'},
          ],
        });
        await t.pumpAndSettle();
        expect(find.text('作品二'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'Episode picker keeps the title while loading with motion disabled',
    (t) async {
      final host = _SlowHost()..plugins.complete([]);
      await t.pumpWidget(
        screen(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: EpisodePicker(
              hpp: host,
              plugin: plugin,
              item: const {'id': 'movie', 'title': '片名'},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('片名'), findsOneWidget);
      expect(find.byType(Skeleton), findsOneWidget);
      await t.tap(find.text('详情'));
      await t.pumpAndSettle();
      expect(find.text('暂无简介'), findsNothing);
      host.pages.single.complete({
        'id': 'movie',
        'title': '片名',
        'description': '正文',
        'playlists': [
          {'id': 'p', 'episodes': []},
        ],
      });
      await t.pumpAndSettle();
      expect(find.text('正文'), findsOneWidget);
      expect(find.byType(Skeleton), findsNothing);
    },
  );
}
