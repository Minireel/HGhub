import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart' as preview;

void main() {
  testWidgets(
    'Capsule, sidebar and window player return to the originating page',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        preview.window,
        (call) async => null,
      );
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final signature = await tester.runAsync(preview.Signature.load);
      for (final size in [
        const Size(1200, 750),
        const Size(850, 550),
        const Size(1600, 900),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          preview.HubApp(dark: false, signature: signature!),
        );
        await tester.pumpAndSettle();
        Future<void> press(Finder f) async {
          await tester.tap(f);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        final surface = tester.state(find.byType(preview.Player));
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.byTooltip('播放'), findsOneWidget);
        await press(find.text('看更多'));
        expect(tester.state(find.byType(preview.Player)), same(surface));
        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await tester.pump();
        expect(find.byTooltip('返回'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await press(find.byTooltip('返回'));
        expect(tester.state(find.byType(preview.Player)), same(surface));
        expect(find.byTooltip('播放'), findsOneWidget);
        await tester.tap(find.byTooltip('搜索'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 210));
        await tester.pumpAndSettle();
        expect(find.text('搜索结果'), findsOneWidget);
        await press(find.byTooltip('切换深色'));
        await press(find.text('继续播放'));
        expect(find.byTooltip('返回'), findsOneWidget);
        await press(find.byTooltip('返回'));
        await press(find.byTooltip('插件'));
        await press(find.byTooltip('我的'));
        await press(find.byTooltip('切换浅色'));
        await press(find.byTooltip('分类'));
        await press(find.text('海岸慢车'));
        await press(find.byTooltip('返回'));
        await press(find.byTooltip('首页'));
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.byTooltip('播放'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
