import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/main.dart';

void main() {
  testWidgets(
    'Episode swipe follows drag, snaps back and transfers motion to the replacement player',
    (t) async {
      final changes = <int>[];
      var result = Completer<bool?>();
      var episode = 1;
      await t.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (_, refresh) => EpisodeSlide(
              child: Builder(
                key: ValueKey(episode),
                builder: (context) => EpisodeSlide.surface(
                  context,
                  ColoredBox(
                    color: Colors.blue,
                    child: Center(child: Text('page $episode')),
                  ),
                  (direction) async {
                    changes.add(direction);
                    final ok = await result.future;
                    if (ok == true) refresh(() => episode += direction);
                    return ok;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      double y() => t.getCenter(find.text('page $episode')).dy;
      final origin = y();
      Future<TestGesture> slide(double amount) async {
        final pointer = await t.startGesture(const Offset(300, 300));
        await pointer.moveBy(Offset(0, amount.sign * 24));
        await t.pump();
        await pointer.moveBy(Offset(0, amount - amount.sign * 24));
        await t.pump();
        return pointer;
      }

      final short = await slide(-30);
      expect(y(), closeTo(origin - 30, .01));
      await short.up();
      await t.pumpAndSettle();
      expect(y(), origin);
      expect(changes, isEmpty);
      final canceled = await slide(120);
      await canceled.cancel();
      await t.pumpAndSettle();
      expect(changes, isEmpty);
      final previous = await slide(90);
      expect(find.text('上一集'), findsOneWidget);
      expect(y(), greaterThan(origin));
      await previous.up();
      await t.pump();
      expect(changes, [-1]);
      result.complete(false);
      await t.pumpAndSettle();
      expect(y(), origin);
      result = Completer();
      final next = await slide(-125);
      expect(find.text('下一集'), findsOneWidget);
      expect(changes, [-1]);
      await next.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(y(), lessThan(origin - 125));
      expect(changes, [-1, 1]);
      result.complete(true);
      await t.pump();
      await t.pump();
      expect(episode, 2);
      expect(y(), greaterThan(origin));
      await t.pumpAndSettle();
      expect(y(), origin);
    },
  );
}
