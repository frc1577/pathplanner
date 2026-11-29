import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/dialogs/management_dialog.dart';

import '../../test_helpers.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('management_dialog_test_');
  });

  tearDown(() async {
    Waypoint.linked.clear();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  File settingsFile() => File(p.join(tempDir.path, 'settings.json'));

  Future<void> writeSettings(Map<String, dynamic> data) async {
    await settingsFile().writeAsString(jsonEncode(data));
  }

  Widget buildDialog({
    String? projectDir,
    Function(String, String)? onLinkedRenamed,
    Function(String)? onLinkedDeleted,
    Function(String, String)? onControllerSettingRenamed,
    Function(String)? onControllerSettingDeleted,
    Function(String, String)? onHeadingStratRenamed,
    Function(String)? onHeadingStratDeleted,
    Function(String, String)? onCommandRenamed,
    Function(String)? onCommandDeleted,
    Function(String, String)? onTriggerRenamed,
    Function(String)? onTriggerDeleted,
    VoidCallback? onSettingsChanged,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: ManagementDialog(
          projectDir: projectDir ?? tempDir.path,
          onLinkedRenamed: onLinkedRenamed ?? (_, __) {},
          onLinkedDeleted: onLinkedDeleted ?? (_) {},
          onControllerSettingRenamed: onControllerSettingRenamed,
          onControllerSettingDeleted: onControllerSettingDeleted,
          onHeadingStratRenamed: onHeadingStratRenamed,
          onHeadingStratDeleted: onHeadingStratDeleted,
          onCommandRenamed: onCommandRenamed,
          onCommandDeleted: onCommandDeleted,
          onTriggerRenamed: onTriggerRenamed,
          onTriggerDeleted: onTriggerDeleted,
          onSettingsChanged: onSettingsChanged,
        ),
      ),
    );
  }

  testWidgets('shows linked waypoints on initial tab', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());
    Waypoint.linked['link2'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    await widgetTester.pumpWidget(buildDialog());

    expect(find.text('link1'), findsOneWidget);
    expect(find.text('link2'), findsOneWidget);
  });

  testWidgets('remove linked waypoint', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    String? deletedName;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedDeleted: (name) => deletedName = name),
    );

    final linkTile = find.widgetWithText(ListTile, 'link1');
    expect(linkTile, findsOneWidget);

    final removeBtn = find.descendant(
      of: linkTile,
      matching: find.byTooltip('Remove linked waypoint'),
    );
    expect(removeBtn, findsOneWidget);

    await widgetTester.tap(removeBtn);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pumpAndSettle();

    expect(deletedName, 'link1');
  });

  testWidgets('rename linked waypoint', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    String? oldName;
    String? newName;

    await widgetTester.pumpWidget(
      buildDialog(
        onLinkedRenamed: (from, to) {
          oldName = from;
          newName = to;
        },
      ),
    );

    final linkTile = find.widgetWithText(ListTile, 'link1');
    expect(linkTile, findsOneWidget);

    final renameBtn = find.descendant(
      of: linkTile,
      matching: find.byTooltip('Rename linked waypoint'),
    );
    expect(renameBtn, findsOneWidget);

    await widgetTester.tap(renameBtn);
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.byType(TextField), 'link1renamed');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pumpAndSettle();

    expect(oldName, 'link1');
    expect(newName, 'link1renamed');
  });

  testWidgets('rename linked waypoint duplicate shows snackbar and skips callback',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());
    Waypoint.linked['link2'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    bool renamed = false;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedRenamed: (_, __) => renamed = true),
    );

    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'link1'),
      matching: find.byTooltip('Rename linked waypoint'),
    );
    await widgetTester.tap(renameBtn);
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.byType(TextField), 'link2');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pump();

    expect(renamed, isFalse);
    expect(
      find.text('A linked waypoint with that name already exists'),
      findsOneWidget,
    );
  });

  testWidgets('rename linked waypoint no change skips callback',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    bool renamed = false;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedRenamed: (_, __) => renamed = true),
    );

    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'link1'),
      matching: find.byTooltip('Rename linked waypoint'),
    );
    await widgetTester.tap(renameBtn);
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.byType(TextField), 'link1');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pumpAndSettle();

    expect(renamed, isFalse);
  });

  testWidgets('loads, adds, renames, and removes entries in named tabs',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await writeSettings({
      'controllerSettings': ['pidDefault'],
      'headingStrats': ['faceTarget'],
      'commands': ['intakeOn'],
      'triggers': ['hasPiece'],
    });

    String? renamedFrom;
    String? renamedTo;
    String? deletedEntry;
    int settingsChangedCount = 0;

    await widgetTester.pumpWidget(
      buildDialog(
        onCommandRenamed: (from, to) {
          renamedFrom = from;
          renamedTo = to;
        },
        onCommandDeleted: (name) => deletedEntry = name,
        onSettingsChanged: () => settingsChangedCount++,
      ),
    );

    // Switch to Commands tab
    await widgetTester.tap(find.text('Commands'));
    await widgetTester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'intakeOn'), findsOneWidget);

    // Add a new command
    await widgetTester.tap(find.text('Add Command'));
    await widgetTester.pumpAndSettle();
    await widgetTester.enterText(find.byType(TextField), 'shooterSpin');
    await widgetTester.tap(find.text('Add'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'shooterSpin'), findsOneWidget);
    expect(settingsChangedCount, 1);

    // Rename command
    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'intakeOn'),
      matching: find.byTooltip('Rename Command'),
    );
    await widgetTester.tap(renameBtn);
    await widgetTester.pumpAndSettle();
    await widgetTester.enterText(find.byType(TextField), 'intakeStart');
    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pumpAndSettle();

    expect(renamedFrom, 'intakeOn');
    expect(renamedTo, 'intakeStart');
    expect(find.widgetWithText(ListTile, 'intakeStart'), findsOneWidget);
    expect(settingsChangedCount, 2);

    // Remove command
    final removeBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'intakeStart'),
      matching: find.byTooltip('Remove Command'),
    );
    await widgetTester.tap(removeBtn);
    await widgetTester.pumpAndSettle();
    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pumpAndSettle();

    expect(deletedEntry, 'intakeStart');
    expect(find.widgetWithText(ListTile, 'intakeStart'), findsNothing);
    expect(settingsChangedCount, 3);

    final savedJson =
        jsonDecode(await settingsFile().readAsString()) as Map<String, dynamic>;
    expect(savedJson['commands'], ['shooterSpin']);
  });
}