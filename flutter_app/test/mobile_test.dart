import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  testWidgets('Mobile dock, nested search, source sheet and playback', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      window,
      (call) async => null,
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(360, 640);
    final signature = await tester.runAsync(Signature.load);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Startup(
          signature: signature!,
          child: MobilePreview(toggle: () {}),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text("全屏观看").hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("全屏观看").hitTestable(), findsOneWidget);
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    expect(find.text('搜索'), findsNothing);
    expect(find.byIcon(LucideIcons.chevronDown), findsNothing);
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('HGhub')));
    await tester.pumpAndSettle();
    expect(find.text('全屏观看'), findsOneWidget);
    expect(find.byTooltip('播放'), findsNothing);
    await tap(find.byTooltip('搜索'));
    expect(find.text('搜索结果'), findsOneWidget);
    await tap(find.byTooltip('返回'));
    expect(find.text('全屏观看'), findsOneWidget);
    await tap(find.text('分类'));
    await tap(find.byTooltip('搜索'));
    await tap(find.textContaining('来源 ('));
    await tap(find.text('完成'));
    await tap(find.byTooltip('返回'));
    await tap(find.text('海岸慢车'));
    await tap(find.byTooltip('返回'));
    await tap(find.text('插件'));
    expect(find.textContaining('中国电影'), findsNothing);
    await tap(find.text('订阅'));
    await tap(find.text('我的'));
    await tap(find.text('首页'));
    await tap(find.text('全屏观看'));
    expect(find.byTooltip('横屏'), findsOneWidget);
    await tap(find.byTooltip('选集'));
    expect(find.text('选集 · 全 12 集'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(640, 360);
    await tester.pumpAndSettle();
    expect(find.byTooltip('退出横屏'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
