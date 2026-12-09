import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/namedObjects/named_goal.dart';
import 'package:pathplanner/namedObjects/stringGoal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

void main() {
  group('Goal', () {
    test('fromJson uses defaults for missing fields', () {
      final g = Goal.fromJson({});
      expect(g.name, '');
      expect(g.waypoints, isEmpty);
      expect(g.finishWhenDriveFinishes, isTrue);
      expect(g.commandBasedGoal, isFalse);
      g.waypoints.add(Waypoint(anchor: const Translation2d(1, 1)));
    });

    test('toJson/fromJson round-trip and equality', () {
      final g = Goal(
        name: 'Score',
        waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
        command: 'shoot',
        withSuccessCondition: true,
        successCondition: 'hasNote',
        backUpGoal: 'Fallback',
      );
      final copy = Goal.fromJson(g.toJson());
      expect(copy, g);
      expect(copy.hashCode, g.hashCode);
    });

    test('clone is deep', () {
      final g = Goal(
          name: 'A', waypoints: [Waypoint(anchor: const Translation2d(1, 1))]);
      final c = g.clone();
      c.waypoints.add(Waypoint(anchor: const Translation2d(2, 2)));
      c.name = 'B';
      expect(g.waypoints.length, 1);
      expect(g.name, 'A');
    });

    test('legacy goal-level heading/controller names propagate to waypoints',
        () {
      final wpJson = Waypoint(anchor: const Translation2d(1, 1)).toJson();
      wpJson.remove('headingStratName');
      wpJson.remove('controllerSettingName');
      final g = Goal.fromJson({
        'waypoints': [wpJson],
        'headingStratName': 'H',
        'controllerSettingName': 'C',
      });
      expect(g.waypoints.single.headingStratName, 'H');
      expect(g.waypoints.single.controllerSettingName, 'C');
    });
  });

  group('GoalPicker', () {
    test('resolveGoals links by trimmed name and skips junk', () {
      final a = Goal(name: 'A', waypoints: []);
      final resolved = GoalPicker.resolveGoals(
        [' A ', '', '   ', 5, null, 'Missing'],
        availableGoals: [a],
      );
      expect(resolved.length, 2);
      expect(identical(resolved[0], a), isTrue);
      expect(resolved[1].name, 'Missing');
    });

    test('placeholder goals have mutable waypoint lists', () {
      final resolved =
          GoalPicker.resolveGoals(['Missing'], availableGoals: const []);
      expect(
        () => resolved.single.waypoints
            .add(Waypoint(anchor: const Translation2d(1, 1))),
        returnsNormally,
      );
    });

    test('duplicate entries keep order and repeat', () {
      final a = Goal(name: 'A', waypoints: []);
      final r = GoalPicker.resolveGoals(['A', 'A'], availableGoals: [a]);
      expect(r.length, 2);
      expect(identical(r[0], r[1]), isTrue);
    });

    test('fromJson tolerates missing and malformed startPose', () {
      final p = GoalPicker.fromJson({}, availableGoals: const []);
      expect(p.startPose.x, 0);
      expect(p.goals, isEmpty);

      final p2 = GoalPicker.fromJson({
        'startPose': {'x': '1.5', 'y': 2, 'degrees': true},
        'goals': ['X'],
      }, availableGoals: const []);
      expect(p2.startPose.x, 1.5);
      expect(p2.startPose.y, 2);
      expect(p2.startPose.rotation.degrees, 0);
    });

    test('toJson round-trips and drops blank names', () {
      final p = GoalPicker(
        startPose: Pose2d(const Translation2d(1, 2), Rotation2d.fromDegrees(90)),
        goals: [
          Goal(name: ' A ', waypoints: []),
          Goal(name: '  ', waypoints: []),
        ],
      );
      final json = p.toJson();
      expect(json['goals'], ['A']);
      final back = GoalPicker.fromJson(json, availableGoals: const []);
      expect(back.startPose.rotation.degrees, closeTo(90, 1e-9));
      expect(back.goals.single.name, 'A');
    });

    test('resolveReferences relinks to latest instances', () {
      final stale = Goal(name: 'A', waypoints: []);
      final fresh = Goal(name: 'A', waypoints: []);
      final p = GoalPicker(startPose: const Pose2d(Translation2d(), Rotation2d()), goals: [stale]);
      p.resolveReferences(availableGoals: [fresh]);
      expect(identical(p.goals.single, fresh), isTrue);
    });
  });

  group('NamedGoal', () {
    test('json round-trip, clone, equality', () {
      final g = NamedGoal(name: 'A');
      final back = StringGoal.fromJson(g.toJson());
      expect(back, g);
      expect(g.clone(), g);
      expect(identical(g.clone(), g), isFalse);
      expect(StringGoal.fromJson({}), NamedGoal());
    });
  });
}
