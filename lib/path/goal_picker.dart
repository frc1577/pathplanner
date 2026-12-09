import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

export 'package:pathplanner/path/goal.dart';

class GoalPicker {
  Pose2d startPose;
  List<Goal> goals;

  GoalPicker({
    required this.startPose,
    required this.goals,
  });

  static List<Goal> resolveGoals(
    Iterable<dynamic> rawGoals, {
    List<Goal>? availableGoals,
  }) {
    final source = availableGoals ?? GoalPickerSyncService.canonicalGoals;
    final byName = <String, Goal>{
      for (final g in source)
        if (g.name.trim().isNotEmpty) g.name.trim(): g,
    };

    final resolved = <Goal>[];
    for (final item in rawGoals) {
      if (item is! String) continue;
      final key = item.trim();
      if (key.isEmpty) continue;
      resolved.add(byName[key] ?? Goal(name: key, waypoints: <Waypoint>[]));
    }
    return resolved;
  }

  /// Re-links [goals] against the latest live [Goal] instances so edits
  /// in any editor or picker are reflected immediately.
  void resolveReferences({List<Goal>? availableGoals}) {
    final names = [
      for (final goal in goals)
        if (goal.name.trim().isNotEmpty) goal.name.trim(),
    ];
    goals = resolveGoals(names, availableGoals: availableGoals);
  }

  factory GoalPicker.fromJson(
    Map<String, dynamic> json, {
    List<Goal>? availableGoals,
  }) {
    final poseJson = json['startPose'] as Map<String, dynamic>? ?? {};
    return GoalPicker(
      startPose: Pose2d(
        Translation2d(_asNum(poseJson['x']), _asNum(poseJson['y'])),
        Rotation2d.fromDegrees(_asNum(poseJson['degrees'])),
      ),
      goals: resolveGoals(
        json['goals'] as List<dynamic>? ?? const [],
        availableGoals: availableGoals,
      ),
    );
  }

  static num _asNum(dynamic v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? 0;
    return 0;
  }

  Map<String, dynamic> toJson() => {
        'startPose': {
          'x': startPose.x,
          'y': startPose.y,
          'degrees': startPose.rotation.degrees,
        },
        'goals': [
          for (final goal in goals)
            if (goal.name.trim().isNotEmpty) goal.name.trim(),
        ],
      };
}