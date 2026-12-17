import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

/// How the robot code drives a goal, as SpLib's `DynamicAutoBuilder` decides.
enum GoalPreviewKind {
  /// The goal has waypoints; distance mode (if on) is ignored.
  waypoints,

  /// No waypoints and distance mode on: one target relative to the robot.
  distance,

  /// No waypoints and no distance mode: the robot holds its pose.
  hold,
}

/// Where one goal of a goal picker takes the robot.
class GoalPreviewSegment {
  final GoalPreviewKind kind;

  /// Where the robot is when the goal starts (the previous goal's end).
  final Pose2d start;

  /// Where the robot is when the goal ends.
  final Pose2d end;

  /// The driven polyline, starting at [start].
  final List<Translation2d> points;

  const GoalPreviewSegment({
    required this.kind,
    required this.start,
    required this.end,
    required this.points,
  });
}

/// Previews a goal picker the way the robot runs it on the blue alliance with
/// the auto not mirrored: each goal starts where the previous one ended.
///
/// After a waypoint goal the robot's heading comes from the waypoint's heading
/// strategy, which the GUI cannot evaluate, so the last waypoint's heading is
/// used. Distance-mode X/Y do not depend on heading, so their translation is
/// exact; their end heading is only as good as the heading they start from.
List<GoalPreviewSegment> buildGoalPreview(Pose2d startPose, List<Goal> goals) {
  final segments = <GoalPreviewSegment>[];
  var current = startPose;
  for (final goal in goals) {
    final GoalPreviewSegment segment;
    if (goal.waypoints.isNotEmpty) {
      final last = goal.waypoints.last;
      segment = GoalPreviewSegment(
        kind: GoalPreviewKind.waypoints,
        start: current,
        end: Pose2d(last.anchor, last.holonomicAngle),
        points: [current.translation, for (final w in goal.waypoints) w.anchor],
      );
    } else if (goal.withDistanceMode) {
      final target = distanceModeTarget(current, goal);
      segment = GoalPreviewSegment(
        kind: GoalPreviewKind.distance,
        start: current,
        end: target,
        points: [current.translation, target.translation],
      );
    } else {
      segment = GoalPreviewSegment(
        kind: GoalPreviewKind.hold,
        start: current,
        end: current,
        points: [current.translation],
      );
    }
    segments.add(segment);
    current = segment.end;
  }
  return segments;
}

/// The pose a distance-mode goal drives to from [from], on the blue alliance
/// with the auto not mirrored.
///
/// This copies `DynamicAutoBuilder.buildPlanForGoal` in the robot code: the
/// offset is added in field coordinates (not robot-relative), and when the auto
/// is not mirrored the robot code subtracts it, so X = 1 m drives 1 m towards
/// the blue alliance wall. The rotation offset is subtracted too.
Pose2d distanceModeTarget(Pose2d from, Goal goal) {
  return Pose2d(
    from.translation - Translation2d(goal.distanceX, goal.distanceY),
    from.rotation - Rotation2d.fromDegrees(goal.distanceRotDeg),
  );
}
