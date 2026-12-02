import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/dialogs/management_dialog.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('management_dialog_test_');
  });

  tearDown(() {
    Waypoint.linked.clear();
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // Ignore transient Windows file lock during test cleanup.
      }
    }
  });

  File settingsFile() => File(p.join(tempDir.path, 'settings.json'));

  void writeSettings(Map<String, dynamic> data) {
    settingsFile().writeAsStringSync(jsonEncode(data));
  }

  Future<void> pumpFrames(
    WidgetTester tester, {
    int count = 5,
    Duration step = const Duration(milliseconds: 100),
  }) async {
    await tester.pump();
    for (int i = 0; i < count; i++) {
      await tester.pump(step);
    }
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
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());
    Waypoint.linked['link2'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    await widgetTester.pumpWidget(buildDialog());
    await pumpFrames(widgetTester);

    expect(find.text('link1'), findsOneWidget);
    expect(find.text('link2'), findsOneWidget);

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });

  testWidgets('remove linked waypoint', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    String? deletedName;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedDeleted: (name) => deletedName = name),
    );
    await pumpFrames(widgetTester);

    final linkTile = find.widgetWithText(ListTile, 'link1');
    expect(linkTile, findsOneWidget);

    final removeBtn = find.descendant(
      of: linkTile,
      matching: find.byTooltip('Remove linked waypoint'),
    );
    expect(removeBtn, findsOneWidget);

    await widgetTester.tap(removeBtn);
    await pumpFrames(widgetTester);

    await widgetTester.tap(find.text('Confirm'));
    await pumpFrames(widgetTester);

    expect(deletedName, 'link1');

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });

  testWidgets('rename linked waypoint', (widgetTester) async {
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
    await pumpFrames(widgetTester);

    final linkTile = find.widgetWithText(ListTile, 'link1');
    expect(linkTile, findsOneWidget);

    final renameBtn = find.descendant(
      of: linkTile,
      matching: find.byTooltip('Rename linked waypoint'),
    );
    expect(renameBtn, findsOneWidget);

    await widgetTester.tap(renameBtn);
    await pumpFrames(widgetTester);

    await widgetTester.enterText(find.byType(TextField), 'link1renamed');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await pumpFrames(widgetTester);

    expect(oldName, 'link1');
    expect(newName, 'link1renamed');

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });

  testWidgets(
      'rename linked waypoint duplicate shows snackbar and skips callback',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());
    Waypoint.linked['link2'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    bool renamed = false;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedRenamed: (_, __) => renamed = true),
    );
    await pumpFrames(widgetTester);

    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'link1'),
      matching: find.byTooltip('Rename linked waypoint'),
    );
    await widgetTester.tap(renameBtn);
    await pumpFrames(widgetTester);

    await widgetTester.enterText(find.byType(TextField), 'link2');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pump();

    expect(renamed, isFalse);
    expect(
      find.text('A linked waypoint with that name already exists'),
      findsOneWidget,
    );

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });

  testWidgets('rename linked waypoint no change skips callback',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    Waypoint.linked['link1'] = const Pose2d(Translation2d(0, 0), Rotation2d());

    bool renamed = false;

    await widgetTester.pumpWidget(
      buildDialog(onLinkedRenamed: (_, __) => renamed = true),
    );
    await pumpFrames(widgetTester);

    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'link1'),
      matching: find.byTooltip('Rename linked waypoint'),
    );
    await widgetTester.tap(renameBtn);
    await pumpFrames(widgetTester);

    await widgetTester.enterText(find.byType(TextField), 'link1');
    await widgetTester.pump();

    await widgetTester.tap(find.text('Confirm'));
    await widgetTester.pump();

    expect(renamed, isFalse);

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });

  testWidgets('loads, adds, renames, and removes entries in named tabs',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    writeSettings({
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
    await pumpFrames(widgetTester);

    for (final (tab, entry) in [
      ('Controller Settings', 'pidDefault'),
      ('Heading Strats', 'faceTarget'),
      ('Commands', 'intakeOn'),
      ('Triggers', 'hasPiece'),
    ]) {
      final tabFinder = find.text(tab);
      await widgetTester.ensureVisible(tabFinder);
      await widgetTester.pumpAndSettle();
      await widgetTester.tap(tabFinder);
      await pumpFrames(widgetTester);
      expect(find.widgetWithText(ListTile, entry), findsOneWidget);
    }

    final commandsTab = find.text('Commands');
    await widgetTester.ensureVisible(commandsTab);
    await widgetTester.pumpAndSettle();
    await widgetTester.tap(commandsTab);
    await pumpFrames(widgetTester);
    expect(find.widgetWithText(ListTile, 'intakeOn'), findsOneWidget);

    await widgetTester.tap(find.text('Add Command'));
    await pumpFrames(widgetTester);
    await widgetTester.enterText(find.byType(TextField), 'shooterSpin');
    await widgetTester.tap(find.text('Add'));
    await pumpFrames(widgetTester);

    expect(find.widgetWithText(ListTile, 'shooterSpin'), findsOneWidget);
    expect(settingsChangedCount, 1);

    final renameBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'intakeOn'),
      matching: find.byTooltip('Rename Command'),
    );
    await widgetTester.tap(renameBtn);
    await pumpFrames(widgetTester);
    await widgetTester.enterText(find.byType(TextField), 'intakeStart');
    await widgetTester.tap(find.text('Confirm'));
    await pumpFrames(widgetTester);

    expect(renamedFrom, 'intakeOn');
    expect(renamedTo, 'intakeStart');
    expect(find.widgetWithText(ListTile, 'intakeStart'), findsOneWidget);
    expect(settingsChangedCount, 2);

    final removeBtn = find.descendant(
      of: find.widgetWithText(ListTile, 'intakeStart'),
      matching: find.byTooltip('Remove Command'),
    );
    await widgetTester.tap(removeBtn);
    await pumpFrames(widgetTester);
    await widgetTester.tap(find.text('Confirm'));
    await pumpFrames(widgetTester);

    expect(deletedEntry, 'intakeStart');
    expect(find.widgetWithText(ListTile, 'intakeStart'), findsNothing);
    expect(settingsChangedCount, 3);

    final savedJson =
        jsonDecode(settingsFile().readAsStringSync()) as Map<String, dynamic>;
    expect(savedJson['commands'], ['shooterSpin']);

    await widgetTester.pumpWidget(const SizedBox.shrink());
    await pumpFrames(widgetTester);
  });
}
