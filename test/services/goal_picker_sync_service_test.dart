import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

void main() {
  late Directory tempDir;

  Goal makeGoal(String name, double x) => Goal(
        name: name,
        waypoints: [Waypoint(anchor: Translation2d(x, 2.0))],
      );

  GoalPicker makePicker(List<Goal> goals) => GoalPicker(
        startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
        goals: goals,
      );

  setUp(() {
    GoalPickerSyncService.clearRegisteredPickers();
    tempDir = Directory.systemTemp.createTempSync('goal_picker_sync_test_');
  });

  tearDown(() {
    GoalPickerSyncService.clearRegisteredPickers();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
      'updates current and previous goal names without changing unrelated goals',
      () {
    final oldGoal = makeGoal('Old Name', 1.0);
    final alreadyNamedGoal = makeGoal('New Name', 2.0);
    final unrelatedGoal = makeGoal('Unrelated', 3.0);
    final picker = makePicker([oldGoal, alreadyNamedGoal, unrelatedGoal]);
    final updatedGoal = makeGoal('New Name', 9.0);

    final changed = GoalPickerSyncService.syncGoalInGoalPicker(
      picker,
      updatedGoal,
      previousName: 'Old Name',
    );

    expect(changed, isTrue);
    expect(picker.goals.map((goal) => goal.name), [
      'New Name',
      'New Name',
      'Unrelated',
    ]);
    expect(picker.goals[0].waypoints.single.anchor.x, 9.0);
    expect(picker.goals[1].waypoints.single.anchor.x, 9.0);
    expect(picker.goals[2], equals(unrelatedGoal));
    expect(identical(picker.goals[0], updatedGoal), isFalse);
  });

  test('returns false when the picker does not contain either goal name', () {
    final picker = makePicker([makeGoal('Other', 1.0)]);

    expect(
      GoalPickerSyncService.syncGoalInGoalPicker(
        picker,
        makeGoal('Updated', 2.0),
        previousName: 'Previous',
      ),
      isFalse,
    );
    expect(picker.goals.single.name, 'Other');
  });

  test('saves changed registered pickers and leaves unmatched files untouched',
      () async {
    final changedPicker = makePicker([makeGoal('Before', 1.0)]);
    final untouchedPicker = makePicker([makeGoal('Other', 2.0)]);
    final changedFile = File('${tempDir.path}/nested/changed.goalpicker');
    final untouchedFile = File('${tempDir.path}/untouched.goalpicker');
    await changedFile.parent.create(recursive: true);
    await changedFile.writeAsString(jsonEncode(changedPicker.toJson()));
    const untouchedContent = '{"preserve":"exact bytes"}';
    await untouchedFile.writeAsString(untouchedContent);

    GoalPickerSyncService.registerPicker(
      'changed',
      changedPicker,
      file: changedFile,
    );
    GoalPickerSyncService.registerPicker(
      'untouched',
      untouchedPicker,
      file: untouchedFile,
    );

    await GoalPickerSyncService.syncGoalAcrossPickersAndSave(
      updatedGoal: makeGoal('After', 8.0),
      previousName: 'Before',
    );

    final savedPicker = GoalPicker.fromJson(
      jsonDecode(await changedFile.readAsString()) as Map<String, dynamic>,
    );
    expect(savedPicker.goals.single.name, 'After');
    expect(savedPicker.goals.single.waypoints.single.anchor.x, 8.0);
    expect(await untouchedFile.readAsString(), untouchedContent);
  });
}
