import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart' as preview;

void main() {
  testWidgets(
    'Home capsule hides, opens at the resize edge and holds over buttons',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        preview.window,
        (call) async => null,
      );
      final signature = await tester.runAsync(preview.Signature.load);
      await tester.pumpWidget(
        preview.HubApp(dark: false, signature: signature!),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final search = find.byTooltip('搜索').hitTestable();
      expect(search, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      await mouse.moveTo(const Offset(1, 300));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await mouse.moveTo(tester.getCenter(search));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await mouse.moveTo(const Offset(300, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      await tester.tapAt(const Offset(12, 300));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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

        expect(tester.getRect(find.byTooltip('全屏')).width, 39);
        await press(find.byTooltip('全屏'));
        expect(find.byTooltip('前进 5 秒'), findsOneWidget);
        await press(find.byTooltip('退出全屏'));
        final surface = tester.state(find.byType(preview.Player));
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.byTooltip('播放'), findsOneWidget);
        await press(find.text('全屏观看'));
        expect(tester.state(find.byType(preview.Player)), same(surface));
        expect(find.byTooltip('最大化'), findsNothing);
        expect(find.byTooltip('最小化'), findsOneWidget);
        expect(find.byTooltip('关闭窗口'), findsOneWidget);
        expect(
          tester.getCenter(find.byTooltip('锁定')).dy,
          greaterThan(size.height / 2),
        );
        await press(find.byTooltip('置顶'));
        await press(find.byTooltip('取消置顶'));
        await press(find.byTooltip('迷你窗口'));
        tester.view.physicalSize = const Size(360, 204);
        await tester.pumpAndSettle();
        expect(find.byTooltip('恢复窗口'), findsOneWidget);
        tester.view.physicalSize = size;
        await press(find.byTooltip('恢复窗口'));
        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await tester.pump();
        expect(find.byTooltip('退出全屏'), findsOneWidget);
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
        expect(tester.state(find.byType(preview.Player)), same(surface));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('海岸慢车'), findsOneWidget);
        await press(find.byTooltip('首页'));
        expect(find.byTooltip('播放'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
