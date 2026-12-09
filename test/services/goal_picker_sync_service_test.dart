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

  group('edge cases', () {
    late Directory goalsDir;

    setUp(() {
      GoalPickerSyncService.resetProjectState();
      goalsDir = Directory('${tempDir.path}/deploy/pathplanner/goals')
        ..createSync(recursive: true);
      Directory('${tempDir.path}/deploy/pathplanner/goalPickers')
          .createSync(recursive: true);
      GoalPickerSyncService.setProjectDeployDirectory(
          Directory('${tempDir.path}/deploy/pathplanner'));
    });

    tearDown(GoalPickerSyncService.resetProjectState);

    Future<File> writeGoal(Goal g) async {
      final f = File('${goalsDir.path}/${g.name}.goal');
      await f.writeAsString(jsonEncode(g.toJson()));
      GoalPickerSyncService.registerGoalFile(g.name, f, goal: g);
      return f;
    }

    test('rename to existing goal name is a conflict and keeps both files',
        () async {
      final a = makeGoal('A', 1);
      final b = makeGoal('B', 2);
      final fa = await writeGoal(a);
      final fb = await writeGoal(b);

      final result =
          await GoalPickerSyncService.renameGoalAndSync(goal: a, newName: 'b');
      expect(result.renamed, isFalse);
      expect(result.conflictPath, isNotNull);
      expect(a.name, 'A');
      expect(fa.existsSync(), isTrue);
      final bJson = jsonDecode(fb.readAsStringSync());
      expect(Goal.fromJson(bJson).waypoints.single.anchor.x, 2.0);
    });

    test('saveGoalFile refuses to overwrite another canonical goal', () async {
      final a = makeGoal('A', 1);
      final b = makeGoal('B', 2);
      await writeGoal(a);
      final fb = await writeGoal(b);
      a.name = 'B';
      await expectLater(
        GoalPickerSyncService.saveGoalFile(a, previousName: 'A'),
        throwsStateError,
      );
      expect(Goal.fromJson(jsonDecode(fb.readAsStringSync())).waypoints
          .single.anchor.x, 2.0);
    });

    test('empty new name is unchanged and not reported as renamed', () async {
      final a = makeGoal('A', 1);
      await writeGoal(a);
      final r =
          await GoalPickerSyncService.renameGoalAndSync(goal: a, newName: '  ');
      expect(r.renamed, isFalse);
      expect(a.name, 'A');
    });

    test('rename moves file and updates picker files on disk', () async {
      final a = makeGoal('A', 1);
      final fa = await writeGoal(a);
      final picker = makePicker([a]);
      final pf =
          File('${tempDir.path}/deploy/pathplanner/goalPickers/p.goalpicker');
      await pf.writeAsString(jsonEncode(picker.toJson()));
      GoalPickerSyncService.registerPicker('p', picker, file: pf);

      final r =
          await GoalPickerSyncService.renameGoalAndSync(goal: a, newName: 'Z');
      expect(r.renamed, isTrue);
      expect(fa.existsSync(), isFalse);
      expect(File('${goalsDir.path}/Z.goal').existsSync(), isTrue);
      expect(jsonDecode(pf.readAsStringSync())['goals'], ['Z']);
      expect(GoalPickerSyncService.getCanonicalGoal('A'), isNull);
      expect(identical(GoalPickerSyncService.getCanonicalGoal('Z'), a), isTrue);
    });

    test('case-only rename leaves exactly one goal file', () async {
      final a = makeGoal('abc', 1);
      await writeGoal(a);
      final r = await GoalPickerSyncService.renameGoalAndSync(
          goal: a, newName: 'ABC');
      expect(r.renamed, isTrue, reason: 'conflict: ${r.conflictPath}');
      final files = goalsDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.goal'))
          .toList();
      expect(files.length, 1);
      expect(Goal.fromJson(jsonDecode(files.single.readAsStringSync())).name,
          'ABC');
    });

    test('loadProjectAssets skips malformed files and uses filename fallback',
        () async {
      GoalPickerSyncService.setProjectDeployDirectory(
          Directory('${tempDir.path}/deploy/pathplanner'));
      File('${goalsDir.path}/broken.goal').writeAsStringSync('{not json');
      final unnamed = makeGoal('', 3).toJson();
      File('${goalsDir.path}/Fallback.goal')
          .writeAsStringSync(jsonEncode(unnamed));
      File('${tempDir.path}/deploy/pathplanner/goalPickers/x.goalpicker')
          .writeAsStringSync(jsonEncode({
        'goals': ['Fallback', 'Ghost']
      }));

      await GoalPickerSyncService.loadProjectAssets();

      expect(GoalPickerSyncService.getCanonicalGoal('Fallback'), isNotNull);
      expect(GoalPickerSyncService.getCanonicalGoal('broken'), isNull);
      final p = GoalPickerSyncService.getRegisteredPicker('x')!;
      expect(identical(p.goals[0],
          GoalPickerSyncService.getCanonicalGoal('Fallback')), isTrue);
      expect(p.goals[1].name, 'Ghost');
    });

    test('picker registered before goal gets linked when goal loads', () {
      final placeholder = makeGoal('Late', 0);
      final picker = makePicker([placeholder]);
      GoalPickerSyncService.registerPicker('p', picker);
      final real = makeGoal('Late', 5);
      GoalPickerSyncService.registerGoalFile(
          'Late', File('${goalsDir.path}/Late.goal'), goal: real);
      expect(identical(picker.goals.single, real), isTrue);
    });

    test('isDuplicateGoalName is case/whitespace-insensitive', () {
      final a = makeGoal('Alpha', 1);
      GoalPickerSyncService.registerGoalFile(
          'Alpha', File('${goalsDir.path}/Alpha.goal'), goal: a);
      expect(GoalPickerSyncService.isDuplicateGoalName('  alpha '), isTrue);
      expect(GoalPickerSyncService.isDuplicateGoalName('alpha', currentGoal: a),
          isFalse);
      expect(GoalPickerSyncService.isDuplicateGoalName(''), isFalse);
    });

    test('savePickerFile is a no-op without a file', () async {
      await GoalPickerSyncService.savePickerFile('nope');
    });
  });
}
