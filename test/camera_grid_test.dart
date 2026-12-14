import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_meeting/meeting/views/widgets/camera_grid.dart';

/// The grid has to fill the stage at every participant count.
///
/// The bug this covers: the old `GridView` with `childAspectRatio: 16/10` made
/// one row 240 px tall for three participants at 1200x800 and left the lower
/// two thirds of the stage empty.
const Size _stage = Size(1200, 800);

List<Widget> _tiles(int count) => <Widget>[
      for (var i = 0; i < count; i++)
        Container(key: ValueKey<int>(i), color: const Color(0xFF1E2229)),
    ];

Future<void> _pumpGrid(WidgetTester tester, int count) async {
  await tester.binding.setSurfaceSize(_stage);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SizedBox.expand(
        child: CameraGrid(children: _tiles(count)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// How much of the stage the painted tiles cover, in each direction.
({double width, double height}) _coverage(WidgetTester tester, int count) {
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (var i = 0; i < count; i++) {
    final rect = tester.getRect(find.byKey(ValueKey<int>(i)));
    left = rect.left < left ? rect.left : left;
    top = rect.top < top ? rect.top : top;
    right = rect.right > right ? rect.right : right;
    bottom = rect.bottom > bottom ? rect.bottom : bottom;
  }
  return (
    width: (right - left) / _stage.width,
    height: (bottom - top) / _stage.height,
  );
}

void main() {
  group('camera grid columns follow the participant count', () {
    // What Meet does: 1 fills, 2 side by side, 3 and 4 a 2x2, 5 and 6 a 3x2,
    // 7 and up a 3x3.
    const expected = <int, int>{
      1: 1,
      2: 2,
      3: 2,
      4: 2,
      5: 3,
      6: 3,
      7: 3,
      8: 3,
      9: 3,
    };

    for (final MapEntry<int, int> entry in expected.entries) {
      test('${entry.key} participants use ${entry.value} columns', () {
        expect(
          cameraGridColumns(entry.key, const Size(1176, 776)),
          entry.value,
        );
      });
    }
  });

  group('the grid fills the stage', () {
    for (var count = 1; count <= 7; count++) {
      testWidgets('$count participants', (WidgetTester tester) async {
        await _pumpGrid(tester, count);
        final coverage = _coverage(tester, count);
        expect(coverage.width, greaterThan(0.95),
            reason: '$count participants must use the full width');
        expect(coverage.height, greaterThan(0.95),
            reason: '$count participants must use the full height');
      });
    }

    testWidgets('no participant leaves an empty stage', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_stage);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: CameraGrid(children: <Widget>[])),
      ));
      expect(find.byType(CameraGrid), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('cells keep a sane shape', () {
    testWidgets('3 participants make a 2x2 with one empty cell',
        (WidgetTester tester) async {
      await _pumpGrid(tester, 3);
      final first = tester.getRect(find.byKey(const ValueKey<int>(0)));
      final third = tester.getRect(find.byKey(const ValueKey<int>(2)));
      expect(first.top, lessThan(third.top), reason: 'two rows');
      expect(third.left, first.left,
          reason: 'the third tile starts the second row');
      final ratio = first.width / first.height;
      expect(ratio, closeTo(16 / 9, 0.6),
          reason: 'cells stay close to 16:9 instead of stretching');
    });

    testWidgets('2 participants sit side by side in one row',
        (WidgetTester tester) async {
      await _pumpGrid(tester, 2);
      final first = tester.getRect(find.byKey(const ValueKey<int>(0)));
      final second = tester.getRect(find.byKey(const ValueKey<int>(1)));
      expect(first.top, second.top, reason: 'same row');
      expect(first.right, lessThan(second.left));
    });
  });
}
