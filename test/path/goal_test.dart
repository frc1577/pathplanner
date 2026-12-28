import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

Goal _fullGoal() => Goal(
      name: 'Full',
      waypoints: [Waypoint(anchor: const Translation2d(1, 2))],
      command: 'Intake',
      afterGoalCommand: 'Stow',
      transparent: true,
      finishWhenDriveFinishes: false,
      withSuccessCondition: true,
      successCondition: 'HasPiece',
      withTimerSuccessCondition: true,
      timerSuccessSeconds: 2.5,
      withFailiureCondition: true,
      failiureCondition: 'Stuck',
      withTimerFailureCondition: true,
      timerFailureSeconds: 4.0,
      backUpGoal: 'Fallback',
      commandBasedGoal: true,
      withDistanceMode: true,
      distanceX: 1.0,
      distanceY: -0.5,
      distanceRotDeg: 90.0,
      distanceToleranceM: 0.2,
      distanceToleranceDeg: 3.0,
      distanceControllerSettingName: 'SlowPID',
    );

void main() {
  group('Goal completion conditions and options', () {
    test('old goal files load with the new fields off', () {
      final g = Goal.fromJson({
        'name': 'Old',
        'waypoints': [],
        'command': 'Test',
        'finishWhenDriveFinishes': false,
        'withSuccessCondition': false,
        'successCondition': '',
        'withFailiureCondition': false,
        'failiureCondition': '',
        'backUpGoal': '',
        'commandBasedGoal': false,
      });
      expect(g.afterGoalCommand, '');
      expect(g.transparent, isFalse);
      expect(g.withTimerSuccessCondition, isFalse);
      expect(g.timerSuccessSeconds, 0.0);
      expect(g.withTimerFailureCondition, isFalse);
      expect(g.timerFailureSeconds, 0.0);
      expect(g.withDistanceMode, isFalse);
      expect(g.distanceToleranceM, Goal.defaultDistanceToleranceM);
      expect(g.distanceToleranceDeg, Goal.defaultDistanceToleranceDeg);
      expect(g.distanceControllerSettingName, '');
    });

    test('every new field survives toJson/fromJson', () {
      final g = _fullGoal();
      final copy = Goal.fromJson(g.toJson());
      expect(copy, g);
      expect(copy.hashCode, g.hashCode);
      expect(copy.timerSuccessSeconds, 2.5);
      expect(copy.distanceY, -0.5);
      expect(copy.distanceControllerSettingName, 'SlowPID');
    });

    test('integer numbers in JSON load as doubles', () {
      final g = Goal.fromJson({
        'timerSuccessSeconds': 3,
        'distanceX': 2,
        'distanceRotDeg': -45,
      });
      expect(g.timerSuccessSeconds, 3.0);
      expect(g.distanceX, 2.0);
      expect(g.distanceRotDeg, -45.0);
    });

    test('bad numbers fall back to defaults', () {
      final g = Goal.fromJson({
        'timerSuccessSeconds': -1,
        'timerFailureSeconds': 'soon',
        'distanceToleranceM': -0.3,
        'distanceToleranceDeg': null,
        'distanceX': 'far',
      });
      expect(g.timerSuccessSeconds, 0.0);
      expect(g.timerFailureSeconds, 0.0);
      expect(g.distanceToleranceM, Goal.defaultDistanceToleranceM);
      expect(g.distanceToleranceDeg, Goal.defaultDistanceToleranceDeg);
      expect(g.distanceX, 0.0);
    });

    test('clone copies the new fields', () {
      final g = _fullGoal();
      final c = g.clone();
      expect(c, g);
      c.timerFailureSeconds = 9;
      c.afterGoalCommand = 'Other';
      expect(g.timerFailureSeconds, 4.0);
      expect(g.afterGoalCommand, 'Stow');
    });

    test('equality notices each new field', () {
      final base = _fullGoal();
      final changes = <void Function(Goal)>[
        (g) => g.afterGoalCommand = 'x',
        (g) => g.transparent = false,
        (g) => g.withTimerSuccessCondition = false,
        (g) => g.timerSuccessSeconds = 1,
        (g) => g.withTimerFailureCondition = false,
        (g) => g.timerFailureSeconds = 1,
        (g) => g.withDistanceMode = false,
        (g) => g.distanceX = 9,
        (g) => g.distanceY = 9,
        (g) => g.distanceRotDeg = 9,
        (g) => g.distanceToleranceM = 9,
        (g) => g.distanceToleranceDeg = 9,
        (g) => g.distanceControllerSettingName = 'x',
      ];
      for (final change in changes) {
        final other = base.clone();
        change(other);
        expect(other == base, isFalse);
      }
    });

    test('a timer failure alone counts as a failure condition', () {
      final g = Goal(waypoints: []);
      expect(g.hasAnyFailureCondition, isFalse);
      g.withTimerFailureCondition = true;
      expect(g.hasAnyFailureCondition, isTrue);
      g.withTimerFailureCondition = false;
      g.withFailiureCondition = true;
      expect(g.hasAnyFailureCondition, isTrue);
    });
  });
}
