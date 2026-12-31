import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/plugin_center.dart';
import 'package:hghub/features/hpp/search.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  final removed = <String>[];
  final calls = <String>[];
  int serial = 0;
  @override
  String requestId() => 'req-${++serial}';
  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};
  @override
  Future<void> remove(String id) async {
    removed.add(id);
  }

  @override
  Future<Json> search(
    String id,
    String query,
    String request, {
    String? cursor,
  }) async {
    calls.add(id);
    if (id == 'b' && calls.where((v) => v == 'b').length == 1) {
      throw PluginFailure({'code': 'TIMEOUT', 'message': '请求超时'});
    }
    return {
      'items': [
        for (var i = 0; i < 5; i++)
          {'id': '$cursor-$i', 'title': '$id-$cursor-$i'},
      ],
      if (cursor == null) 'next': 'more',
    };
  }
}

void main() {
  final plugins = [
    for (final id in ['a', 'b', 'c'])
      Plugin({
        'meta': {
          'id': id,
          'name': '来源$id',
          'kind': 'source',
          'version': '1.0.0',
          'author': '',
          'description': '',
        },
        'methods': ['search.search'],
        'status': 'ready',
        'enabled': true,
      }),
  ];
  testWidgets(
    'Source rows page independently and retry only the failed source',
    (t) async {
      final h = _Host();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 610,
              child: SourceSearch(
                hpp: h,
                plugins: plugins.take(2).toList(),
                play: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.enterText(find.byType(TextField), 'test');
      expect(h.calls, isEmpty);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.textContaining('请求超时'), findsOneWidget);
      expect(find.text('a-null-0'), findsOneWidget);
      Rect card(int i) =>
          t.getRect(find.byKey(ValueKey<(String, dynamic)>(('a', 'null-$i'))));
      expect(card(1).left - card(0).right, closeTo(22, .1));
      expect(t.getTopLeft(find.text('来源a')).dx, closeTo(card(0).left, .1));
      expect(
        t.getTopRight(find.textContaining('个结果')).dx,
        closeTo(card(3).right, .1),
      );
      expect(
        card(0).top - t.getBottomLeft(find.text('来源a')).dy,
        greaterThanOrEqualTo(10),
      );
      await t.tap(find.byTooltip('下一页').first);
      await t.pumpAndSettle();
      expect(find.text('a-null-4'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(h.calls, ['a', 'b', 'b']);
      expect(find.text('b-null-0'), findsOneWidget);
      await t.tap(find.byTooltip('下一页').first);
      await t.pumpAndSettle();
      expect(find.text('a-more-3'), findsOneWidget);
      await t.tap(find.text('来源a'));
      await t.pumpAndSettle();
      expect(find.text('来源b'), findsNothing);
      await t.tap(find.text('来源a'));
      await t.pumpAndSettle();
      expect(find.text('a-more-3'), findsOneWidget);
    },
  );
  testWidgets(
    'Drag grip reorders, long press and confirm removes selected plugins only',
    (t) async {
      final h = _Host();
      List<Plugin>? order;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PluginCenter(
              hpp: h,
              plugins: plugins,
              reload: () async {},
              rail: 238,
              toggle: () {},
              reorder: (list) => order = list,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.drag(
        find.byType(ReorderableDragStartListener).first,
        const Offset(0, 106),
      );
      await t.pumpAndSettle();
      expect(order?.first.id, 'b');
      await t.longPress(find.text('来源b').first);
      await t.pumpAndSettle();
      await t.tap(find.text('来源c').first);
      await t.pumpAndSettle();
      await t.tap(find.text('批量移除'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(h.removed, isEmpty);
      await t.tap(find.text('确认移除'));
      await t.pumpAndSettle();
      expect(h.removed, ['b', 'c']);
    },
  );
}
