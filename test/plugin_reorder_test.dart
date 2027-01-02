import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/features/hpp/plugin_center.dart';
import 'package:hpp_flutter/hpp_flutter.dart';

class _Host extends Fake implements Hpp {
  @override
  Future<PluginGroups> pluginGroups() async => const PluginGroups();
  @override
  Future<Json> updateState() async => {'subscriptions': [], 'items': []};
}

void main() {
  for (final compact in [true, false]) {
    testWidgets('Dragging sources scrolls at both edges, compact=$compact', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(compact ? 360 : 1100, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var plugins = [
        for (var i = 0; i < 40; i++)
          Plugin({
            'meta': {
              'id': 'p$i',
              'name': '来源$i',
              'kind': 'source',
              'version': '1.0.0',
              'description': '',
              'author': '',
            },
            'enabled': true,
            'status': 'ready',
            'methods': <String>[],
          }),
      ];
      var reordered = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => PluginCenter(
                hpp: _Host(),
                plugins: plugins,
                reload: () async {},
                reorder: (next) => update(() {
                  plugins = next;
                  reordered = true;
                }),
                rail: 220,
                toggle: () {},
                compact: compact,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final handles = find.byType(ReorderableDragStartListener).hitTestable();
      final area = tester.getRect(
        find
            .ancestor(of: handles.first, matching: find.byType(Scrollable))
            .first,
      );
      final scroll = tester.state<ScrollableState>(
        find
            .ancestor(of: handles.first, matching: find.byType(Scrollable))
            .first,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(handles.first),
      );
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveTo(Offset(area.left + 25, area.bottom - 1));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final down = scroll.position.pixels;
      expect(down, greaterThan(100));
      await gesture.moveTo(Offset(area.left + 25, area.top + 1));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scroll.position.pixels, lessThan(down));
      await gesture.moveTo(Offset(area.left + 25, area.top + 150));
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(reordered, isTrue);
      expect(plugins.map((p) => p.id).toSet().length, 40);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
