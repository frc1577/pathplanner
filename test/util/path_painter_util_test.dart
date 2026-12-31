import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/util/path_painter_util.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/field_image.dart';

void main() {
  final field = FieldImage.defaultField;
  const scale = 0.4;

  Offset px(num x, num y) =>
      PathPainterUtil.pointToPixelOffset(Translation2d(x, y), scale, field);

  test('origin is the center of the field image', () {
    expect(px(0, 0).dx, closeTo(field.defaultSize.width * scale / 2, 1e-6));
    expect(px(0, 0).dy, closeTo(field.defaultSize.height * scale / 2, 1e-6));
  });

  test('+x is left towards the blue wall and +y is down', () {
    final meter = PathPainterUtil.metersToPixels(1, scale, field);
    final dx = px(1, 0) - px(0, 0);
    final dy = px(0, 1) - px(0, 0);
    expect(dx.dx, closeTo(-meter, 1e-6));
    expect(dx.dy, closeTo(0, 1e-6));
    expect(dy.dx, closeTo(0, 1e-6));
    expect(dy.dy, closeTo(meter, 1e-6));
  });

  test('pixelOffsetToPoint inverts pointToPixelOffset', () {
    final p = PathPainterUtil.pixelOffsetToPoint(px(6.2, -3.1), scale, field);
    expect(p.x, closeTo(6.2, 1e-6));
    expect(p.y, closeTo(-3.1, 1e-6));
  });

  test('robot front is drawn in the direction of its heading', () {
    for (int deg = 0; deg < 360; deg += 15) {
      final heading = deg * pi / 180;
      final drawn = PathPainterUtil.headingToCanvasRadians(heading);
      final ahead = px(cos(heading), sin(heading)) - px(0, 0);
      final unit = ahead / ahead.distance;
      expect(cos(drawn), closeTo(unit.dx, 1e-6), reason: '$deg degrees');
      expect(sin(drawn), closeTo(unit.dy, 1e-6), reason: '$deg degrees');
    }
  });
}
