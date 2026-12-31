import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pathplanner/services/global_waypoints_service.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/services/stores_Service.dart';
import 'package:pathplanner/util/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory project;

  setUp(() {
    project = Directory.systemTemp.createTempSync('spath_folder');
    File(p.join(project.path, 'build.gradle')).createSync();
  });

  tearDown(() {
    GlobalWaypointsService.resetProjectState();
    GoalPickerSyncService.resetProjectState();
    project.deleteSync(recursive: true);
  });

  test('settings.json is read from SPath, not pathplanner', () async {
    final deploy = p.join(project.path, 'src', 'main', 'deploy');
    for (final folder in ['SPath', 'pathplanner']) {
      File(p.join(deploy, folder, 'settings.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            PrefsKeys.goals: ['from $folder'],
          }),
        );
    }
    SharedPreferences.setMockInitialValues({
      PrefsKeys.currentProjectDir: project.path,
    });

    final loaded = await StoresService.refreshFromSettingsJson(
      prefs: await SharedPreferences.getInstance(),
    );

    expect(loaded, isTrue);
    expect(jsonEncode(NamedGoalsStore.toJson()), contains('from SPath'));
  });

  test('a project folder resolves to its SPath deploy folder', () {
    final spath = Directory(
      p.join(project.path, 'src', 'main', 'deploy', 'SPath'),
    )..createSync(recursive: true);

    GlobalWaypointsService.setProjectDeployDirectory(project);

    expect(
      p.equals(GlobalWaypointsService.projectDeployDirectory!.path, spath.path),
      isTrue,
    );
  });
}
