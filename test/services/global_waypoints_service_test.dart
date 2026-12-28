
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/global_waypoints_service.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';

void main() {
  late Directory tempDir;

  Waypoint createWaypoint(
    double x,
    double y, {
    String? globalName,
    double toleranceM = 0.5,
    double toleranceDeg = 5.0,
  }) {
    return Waypoint(
      anchor: Translation2d(x, y),
    )
      ..globalWaypointName = globalName
      ..toleranceM = toleranceM
      ..toleranceDeg = toleranceDeg;
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'global_waypoints_test_',
    );

    GlobalWaypointsService.resetProjectState();
    GlobalWaypointsService.setProjectDeployDirectory(tempDir);
  });

  tearDown(() async {
    GlobalWaypointsService.resetProjectState();

    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('GlobalWaypointsService', () {
    group('lookup', () {
      test('returns null when a waypoint does not exist', () {
        expect(GlobalWaypointsService.getByName('Missing'), isNull);
        expect(
          GlobalWaypointsService.resolveWaypoint(name: 'Missing'),
          isNull,
        );
      });

      test('lookup is case-insensitive and ignores surrounding whitespace',
          () async {
        final waypoint = createWaypoint(2.0, 3.0);

        await GlobalWaypointsService.upsertAndPropagate(
          name: '  Loading Station  ',
          waypoint: waypoint,
        );

        expect(
          GlobalWaypointsService.getByName('loading station'),
          isNotNull,
        );
        expect(
          GlobalWaypointsService.getByName(' LOADING STATION '),
          isNotNull,
        );
        expect(
          GlobalWaypointsService.resolveWaypoint(
            name: 'loading station',
          ),
          isNotNull,
        );
      });

      test('resolveWaypoint returns null for null or empty names', () {
        expect(
          GlobalWaypointsService.resolveWaypoint(),
          isNull,
        );
        expect(
          GlobalWaypointsService.resolveWaypoint(name: ''),
          isNull,
        );
        expect(
          GlobalWaypointsService.resolveWaypoint(name: '   '),
          isNull,
        );
      });

      test('allWaypoints is unmodifiable', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Waypoint A',
          waypoint: createWaypoint(1.0, 2.0),
        );

        expect(
          () => GlobalWaypointsService.allWaypoints.clear(),
          throwsUnsupportedError,
        );
      });
    });

    group('upsertAndPropagate', () {
      test('creates a new global waypoint', () async {
        final waypoint = createWaypoint(2.0, 4.0);

        final entry = await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: waypoint,
        );

        expect(entry.name, 'Start');
        expect(entry.waypoint.anchor.x, closeTo(2.0, 0.0001));
        expect(entry.waypoint.anchor.y, closeTo(4.0, 0.0001));
        expect(GlobalWaypointsService.allWaypoints, hasLength(1));
      });

      test('updates an existing waypoint without creating a duplicate',
          () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        final updated = await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(5.0, 6.0),
        );

        expect(GlobalWaypointsService.allWaypoints, hasLength(1));
        expect(updated.waypoint.anchor.x, closeTo(5.0, 0.0001));
        expect(updated.waypoint.anchor.y, closeTo(6.0, 0.0001));
      });

      test('stores a clone rather than the supplied waypoint', () async {
        final waypoint = createWaypoint(1.0, 2.0);

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: waypoint,
        );

        waypoint.move(9.0, 10.0);

        final stored = GlobalWaypointsService.resolveWaypoint(
          name: 'Start',
        );

        expect(stored!.anchor.x, closeTo(1.0, 0.0001));
        expect(stored.anchor.y, closeTo(2.0, 0.0001));
      });

      test('renames an existing waypoint', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Old Name',
          waypoint: createWaypoint(1.0, 2.0),
        );

        final renamed = await GlobalWaypointsService.upsertAndPropagate(
          name: 'New Name',
          previousName: 'Old Name',
          waypoint: createWaypoint(3.0, 4.0),
        );

        expect(renamed.name, 'New Name');
        expect(GlobalWaypointsService.getByName('Old Name'), isNull);
        expect(GlobalWaypointsService.getByName('New Name'), isNotNull);
        expect(GlobalWaypointsService.allWaypoints, hasLength(1));
      });

      test('renaming is case-insensitive', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Loading Station',
          waypoint: createWaypoint(1.0, 2.0),
        );

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'New Station',
          previousName: '  loading station ',
          waypoint: createWaypoint(3.0, 4.0),
        );

        expect(
          GlobalWaypointsService.getByName('Loading Station'),
          isNull,
        );
        expect(
          GlobalWaypointsService.getByName('New Station'),
          isNotNull,
        );
      });
    });

    group('persistence', () {
      test('saves global waypoints to global_waypoints.json', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(2.0, 3.0),
        );

        final file = File(
          '${tempDir.path}${Platform.pathSeparator}global_waypoints.json',
        );

        expect(await file.exists(), isTrue);

        final json = jsonDecode(await file.readAsString())
            as Map<String, dynamic>;

        expect(json['waypoints'], hasLength(1));
        expect(json['waypoints'][0]['name'], 'Start');
      });

      test('loads previously saved global waypoints', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(2.0, 3.0),
        );

        // Clear in-memory state while keeping the project directory.
        GlobalWaypointsService.resetProjectState();
        GlobalWaypointsService.setProjectDeployDirectory(tempDir);

        await GlobalWaypointsService.loadProjectAssets();

        final loaded = GlobalWaypointsService.getByName('Start');

        expect(loaded, isNotNull);
        expect(loaded!.waypoint.anchor.x, closeTo(2.0, 0.0001));
        expect(loaded.waypoint.anchor.y, closeTo(3.0, 0.0001));
      });

      test('loading replaces existing in-memory entries', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Saved',
          waypoint: createWaypoint(1.0, 2.0),
        );

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Unsaved',
          waypoint: createWaypoint(3.0, 4.0),
        );

        final file = File(
          '${tempDir.path}${Platform.pathSeparator}global_waypoints.json',
        );

        await file.writeAsString(
          jsonEncode({
            'waypoints': [
              {
                'name': 'Only Saved',
                'waypoint': createWaypoint(5.0, 6.0).toJson(),
              },
            ],
          }),
        );

        await GlobalWaypointsService.loadProjectAssets();

        expect(GlobalWaypointsService.allWaypoints, hasLength(1));
        expect(GlobalWaypointsService.getByName('Saved'), isNull);
        expect(GlobalWaypointsService.getByName('Unsaved'), isNull);
        expect(
          GlobalWaypointsService.getByName('Only Saved'),
          isNotNull,
        );
      });

      test('supports a top-level JSON list when loading', () async {
        final file = File(
          '${tempDir.path}${Platform.pathSeparator}global_waypoints.json',
        );

        await file.writeAsString(
          jsonEncode([
            {
              'name': 'Start',
              'waypoint': createWaypoint(1.0, 2.0).toJson(),
            },
          ]),
        );

        await GlobalWaypointsService.loadProjectAssets();

        expect(GlobalWaypointsService.getByName('Start'), isNotNull);
      });
    });

    group('deletion', () {
      test('deletes an existing waypoint', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        await GlobalWaypointsService.deleteWaypoint('Start');

        expect(GlobalWaypointsService.getByName('Start'), isNull);
        expect(GlobalWaypointsService.allWaypoints, isEmpty);
      });

      test('deletion is case-insensitive', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Loading Station',
          waypoint: createWaypoint(1.0, 2.0),
        );

        await GlobalWaypointsService.deleteWaypoint(' loading station ');

        expect(GlobalWaypointsService.allWaypoints, isEmpty);
      });

      test('deleting a nonexistent waypoint does nothing', () async {
        final revisionBefore = GlobalWaypointsService.revision.value;

        await GlobalWaypointsService.deleteWaypoint('Missing');

        expect(GlobalWaypointsService.allWaypoints, isEmpty);
        expect(
          GlobalWaypointsService.revision.value,
          revisionBefore,
        );
      });

      test('deleting an empty name does nothing', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        final revisionBefore = GlobalWaypointsService.revision.value;

        await GlobalWaypointsService.deleteWaypoint('   ');

        expect(GlobalWaypointsService.allWaypoints, hasLength(1));
        expect(
          GlobalWaypointsService.revision.value,
          revisionBefore,
        );
      });
    });

    group('live updates', () {
      test('notifies listeners when a waypoint is created', () async {
        GlobalWaypointEntry? notifiedEntry;
        String? notifiedPreviousName;

        void listener(
          GlobalWaypointEntry entry, {
          String? previousName,
        }) {
          notifiedEntry = entry;
          notifiedPreviousName = previousName;
        }

        GlobalWaypointsService.addLiveListener(listener);

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        GlobalWaypointsService.removeLiveListener(listener);

        expect(notifiedEntry, isNotNull);
        expect(notifiedEntry!.name, 'Start');
        expect(notifiedPreviousName, isNull);
      });

      test('includes the previous name when renaming', () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Old Name',
          waypoint: createWaypoint(1.0, 2.0),
        );

        String? notifiedPreviousName;

        void listener(
          GlobalWaypointEntry entry, {
          String? previousName,
        }) {
          notifiedPreviousName = previousName;
        }

        GlobalWaypointsService.addLiveListener(listener);

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'New Name',
          previousName: 'Old Name',
          waypoint: createWaypoint(3.0, 4.0),
        );

        GlobalWaypointsService.removeLiveListener(listener);

        expect(notifiedPreviousName, 'Old Name');
      });

      test('increments revision once for an upsert', () async {
        final revisionBefore = GlobalWaypointsService.revision.value;

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        expect(
          GlobalWaypointsService.revision.value,
          revisionBefore + 1,
        );
      });

      test('increments revision once when deleting an existing waypoint',
          () async {
        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        final revisionBefore = GlobalWaypointsService.revision.value;

        await GlobalWaypointsService.deleteWaypoint('Start');

        expect(
          GlobalWaypointsService.revision.value,
          revisionBefore + 1,
        );
      });

      test('continues notifying other listeners if one throws', () async {
        var secondListenerCalled = false;

        void throwingListener(
          GlobalWaypointEntry entry, {
          String? previousName,
        }) {
          throw Exception('Listener failure');
        }

        void secondListener(
          GlobalWaypointEntry entry, {
          String? previousName,
        }) {
          secondListenerCalled = true;
        }

        GlobalWaypointsService.addLiveListener(throwingListener);
        GlobalWaypointsService.addLiveListener(secondListener);

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(1.0, 2.0),
        );

        GlobalWaypointsService.removeLiveListener(throwingListener);
        GlobalWaypointsService.removeLiveListener(secondListener);

        expect(secondListenerCalled, isTrue);
      });
    });

    group('canonical goal propagation', () {
      test('updates linked waypoints in registered canonical goals',
          () async {
        final goalName = 'Canonical Test ${tempDir.path.hashCode}';
        final goalFile = File(
          '${tempDir.path}${Platform.pathSeparator}$goalName.goal',
        );

        final linkedWaypoint = createWaypoint(
          1.0,
          2.0,
          globalName: 'Start',
        );

        final goal = Goal(
          name: goalName,
          waypoints: [linkedWaypoint],
        );

        GoalPickerSyncService.registerGoalFile(
          goalName,
          goalFile,
          goal: goal,
        );

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(
            5.0,
            6.0,
            toleranceM: 0.15,
            toleranceDeg: 2.0,
          ),
        );

        expect(linkedWaypoint.anchor.x, closeTo(5.0, 0.0001));
        expect(linkedWaypoint.anchor.y, closeTo(6.0, 0.0001));
        expect(linkedWaypoint.toleranceM, closeTo(0.15, 0.0001));
        expect(linkedWaypoint.toleranceDeg, closeTo(2.0, 0.0001));
      });

      test('updates linked waypoints when the global name changes',
          () async {
        final goalName = 'Rename Test ${tempDir.path.hashCode}';
        final goalFile = File(
          '${tempDir.path}${Platform.pathSeparator}$goalName.goal',
        );

        final linkedWaypoint = createWaypoint(
          1.0,
          2.0,
          globalName: 'Old Name',
        );

        final goal = Goal(
          name: goalName,
          waypoints: [linkedWaypoint],
        );

        GoalPickerSyncService.registerGoalFile(
          goalName,
          goalFile,
          goal: goal,
        );

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'New Name',
          previousName: 'Old Name',
          waypoint: createWaypoint(3.0, 4.0),
        );

        expect(linkedWaypoint.globalWaypointName, 'New Name');
        expect(linkedWaypoint.anchor.x, closeTo(3.0, 0.0001));
        expect(linkedWaypoint.anchor.y, closeTo(4.0, 0.0001));
      });
    });

    group('project file propagation', () {
      test('updates linked waypoints in goal files on disk', () async {
        final goalsDir = Directory(
          '${tempDir.path}${Platform.pathSeparator}goals',
        );
        await goalsDir.create(recursive: true);

        final goalFile = File(
          '${goalsDir.path}${Platform.pathSeparator}Goal B.goal',
        );

        final oldWaypoint = createWaypoint(
          1.0,
          2.0,
          globalName: 'Old Name',
        );

        await goalFile.writeAsString(
          jsonEncode({
            'name': 'Goal B',
            'waypoints': [
              {
                'globalWaypointName': 'Old Name',
                ...oldWaypoint.toJson(),
              },
            ],
          }),
        );

        final newWaypoint = createWaypoint(7.0, 8.0);

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'New Name',
          previousName: 'Old Name',
          waypoint: newWaypoint,
        );

        final updatedJson = jsonDecode(await goalFile.readAsString())
            as Map<String, dynamic>;

        final updatedWaypoint =
            (updatedJson['waypoints'] as List).first
                as Map<String, dynamic>;

        expect(updatedWaypoint['globalWaypointName'], 'New Name');
        expect(
          updatedWaypoint['anchor'],
          newWaypoint.toJson()['anchor'],
        );
      });

      test('updates nested waypoint references in JSON files', () async {
        final file = File(
          '${tempDir.path}${Platform.pathSeparator}nested.json',
        );

        await file.writeAsString(
          jsonEncode({
            'someData': {
              'waypoints': [
                {
                  'globalWaypointName': 'Start',
                  ...createWaypoint(1.0, 2.0).toJson(),
                },
              ],
            },
          }),
        );

        await GlobalWaypointsService.upsertAndPropagate(
          name: 'Start',
          waypoint: createWaypoint(9.0, 10.0),
        );

        final json = jsonDecode(await file.readAsString())
            as Map<String, dynamic>;

        final waypoint = ((json['someData']
            as Map<String, dynamic>)['waypoints'] as List)
            .first as Map<String, dynamic>;

        expect(
          waypoint['anchor'],
          createWaypoint(9.0, 10.0).toJson()['anchor'],
        );
      });
    });

    group('snapshots', () {
      test('toGoalSnapshot creates a goal with a cloned waypoint', () async {
        final entry = await GlobalWaypointsService.upsertAndPropagate(
          name: 'Snapshot',
          waypoint: createWaypoint(2.0, 3.0),
        );

        final snapshot = GlobalWaypointsService.toGoalSnapshot(entry);

        expect(snapshot.name, 'Snapshot');
        expect(snapshot.waypoints, hasLength(1));
        expect(snapshot.waypoints.first.anchor.x, closeTo(2.0, 0.0001));
        expect(snapshot.waypoints.first.anchor.y, closeTo(3.0, 0.0001));

        snapshot.waypoints.first.move(9.0, 10.0);

        expect(entry.waypoint.anchor.x, closeTo(2.0, 0.0001));
        expect(entry.waypoint.anchor.y, closeTo(3.0, 0.0001));
      });
    });
  });
}
