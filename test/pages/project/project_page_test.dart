import 'dart:convert';
import 'dart:io';

import 'package:file/memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:pathplanner/pages/goal_editor_page.dart';
import 'package:pathplanner/pages/project/project_item_card.dart';
import 'package:pathplanner/pages/project/project_page.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/prefs.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/custom_appbar.dart';
import 'package:pathplanner/widgets/dialogs/management_dialog.dart';
import 'package:pathplanner/widgets/editor/goalpicker_editor_page.dart';
import 'package:pathplanner/widgets/field_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:undo/undo.dart';

import '../../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late MemoryFileSystem fs;
  final String deployPath = Platform.isWindows ? 'C:\\deploy' : '/deploy';

  Map<String, dynamic> _goalFileJson(
    Goal goal, {
    String? folder,
  }) =>
      {
        ...goal.toJson(),
        'folder': folder,
      };

  Map<String, dynamic> _goalPickerFileJson(
    String name,
    GoalPicker picker, {
    String? folder,
  }) =>
      {
        'name': name,
        'folder': folder,
        ...picker.toJson(),
      };

  Widget _buildTestWidget() {
    return MaterialApp(
      home: Scaffold(
        body: ProjectPage(
          prefs: prefs,
          fieldImage: FieldImage.defaultField,
          pathplannerDirectory: fs.directory(deployPath),
          choreoDirectory: fs.directory(join(deployPath, 'choreo')),
          fs: fs,
          undoStack: ChangeStack(),
          shortcuts: false,
        ),
      ),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PrefsKeys.projectLeftWeight: 0.5,
      PrefsKeys.pathFolders: ['p'],
      PrefsKeys.autoFolders: ['a'],
    });
    prefs = await SharedPreferences.getInstance();
    fs = MemoryFileSystem(
      style: Platform.isWindows
          ? FileSystemStyle.windows
          : FileSystemStyle.posix,
    );
    Waypoint.linked.clear();
  });

  testWidgets('initially loading', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(ProjectItemCard), findsNothing);
  });

  testWidgets('loads empty project with default goal and goal picker',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ProjectItemCard), findsNWidgets(2));
    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(ProjectItemCard, 'Example GoalPicker'),
      findsOneWidget,
    );
  });

  testWidgets('loads populated project', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);

    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    final goal2 = Goal(
      name: 'goal2',
      waypoints: [Waypoint(anchor: const Translation2d(3.0, 4.0))],
    );
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [goal1.clone(), goal2.clone()],
    );

    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1)));
    await fs
        .file(join(deployPath, 'goals', 'goal2.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal2)));
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ProjectItemCard), findsNWidgets(3));
    expect(find.widgetWithText(ProjectItemCard, 'goal1'), findsOneWidget);
    expect(find.widgetWithText(ProjectItemCard, 'goal2'), findsOneWidget);
    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);
  });

  testWidgets('loads populated project w/ bad file contents',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);

    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [goal1.clone()],
    );

    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1)));
    await fs
        .file(join(deployPath, 'goals', 'goal2.goal'))
        .writeAsString('{{invalid json..[]}.');
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));
    await fs
        .file(join(deployPath, 'goalPickers', 'picker2.goalpicker'))
        .writeAsString('{{invalid json..[]}.');

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ProjectItemCard), findsNWidgets(2));
    expect(find.widgetWithText(ProjectItemCard, 'goal1'), findsOneWidget);
    expect(find.widgetWithText(ProjectItemCard, 'goal2'), findsNothing);
    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);
    expect(find.widgetWithText(ProjectItemCard, 'picker2'), findsNothing);
  });

  testWidgets('add new goal button', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final addButton = find.byTooltip('Add new goal');
    expect(addButton, findsOneWidget);

    await widgetTester.tap(addButton);
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'New Goal'), findsOneWidget);

    await widgetTester.tap(addButton);
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'New New Goal'),
      findsOneWidget,
    );
  });

  testWidgets('add new goal picker button', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final addButton = find.byTooltip('Add new GoalPicker');
    expect(addButton, findsOneWidget);

    await widgetTester.tap(addButton);
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'New GoalPicker'),
      findsOneWidget,
    );

    await widgetTester.tap(addButton);
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'New New GoalPicker'),
      findsOneWidget,
    );
  });

  testWidgets('duplicate goal', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final menuButton = find.descendant(
      of: find.widgetWithText(ProjectItemCard, 'Example Goal'),
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(menuButton, findsOneWidget);

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Duplicate'));
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'Copy of Example Goal'),
      findsOneWidget,
    );

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Duplicate'));
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'Copy of Copy of Example Goal'),
      findsOneWidget,
    );
  });

  testWidgets('duplicate goal picker', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [
        Goal(
          name: 'g1',
          waypoints: [Waypoint(anchor: const Translation2d(4.0, 6.0))],
        ),
      ],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final menuButton = find.descendant(
      of: find.widgetWithText(ProjectItemCard, 'picker1'),
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(menuButton, findsOneWidget);

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Duplicate'));
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'Copy of picker1'),
      findsOneWidget,
    );

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Duplicate'));
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'Copy of Copy of picker1'),
      findsOneWidget,
    );
  });

testWidgets('delete goal', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final menuButton = find.descendant(
      of: find.widgetWithText(ProjectItemCard, 'Example Goal'),
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(menuButton, findsOneWidget);

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Delete'));
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('DELETE'));
    await widgetTester.pumpAndSettle();

    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsNothing,
    );
    expect(
      fs.file(join(deployPath, 'goals', 'Example Goal.goal')).existsSync(),
      isFalse,
    );
  });

  testWidgets('delete goal picker', (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final menuButton = find.descendant(
      of: find.widgetWithText(ProjectItemCard, 'picker1'),
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(menuButton, findsOneWidget);

    await widgetTester.tap(menuButton);
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('Delete'));
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('DELETE'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsNothing);
    expect(
      fs
          .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
          .existsSync(),
      isFalse,
    );
  });

  testWidgets('rename goal rejects duplicate name then renames to unique name',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    final goal2 = Goal(
      name: 'goal2',
      waypoints: [Waypoint(anchor: const Translation2d(3.0, 4.0))],
    );
    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1)));
    await fs
        .file(join(deployPath, 'goals', 'goal2.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal2)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('goal1'), 'goal2');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('The file "goal2.goal" already exists'), findsOneWidget);

    await widgetTester.tap(find.text('OK'));
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('goal1'), 'goal3');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('goal3'), findsOneWidget);
    expect(
      fs.file(join(deployPath, 'goals', 'goal1.goal')).existsSync(),
      isFalse,
    );
    expect(
      fs.file(join(deployPath, 'goals', 'goal3.goal')).existsSync(),
      isTrue,
    );
  });

  testWidgets(
      'rename goal picker rejects duplicate name then renames to unique name',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    final picker2 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));
    await fs
        .file(join(deployPath, 'goalPickers', 'picker2.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker2', picker2)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('picker1'), 'picker2');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text('The file "picker2.goalpicker" already exists'),
      findsOneWidget,
    );

    await widgetTester.tap(find.text('OK'));
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('picker1'), 'picker3');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('picker3'), findsOneWidget);
    expect(
      fs
          .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
          .existsSync(),
      isFalse,
    );
    expect(
      fs
          .file(join(deployPath, 'goalPickers', 'picker3.goalpicker'))
          .existsSync(),
      isTrue,
    );
  });

testWidgets('open goal editor, rename in appbar, and return',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1600, 900));

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(ProjectItemCard, 'goal1'));
    await widgetTester.pumpAndSettle();

    expect(find.byType(GoalEditorPage), findsOneWidget);

    final nameField = find.descendant(
      of: find.byType(CustomAppBar),
      matching: find.text('goal1'),
    );
    expect(nameField, findsOneWidget);

    await widgetTester.enterText(nameField, 'goal2');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    final backButton = find.byType(BackButton);
    if (backButton.evaluate().isNotEmpty) {
      await widgetTester.tap(backButton, warnIfMissed: false);
      await widgetTester.pumpAndSettle();
    }
    if (find.byType(GoalEditorPage).evaluate().isNotEmpty) {
      await widgetTester.pageBack();
      await widgetTester.pumpAndSettle();
    }

    expect(find.byType(GoalEditorPage), findsNothing);
    expect(find.text('goal2'), findsOneWidget);
  });

  testWidgets('open goal picker editor, rename in appbar, and return',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1600, 900));

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(ProjectItemCard, 'picker1'));
    await widgetTester.pumpAndSettle();

    expect(find.byType(GoalPickerEditorPage), findsOneWidget);

    final nameField = find.descendant(
      of: find.byType(CustomAppBar),
      matching: find.text('picker1'),
    );
    expect(nameField, findsOneWidget);

    await widgetTester.enterText(nameField, 'picker2');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    final backButton = find.byType(BackButton);
    if (backButton.evaluate().isNotEmpty) {
      await widgetTester.tap(backButton, warnIfMissed: false);
      await widgetTester.pumpAndSettle();
    }
    if (find.byType(GoalPickerEditorPage).evaluate().isNotEmpty) {
      await widgetTester.pageBack();
      await widgetTester.pumpAndSettle();
    }

    expect(find.byType(GoalPickerEditorPage), findsNothing);
    expect(find.text('picker2'), findsOneWidget);
  });
  
  testWidgets('resize columns updates left weight preference',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.dragFrom(
      widgetTester.getCenter(find.byType(ProjectPage)),
      const Offset(-200, 0),
    );
    await widgetTester.pump(const Duration(seconds: 1));

    expect(prefs.getDouble(PrefsKeys.projectLeftWeight), closeTo(0.35, 0.01));

    await widgetTester.dragFrom(
      widgetTester.getCenter(find.byType(ProjectPage)) + const Offset(-200, 0),
      const Offset(400, 0),
    );
    await widgetTester.pump(const Duration(seconds: 1));

    expect(prefs.getDouble(PrefsKeys.projectLeftWeight), closeTo(0.65, 0.01));

    await widgetTester.dragFrom(
      widgetTester.getCenter(find.byType(ProjectPage)) + const Offset(200, 0),
      const Offset(-200, 0),
    );
    await widgetTester.pump(const Duration(seconds: 1));

    expect(prefs.getDouble(PrefsKeys.projectLeftWeight), closeTo(0.5, 0.01));
  });

  testWidgets('shows goal and goal picker folders', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(DragTarget<Goal>, 'p'), findsOneWidget);
    expect(find.widgetWithText(DragTarget<GoalPicker>, 'a'), findsOneWidget);
  });

  testWidgets('open and return from goal folder', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'p'));
    await widgetTester.pump();
    expect(find.widgetWithText(DragTarget<Goal>, 'p'), findsNothing);
    expect(find.widgetWithText(DragTarget<Goal>, 'Root Folder'), findsOneWidget);

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'Root Folder'));
    await widgetTester.pump();
    expect(find.widgetWithText(DragTarget<Goal>, 'p'), findsOneWidget);
    expect(find.widgetWithText(DragTarget<Goal>, 'Root Folder'), findsNothing);
  });

  testWidgets('open and return from goal picker folder', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(DragTarget<GoalPicker>, 'a'));
    await widgetTester.pump();
    expect(find.widgetWithText(DragTarget<GoalPicker>, 'a'), findsNothing);
    expect(
      find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'),
      findsOneWidget,
    );

    await widgetTester
        .tap(find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'));
    await widgetTester.pump();
    expect(find.widgetWithText(DragTarget<GoalPicker>, 'a'), findsOneWidget);
    expect(find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'), findsNothing);
  });

  testWidgets('drag goal to folder and back to root', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final goalOffset = widgetTester
        .getCenter(find.widgetWithText(ProjectItemCard, 'Example Goal'));
    final folderOffset =
        widgetTester.getCenter(find.widgetWithText(DragTarget<Goal>, 'p'));

    await widgetTester.dragFrom(goalOffset, folderOffset - goalOffset);
    await widgetTester.pump();

    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsNothing,
    );

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'p'));
    await widgetTester.pump();

    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsOneWidget,
    );

    final insideGoalOffset = widgetTester
        .getCenter(find.widgetWithText(ProjectItemCard, 'Example Goal'));
    final rootFolderOffset = widgetTester
        .getCenter(find.widgetWithText(DragTarget<Goal>, 'Root Folder'));

    await widgetTester.dragFrom(
      insideGoalOffset,
      rootFolderOffset - insideGoalOffset,
    );
    await widgetTester.pump();

    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsNothing,
    );

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'Root Folder'));
    await widgetTester.pump();

    expect(
      find.widgetWithText(ProjectItemCard, 'Example Goal'),
      findsOneWidget,
    );
  });

  testWidgets('drag goal picker to folder and back to root', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(jsonEncode(_goalPickerFileJson('picker1', picker1)));

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final pickerOffset =
        widgetTester.getCenter(find.widgetWithText(ProjectItemCard, 'picker1'));
    final folderOffset = widgetTester
        .getCenter(find.widgetWithText(DragTarget<GoalPicker>, 'a'));

    await widgetTester.dragFrom(pickerOffset, folderOffset - pickerOffset);
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsNothing);

    await widgetTester.tap(find.widgetWithText(DragTarget<GoalPicker>, 'a'));
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);

    final insidePickerOffset =
        widgetTester.getCenter(find.widgetWithText(ProjectItemCard, 'picker1'));
    final rootFolderOffset = widgetTester
        .getCenter(find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'));

    await widgetTester.dragFrom(
      insidePickerOffset,
      rootFolderOffset - insidePickerOffset,
    );
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsNothing);

    await widgetTester
        .tap(find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'));
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);
  });

  testWidgets('add goal folder and goal picker folder', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final addFolderButtons = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton &&
          widget.tooltip == 'Add new folder' &&
          widget.icon is Icon &&
          (widget.icon as Icon).icon == Icons.create_new_folder_outlined,
    );
    expect(addFolderButtons, findsNWidgets(2));

    await widgetTester.tap(addFolderButtons.first);
    await widgetTester.pumpAndSettle();
    expect(find.text('New Folder'), findsOneWidget);

    await widgetTester.tap(addFolderButtons.last);
    await widgetTester.pumpAndSettle();
    expect(find.text('New Folder'), findsNWidgets(2));
  });

  testWidgets('delete goal folder cancel and confirm', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1, folder: 'p')));

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'p'));
    await widgetTester.pump();

    expect(find.byTooltip('Delete goal folder'), findsOneWidget);

    await widgetTester.tap(find.byTooltip('Delete goal folder'));
    await widgetTester.pumpAndSettle();

    expect(find.text('CANCEL'), findsOneWidget);
    expect(find.text('DELETE'), findsOneWidget);

    await widgetTester.tap(find.text('CANCEL'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'goal1'), findsOneWidget);

    await widgetTester.tap(find.byTooltip('Delete goal folder'));
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('DELETE'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'goal1'), findsNothing);
    expect(
      fs.file(join(deployPath, 'goals', 'goal1.goal')).existsSync(),
      isFalse,
    );
  });

  testWidgets('delete goal picker folder cancel and confirm',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(
          jsonEncode(_goalPickerFileJson('picker1', picker1, folder: 'a')),
        );

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.widgetWithText(DragTarget<GoalPicker>, 'a'));
    await widgetTester.pump();

    expect(find.byTooltip('Delete GoalPicker folder'), findsOneWidget);

    await widgetTester.tap(find.byTooltip('Delete GoalPicker folder'));
    await widgetTester.pumpAndSettle();

    expect(find.text('CANCEL'), findsOneWidget);
    expect(find.text('DELETE'), findsOneWidget);

    await widgetTester.tap(find.text('CANCEL'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);

    await widgetTester.tap(find.byTooltip('Delete GoalPicker folder'));
    await widgetTester.pumpAndSettle();

    await widgetTester.tap(find.text('DELETE'));
    await widgetTester.pumpAndSettle();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsNothing);
    expect(
      fs
          .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
          .existsSync(),
      isFalse,
    );
  });

  testWidgets('rename goal folder and reject duplicate folder name',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await prefs.setStringList(PrefsKeys.pathFolders, ['p', 'other']);

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    final goal1 = Goal(
      name: 'goal1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    await fs
        .file(join(deployPath, 'goals', 'goal1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1, folder: 'p')));

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('p'), 'r');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pump();

    expect(find.widgetWithText(DragTarget<Goal>, 'p'), findsNothing);
    expect(find.widgetWithText(DragTarget<Goal>, 'r'), findsOneWidget);

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'r'));
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'goal1'), findsOneWidget);

    await widgetTester.tap(find.widgetWithText(DragTarget<Goal>, 'Root Folder'));
    await widgetTester.pump();

    await widgetTester.enterText(find.text('other'), 'r');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.textContaining('Unable to Rename'), findsOneWidget);
  });

  testWidgets('rename goal picker folder and reject duplicate folder name',
      (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;

    await prefs.setStringList(PrefsKeys.autoFolders, ['a', 'other']);

    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    await fs
        .file(join(deployPath, 'goalPickers', 'picker1.goalpicker'))
        .writeAsString(
          jsonEncode(_goalPickerFileJson('picker1', picker1, folder: 'a')),
        );

    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    await widgetTester.enterText(find.text('a'), 'r');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pump();

    expect(find.widgetWithText(DragTarget<GoalPicker>, 'a'), findsNothing);
    expect(find.widgetWithText(DragTarget<GoalPicker>, 'r'), findsOneWidget);

    await widgetTester.tap(find.widgetWithText(DragTarget<GoalPicker>, 'r'));
    await widgetTester.pump();

    expect(find.widgetWithText(ProjectItemCard, 'picker1'), findsOneWidget);

    await widgetTester
        .tap(find.widgetWithText(DragTarget<GoalPicker>, 'Root Folder'));
    await widgetTester.pump();

    await widgetTester.enterText(find.text('other'), 'r');
    await widgetTester.testTextInput.receiveAction(TextInputAction.done);
    await widgetTester.pumpAndSettle();

    expect(find.textContaining('Unable to Rename'), findsOneWidget);
  });

  testWidgets('tapping FAB opens ManagementDialog', (widgetTester) async {
    FlutterError.onError = ignoreOverflowErrors;
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    final fab = find.byType(FloatingActionButton);
    expect(fab, findsOneWidget);

    await widgetTester.tap(fab);
    await widgetTester.pumpAndSettle();

    expect(find.byType(ManagementDialog), findsOneWidget);
  });

  testWidgets('search bar filters goals and goal pickers',
      (widgetTester) async {
    await widgetTester.binding.setSurfaceSize(const Size(1280, 720));

    await fs.directory(join(deployPath, 'goals')).create(recursive: true);
    await fs
        .directory(join(deployPath, 'goalPickers'))
        .create(recursive: true);

    final goal1 = Goal(
      name: 'Test Goal 1',
      waypoints: [Waypoint(anchor: const Translation2d(1.0, 2.0))],
    );
    final goal2 = Goal(
      name: 'Another Goal',
      waypoints: [Waypoint(anchor: const Translation2d(3.0, 4.0))],
    );
    final picker1 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );
    final picker2 = GoalPicker(
      startPose: const Pose2d(Translation2d(2.0, 7.0), Rotation2d()),
      goals: [],
    );

    await fs
        .file(join(deployPath, 'goals', 'Test Goal 1.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal1)));
    await fs
        .file(join(deployPath, 'goals', 'Another Goal.goal'))
        .writeAsString(jsonEncode(_goalFileJson(goal2)));
    await fs
        .file(join(deployPath, 'goalPickers', 'Test Picker 1.goalpicker'))
        .writeAsString(
          jsonEncode(_goalPickerFileJson('Test Picker 1', picker1)),
        );
    await fs
        .file(join(deployPath, 'goalPickers', 'Another Picker.goalpicker'))
        .writeAsString(
          jsonEncode(_goalPickerFileJson('Another Picker', picker2)),
        );

    await widgetTester.pumpWidget(_buildTestWidget());
    await widgetTester.pumpAndSettle();

    expect(find.text('Test Goal 1'), findsOneWidget);
    expect(find.text('Another Goal'), findsOneWidget);
    expect(find.text('Test Picker 1'), findsOneWidget);
    expect(find.text('Another Picker'), findsOneWidget);

    final goalSearchBar = find.widgetWithText(TextField, 'Search for Goals...');
    await widgetTester.enterText(goalSearchBar, 'Test');
    await widgetTester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Test Goal 1'), findsOneWidget);
    expect(find.text('Another Goal'), findsNothing);

    await widgetTester.enterText(goalSearchBar, '');
    await widgetTester.pumpAndSettle(const Duration(milliseconds: 300));

    final pickerSearchBar =
        find.widgetWithText(TextField, 'Search for GoalPickers...');
    await widgetTester.enterText(pickerSearchBar, 'Another');
    await widgetTester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Test Picker 1'), findsNothing);
    expect(find.text('Another Picker'), findsOneWidget);

    await widgetTester.enterText(pickerSearchBar, 'picker');
    await widgetTester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Test Picker 1'), findsOneWidget);
    expect(find.text('Another Picker'), findsOneWidget);
  });
}