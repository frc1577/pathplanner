import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/util/path_painter_util.dart';
import 'package:pathplanner/pages/goal_editor_page.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/editor/path_painter.dart';
import 'package:pathplanner/widgets/field_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:undo/undo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    GoalPickerSyncService.resetProjectState();
  });

  Future<void> pumpEditor(WidgetTester tester, Goal goal) async {
    await tester.binding.setSurfaceSize(const Size(1400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: GoalEditorPage(
        prefs: prefs,
        goal: goal,
        fieldImage: FieldImage.defaultField,
        onRenamed: (_) {},
        undoStack: ChangeStack(),
        shortcuts: false,
      ),
    ));
    await tester.pump();
  }

  Finder switchTile(String title) => find.widgetWithText(SwitchListTile, title);

  testWidgets('Completion Conditions heading sits above the conditions',
      (tester) async {
    await pumpEditor(tester, Goal(name: 'G', waypoints: []));

    final headingY = tester.getTopLeft(find.text('Completion Conditions')).dy;
    for (final title in [
      'Command-Based Goal🎮',
      'Finish When Drive Finishes🏁',
      'With Success Condition✅',
      'Success After Time⏱️',
      'With Failure Condition❌',
      'Fail After Time⌛',
    ]) {
      expect(tester.getTopLeft(switchTile(title)).dy, greaterThan(headingY),
          reason: '$title should be under the heading');
    }
    for (final title in ['Transparent🧛', 'Distance Mode📏']) {
      expect(tester.getTopLeft(switchTile(title)).dy, lessThan(headingY),
          reason: '$title is a goal option, not a completion condition');
    }
  });

  testWidgets('timer success field appears and edits the goal', (tester) async {
    final goal = Goal(name: 'G', waypoints: []);
    await pumpEditor(tester, goal);

    expect(
        find.widgetWithText(TextFormField, 'Succeed after (s)'), findsNothing);
    await tester.tap(switchTile('Success After Time⏱️'));
    await tester.pump();
    expect(goal.withTimerSuccessCondition, isTrue);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Succeed after (s)'), '1.5');
    await tester.pump();
    expect(goal.timerSuccessSeconds, 1.5);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Succeed after (s)'), '-2');
    await tester.pump();
    expect(goal.timerSuccessSeconds, 1.5,
        reason: 'negative times are rejected');
  });

  testWidgets('backup goal shows for a timer failure alone', (tester) async {
    final goal = Goal(name: 'G', waypoints: []);
    await pumpEditor(tester, goal);

    expect(find.text('No Backup Goal'), findsNothing);
    await tester.tap(switchTile('Fail After Time⌛'));
    await tester.pump();
    expect(goal.withTimerFailureCondition, isTrue);
    expect(find.text('No Backup Goal'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Fail after (s)'), '3');
    await tester.pump();
    expect(goal.timerFailureSeconds, 3.0);
  });

  testWidgets('distance mode shows its fields and warns about waypoints',
      (tester) async {
    final goal = Goal(
        name: 'G', waypoints: [Waypoint(anchor: const Translation2d(1, 1))]);
    await pumpEditor(tester, goal);

    expect(find.widgetWithText(TextFormField, 'X (m)'), findsNothing);
    await tester.tap(switchTile('Distance Mode📏'));
    await tester.pump();
    expect(goal.withDistanceMode, isTrue);
    expect(find.textContaining('ignores distance mode'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'X (m)'), '-1');
    await tester.enterText(find.widgetWithText(TextFormField, 'Rot (°)'), '45');
    await tester.pump();
    expect(goal.distanceX, -1.0);
    expect(goal.distanceRotDeg, 45.0);
  });

  testWidgets('transparent switch edits the goal', (tester) async {
    final goal = Goal(name: 'G', waypoints: []);
    await pumpEditor(tester, goal);

    await tester.tap(switchTile('Transparent🧛'));
    await tester.pump();
    expect(goal.transparent, isTrue);
    expect(find.text('No After Goal Command'), findsOneWidget);
  });

  testWidgets('arrow keys move the waypoint the way they point',
      (tester) async {
    final goal = Goal(
        name: 'G', waypoints: [Waypoint(anchor: const Translation2d(1, 1))]);
    await pumpEditor(tester, goal);

    final field = FieldImage.defaultField;
    final fieldBox = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is PathPainter);
    Offset pixel() => PathPainterUtil.pointToPixelOffset(
        goal.waypoints.single.anchor,
        tester.getSize(fieldBox).width / field.defaultSize.width,
        field);

    await tester.tapAt(tester.getTopLeft(fieldBox) + pixel());
    await tester.pumpAndSettle();

    for (final (key, direction) in [
      (LogicalKeyboardKey.arrowLeft, const Offset(-1, 0)),
      (LogicalKeyboardKey.arrowRight, const Offset(1, 0)),
      (LogicalKeyboardKey.arrowUp, const Offset(0, -1)),
      (LogicalKeyboardKey.arrowDown, const Offset(0, 1)),
    ]) {
      final before = pixel();
      await tester.sendKeyEvent(key);
      await tester.pump();
      final moved = pixel() - before;
      expect(moved.distance, greaterThan(0), reason: key.debugName);
      expect((moved / moved.distance - direction).distance, lessThan(1e-3),
          reason: key.debugName);
    }
  });
}
