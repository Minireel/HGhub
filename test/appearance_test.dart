import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';
import 'package:hghub/preferences.dart';

void main() {
  test('Theme seeds, style and pure black are independent', () {
    ColorScheme scheme(
      int seed, {
      bool dark = false,
      bool black = false,
      String style = 'tonalSpot',
    }) => hubColors(
      dark: dark,
      seed: seed,
      systemSeed: 0xff238568,
      style: style,
      pureBlack: black,
    );
    expect(scheme(0).primary, ink);
    expect(scheme(0, dark: true).primary, white);
    expect(scheme(-1), scheme(0xff238568));
    expect(scheme(-1, style: 'vibrant').primary, isNot(scheme(-1).primary));
    expect(scheme(-1, black: true), scheme(-1));
    for (final seed in [0, -1, 0xffb54576]) {
      final dark = scheme(seed, dark: true, black: true);
      expect(dark.surface, Colors.black);
      expect(dark.primary, scheme(seed, dark: true).primary);
      expect(dark.onPrimary, isNot(dark.primary));
    }
  });

  testWidgets(
    'Desktop appearance uses a dialog and applies the shared palette',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: SettingsPage())),
      );
      await t.tap(find.text('主题色'));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await t.tap(find.text('紫藤'));
      await t.pumpAndSettle();
      expect(preferences.seed, 0xff8651bc);
      await t.tap(find.text('经典黑白').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      expect(preferences.seed, 0);
    },
  );
  testWidgets(
    'Phone theme picker applies custom colors and restores monochrome',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 640);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        MaterialApp(home: Scaffold(body: SettingsPage(mobile: true))),
      );
      Future<void> tap(String text) async {
        final item = find.text(text).last;
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item.hitTestable());
        await t.pumpAndSettle();
      }

      await tap('主题色');
      await tap('松绿');
      expect(preferences.seed, 0xff238568);
      await tap('鲜明');
      expect(preferences.colorStyle, 'vibrant');
      await tap('自定义');
      await t.drag(find.byType(Slider).first, const Offset(40, 0));
      await t.pumpAndSettle();
      await tap('使用此颜色');
      expect(preferences.seed, isNot(0xff238568));
      await tap('经典黑白');
      await tap('完成');
      expect(preferences.seed, 0);
    },
  );
}
