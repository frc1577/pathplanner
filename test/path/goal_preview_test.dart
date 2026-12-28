import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_preview.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

void expectPose(Pose2d actual, num x, num y, num degrees) {
  expect(actual.x, closeTo(x, 1e-9));
  expect(actual.y, closeTo(y, 1e-9));
  final expected = degrees * pi / 180;
  expect(cos(actual.rotation.radians), closeTo(cos(expected), 1e-9));
  expect(sin(actual.rotation.radians), closeTo(sin(expected), 1e-9));
}

Goal distanceGoal(num x, num y, num rot) => Goal(
      name: 'D',
      waypoints: [],
      withDistanceMode: true,
      distanceX: x.toDouble(),
      distanceY: y.toDouble(),
      distanceRotDeg: rot.toDouble(),
    );

void main() {
  const start = Pose2d(Translation2d(3, 4), Rotation2d());

  test('distance target matches the robot code (offset subtracted)', () {
    final target = distanceModeTarget(
        Pose2d(const Translation2d(3, 4), Rotation2d.fromDegrees(90)),
        distanceGoal(1, -0.5, 30));
    expectPose(target, 2, 4.5, 60);
  });

  test('distance offset is in field coordinates, not robot-relative', () {
    final facingLeft = distanceModeTarget(
        Pose2d(const Translation2d(3, 4), Rotation2d.fromDegrees(90)),
        distanceGoal(1, 0, 0));
    final facingForward = distanceModeTarget(start, distanceGoal(1, 0, 0));
    expect(facingLeft.translation, facingForward.translation);
  });

  test('each goal starts where the previous one ended', () {
    final goals = [
      Goal(name: 'W', waypoints: [
        Waypoint(anchor: const Translation2d(5, 5)),
        Waypoint(
            anchor: const Translation2d(6, 2),
            holonomicAngle: Rotation2d.fromDegrees(45)),
      ]),
      distanceGoal(1, 1, 15),
      distanceGoal(-2, 0, 0),
    ];
    final segments = buildGoalPreview(start, goals);

    expect(segments.map((s) => s.kind), [
      GoalPreviewKind.waypoints,
      GoalPreviewKind.distance,
      GoalPreviewKind.distance,
    ]);
    expect(segments[0].points, [
      const Translation2d(3, 4),
      const Translation2d(5, 5),
      const Translation2d(6, 2),
    ]);
    expectPose(segments[0].end, 6, 2, 45);
    expectPose(segments[1].start, 6, 2, 45);
    expectPose(segments[1].end, 5, 1, 30);
    expectPose(segments[2].end, 7, 1, 30);
    expect(segments[2].points,
        [const Translation2d(5, 1), const Translation2d(7, 1)]);
  });

  test('waypoints win over distance mode, like the robot', () {
    final goal = distanceGoal(1, 1, 0)
      ..waypoints.add(Waypoint(anchor: const Translation2d(8, 8)));
    final segment = buildGoalPreview(start, [goal]).single;
    expect(segment.kind, GoalPreviewKind.waypoints);
    expect(segment.end.translation, const Translation2d(8, 8));
  });

  test('a goal with no waypoints and no distance holds its pose', () {
    final segments = buildGoalPreview(start, [
      Goal(name: 'Hold', waypoints: []),
      distanceGoal(1, 0, 0),
    ]);
    expect(segments[0].kind, GoalPreviewKind.hold);
    expectPose(segments[0].end, 3, 4, 0);
    expectPose(segments[1].end, 2, 4, 0);
  });

  test('empty picker gives no segments', () {
    expect(buildGoalPreview(start, []), isEmpty);
  });
}
