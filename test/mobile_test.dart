import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:prism_ui/liquid_glass.dart';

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
        theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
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
    const center = Offset(180, 250);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('全屏观看'), findsNothing);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.flingFrom(center, const Offset(0, -360), 1100);
    await tester.pumpAndSettle();
    expect(find.text('白昼'), findsOneWidget);
    await tester.flingFrom(center, const Offset(0, 360), 1100);
    await tester.pumpAndSettle();
    expect(find.text('海岸慢车'), findsOneWidget);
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
    expect(find.byKey(const ValueKey('dock-action')), findsNothing);
    expect(find.byType(LiquidGlass), findsNothing);
    expect(find.text('插件'), findsNothing);
    final mine = find.text('我的').last;
    final homeX = tester.getCenter(mine).dx;
    await tester.tap(find.text('分类').last);
    await tester.pump();
    expect(tester.getCenter(mine).dx, homeX);
    await tester.pump(const Duration(milliseconds: 150));
    final midX = tester.getCenter(mine).dx;
    await tester.pumpAndSettle();
    final capsuleX = tester.getCenter(mine).dx;
    expect(midX, inExclusiveRange(capsuleX, homeX));
    expect(find.byType(LiquidGlass), findsNWidgets(2));
    expect(find.byKey(const ValueKey('dock-action')), findsOneWidget);
    await tap(find.byTooltip('搜索'));
    await tap(find.textContaining('来源 ('));
    await tap(find.text('完成'));
    expect(find.text('搜索来源'), findsNothing);
    await tap(find.byTooltip('返回'));
    await tap(find.text('海岸慢车').hitTestable());
    await tap(find.byTooltip('返回'));
    await tap(find.text('我的'));
    expect(find.byType(LiquidGlass), findsNWidgets(2));
    await tap(find.text('插件管理'));
    expect(find.byKey(const ValueKey('dock-action')), findsNothing);
    expect(find.textContaining('中国电影'), findsNothing);
    await tap(find.text('订阅'));
    await tap(find.byTooltip('返回'));
    await tap(find.text('偏好设置'));
    expect(find.text('底部导航显示图标'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final returningX = tester.getCenter(mine).dx;
    expect(returningX, inExclusiveRange(capsuleX, homeX));
    await tester.tap(mine);
    await tester.pump();
    expect(tester.getCenter(mine).dx, closeTo(returningX, .01));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getCenter(mine).dx, inExclusiveRange(capsuleX, returningX));
    await tap(find.text('首页'));
    expect(tester.getCenter(mine).dx, homeX);
    expect(find.byType(LiquidGlass), findsNothing);
    expect(find.byKey(const ValueKey('dock-action')), findsNothing);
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
