import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/editor/tree_widgets/goals_tree.dart';
import 'package:undo/undo.dart';

void main() {
  GoalPicker createPicker(List<Goal> goals) {
    return GoalPicker(
      startPose: const Pose2d(Translation2d(0, 0), Rotation2d()),
      goals: goals,
    );
  }

  testWidgets('shows goals and adds a waypoint to a goal', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));

    final picker = createPicker([
      Goal(
        name: '',
        waypoints: [Waypoint(anchor: const Translation2d(1, 1))],
      ),
    ]);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GoalsTree(path: picker, undoStack: ChangeStack()),
        ),
      ),
    ));

    expect(find.text('Goal 1'), findsOneWidget);
    expect(find.text('Waypoint 1'), findsOneWidget);

    await tester.tap(find.byTooltip('Add Waypoint'));
    await tester.pump();

    expect(picker.goals.single.waypoints.length, 2);
    expect(find.text('Waypoint 2'), findsOneWidget);
    expect(find.text('Heading Strat'), findsNWidgets(2));
    expect(find.text('Controller Setting'), findsNWidgets(2));
    expect(find.text('Arrival Tolerance (M)'), findsNWidgets(2));
    expect(find.text('Rotation Tolerance (Deg)'), findsNWidgets(2));
  });

  testWidgets('adds, reorders, deletes, and undoes goals', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));

    final picker = createPicker([
      Goal(
        name: 'First',
        waypoints: [Waypoint(anchor: const Translation2d(1, 1))],
      ),
    ]);
    final undoStack = ChangeStack();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GoalsTree(path: picker, undoStack: undoStack),
        ),
      ),
    ));

    // Add second goal
    await tester.tap(find.byTooltip('Add Goal'));
    await tester.pump();
    expect(picker.goals.length, 2);
    expect(find.text('Goal 1: First'), findsOneWidget);
    expect(find.text('Goal 2'), findsOneWidget);

    // Move second goal up so it becomes Goal 1
    await tester.tap(find.byTooltip('Move Goal Up').last);
    await tester.pump();
    expect(picker.goals.first.name, isEmpty);
    expect(picker.goals.last.name, 'First');

    // Delete first goal
    await tester.tap(find.byTooltip('Delete Goal').first);
    await tester.pump();
    expect(picker.goals.length, 1);
    expect(picker.goals.single.name, 'First');

    // Undo deletion
    undoStack.undo();
    await tester.pump();
    expect(picker.goals.length, 2);
  });
}