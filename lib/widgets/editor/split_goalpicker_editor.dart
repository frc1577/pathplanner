import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:multi_split_view/multi_split_view.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/path/goal_preview.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/robot_features/feature.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/trajectory/config.dart';
import 'package:pathplanner/util/path_painter_util.dart';
import 'package:pathplanner/util/prefs.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/field_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:undo/undo.dart';

class SplitGoalPickerEditor extends StatefulWidget {
  final SharedPreferences prefs;
  final GoalPicker goalPicker;
  final List<Goal> allGoals;
  final String? pickerKey;
  final VoidCallback? onGoalPickerChanged;
  final FieldImage fieldImage;
  final ChangeStack undoStack;
  final ValueChanged<Goal>? onEditGoalPressed;
  final ValueChanged<Goal>? onPromoteGoalToProject;

  const SplitGoalPickerEditor({
    required this.prefs,
    required this.goalPicker,
    required this.allGoals,
    required this.fieldImage,
    required this.undoStack,
    this.pickerKey,
    this.onGoalPickerChanged,
    this.onEditGoalPressed,
    this.onPromoteGoalToProject,
    super.key,
  });

  @override
  State<SplitGoalPickerEditor> createState() => _SplitGoalPickerEditorState();
}

class _SplitGoalPickerEditorState extends State<SplitGoalPickerEditor> {
  static const String _viewRotationPrefKey = 'fieldViewRotationDeg';

  final MultiSplitViewController _controller = MultiSplitViewController();
  int? _hoveredGoalIndex;
  late bool _treeOnRight;
  bool _panelHidden = false;
  late bool _showGrid;
  late int _viewQuarterTurns;

  bool _hoveringStartPose = false;
  bool _hoveringStartHeading = false;
  bool _draggingStartPose = false;
  bool _draggingStartHeading = false;
  Pose2d? _startPoseDragSnapshot;

  late TextEditingController _startXController;
  late TextEditingController _startYController;
  late TextEditingController _startRotController;

  List<Goal> _availableGoals() {
    final seen = <int>{};
    final list = <Goal>[];
    for (final g in [
      ...GoalPickerSyncService.canonicalGoals,
      ...widget.allGoals,
    ]) {
      if (seen.add(identityHashCode(g))) {
        list.add(g);
      }
    }
    return list;
  }

  @override
  void initState() {
    super.initState();

    GoalPickerSyncService.previewRevision.addListener(_onExternalPreviewChanged);
    widget.goalPicker.resolveReferences(availableGoals: _availableGoals());

    _treeOnRight =
        widget.prefs.getBool(PrefsKeys.treeOnRight) ?? Defaults.treeOnRight;
    _showGrid = widget.prefs.getBool(PrefsKeys.showGrid) ?? Defaults.showGrid;
    final savedDeg = widget.prefs.getInt(_viewRotationPrefKey) ?? 0;
    _viewQuarterTurns = ((savedDeg ~/ 90) % 4 + 4) % 4;

    double treeWeight = widget.prefs.getDouble(PrefsKeys.editorTreeWeight) ??
        Defaults.editorTreeWeight;
    _controller.areas = [
      Area(
        weight: _treeOnRight ? (1.0 - treeWeight) : treeWeight,
        minimalWeight: 0.2,
      ),
      Area(
        weight: _treeOnRight ? treeWeight : (1.0 - treeWeight),
        minimalWeight: 0.2,
      ),
    ];

    _startXController = TextEditingController(
      text: widget.goalPicker.startPose.x.toStringAsFixed(2),
    );
    _startYController = TextEditingController(
      text: widget.goalPicker.startPose.y.toStringAsFixed(2),
    );
    _startRotController = TextEditingController(
      text: widget.goalPicker.startPose.rotation.degrees.toStringAsFixed(1),
    );
  }

  @override
  void dispose() {
    GoalPickerSyncService.previewRevision
        .removeListener(_onExternalPreviewChanged);
    _startXController.dispose();
    _startYController.dispose();
    _startRotController.dispose();
    super.dispose();
  }

  void _onExternalPreviewChanged() {
    if (!mounted) return;
    widget.goalPicker.resolveReferences(availableGoals: _availableGoals());
    _syncStartPoseControllers();
    setState(() {});
  }

  void _notifyPickerChanged({bool saveToDisk = true}) {
    if (saveToDisk && widget.pickerKey != null) {
      GoalPickerSyncService.savePickerFile(
        widget.pickerKey!,
        picker: widget.goalPicker,
      );
    }
    widget.onGoalPickerChanged?.call();
  }

  double get _viewRotationRadians => _viewQuarterTurns * (pi / 2);

  int get _viewRotationDegrees => (_viewQuarterTurns * 90) % 360;

  void _cycleViewRotation() {
    setState(() {
      _viewQuarterTurns = (_viewQuarterTurns + 1) % 4;
      widget.prefs.setInt(_viewRotationPrefKey, _viewRotationDegrees);
    });
  }

  Offset _unrotateLocalOffset(Offset localPos, Size boxSize) {
    if (_viewQuarterTurns == 0) return localPos;

    final center = Offset(boxSize.width / 2, boxSize.height / 2);
    final translated = localPos - center;
    final inverseAngle = -_viewRotationRadians;
    final cosA = cos(inverseAngle);
    final sinA = sin(inverseAngle);

    final unrotated = Offset(
      translated.dx * cosA - translated.dy * sinA,
      translated.dx * sinA + translated.dy * cosA,
    );

    return unrotated + center;
  }

  void _toggleShowGrid() {
    setState(() {
      _showGrid = !_showGrid;
      widget.prefs.setBool(PrefsKeys.showGrid, _showGrid);
    });
  }

  void _syncStartPoseControllers() {
    _startXController.text = widget.goalPicker.startPose.x.toStringAsFixed(2);
    _startYController.text = widget.goalPicker.startPose.y.toStringAsFixed(2);
    _startRotController.text =
        widget.goalPicker.startPose.rotation.degrees.toStringAsFixed(1);
  }

  List<String> _snapshotGoalNames() => [
        for (final g in widget.goalPicker.goals)
          if (g.name.trim().isNotEmpty) g.name.trim(),
      ];

  Goal _findOrRegisterGoal(Goal candidate) {
    final key = candidate.name.trim();
    if (key.isNotEmpty) {
      final canonical = GoalPickerSyncService.getCanonicalGoal(key);
      if (canonical != null) {
        if (!widget.allGoals.any((g) => identical(g, canonical))) {
          widget.allGoals.add(canonical);
        }
        return canonical;
      }
      final existingIdx =
          widget.allGoals.indexWhere((g) => g.name.trim() == key);
      if (existingIdx != -1) {
        return widget.allGoals[existingIdx];
      }
    }
    if (!widget.allGoals.any((g) => identical(g, candidate))) {
      widget.allGoals.add(candidate);
    }
    return candidate;
  }

  void _recordGoalsChange(List<String> beforeNames, List<String> afterNames) {
    widget.undoStack.add(
      Change<List<String>>(
        beforeNames,
        () {
          widget.goalPicker.goals = GoalPicker.resolveGoals(
            afterNames,
            availableGoals: _availableGoals(),
          );
          _notifyPickerChanged();
          setState(() {});
        },
        (oldValue) {
          widget.goalPicker.goals = GoalPicker.resolveGoals(
            oldValue,
            availableGoals: _availableGoals(),
          );
          _notifyPickerChanged();
          setState(() {});
        },
      ),
    );
  }

  void _recordStartPoseChange(Pose2d before, Pose2d after) {
    widget.undoStack.add(
      Change<Pose2d>(
        before,
        () {
          widget.goalPicker.startPose = after;
          _syncStartPoseControllers();
          _notifyPickerChanged();
          setState(() {});
        },
        (oldValue) {
          widget.goalPicker.startPose = oldValue;
          _syncStartPoseControllers();
          _notifyPickerChanged();
          setState(() {});
        },
      ),
    );
  }

  Translation2d _startHeadingHandlePosition([double handleDistance = 0.75]) {
    final start = widget.goalPicker.startPose;
    return start.translation +
        Translation2d(
          handleDistance * cos(start.rotation.radians),
          handleDistance * sin(start.rotation.radians),
        );
  }

  bool _isNearStartPose(Translation2d pos, double radius) {
    return (widget.goalPicker.startPose.translation - pos).norm <= radius;
  }

  bool _isNearStartHeading(Translation2d pos, double radius) {
    return (_startHeadingHandlePosition() - pos).norm <= radius;
  }

  @override
  Widget build(BuildContext context) {
    widget.goalPicker.resolveReferences(availableGoals: _availableGoals());
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    final fieldViewer = Center(
      child: InteractiveViewer(
        maxScale: 10.0,
        panEnabled: !(_draggingStartPose || _draggingStartHeading),
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: AspectRatio(
            aspectRatio: widget.fieldImage.defaultSize.width /
                widget.fieldImage.defaultSize.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final boxSize =
                    Size(constraints.maxWidth, constraints.maxHeight);
                final scale =
                    constraints.maxWidth / widget.fieldImage.defaultSize.width;
                final anchorPx = PathPainterUtil.uiPointSizeToPixels(
                    32, scale, widget.fieldImage);
                final anchorR = PathPainterUtil.pixelsToMeters(
                    anchorPx, scale, widget.fieldImage);
                final headingPx = PathPainterUtil.uiPointSizeToPixels(
                    32, scale, widget.fieldImage);
                final headingR = PathPainterUtil.pixelsToMeters(
                    headingPx, scale, widget.fieldImage);

                return MouseRegion(
                  cursor: (_draggingStartPose || _draggingStartHeading)
                      ? SystemMouseCursors.grabbing
                      : ((_hoveringStartPose || _hoveringStartHeading)
                          ? SystemMouseCursors.grab
                          : SystemMouseCursors.basic),
                  onHover: (event) {
                    final unrotatedPos =
                        _unrotateLocalOffset(event.localPosition, boxSize);
                    final pos = PathPainterUtil.pixelOffsetToPoint(
                      unrotatedPos,
                      scale,
                      widget.fieldImage,
                    );
                    final nearHeading = _isNearStartHeading(pos, headingR);
                    final nearPose =
                        !nearHeading && _isNearStartPose(pos, anchorR);
                    if (nearHeading != _hoveringStartHeading ||
                        nearPose != _hoveringStartPose) {
                      setState(() {
                        _hoveringStartHeading = nearHeading;
                        _hoveringStartPose = nearPose;
                      });
                    }
                  },
                  onExit: (_) {
                    if (_hoveringStartPose || _hoveringStartHeading) {
                      setState(() {
                        _hoveringStartPose = false;
                        _hoveringStartHeading = false;
                      });
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (details) {
                      final unrotatedPos =
                          _unrotateLocalOffset(details.localPosition, boxSize);
                      final pos = PathPainterUtil.pixelOffsetToPoint(
                        unrotatedPos,
                        scale,
                        widget.fieldImage,
                      );
                      if (_isNearStartHeading(pos, headingR)) {
                        _startPoseDragSnapshot = widget.goalPicker.startPose;
                        setState(() => _draggingStartHeading = true);
                      } else if (_isNearStartPose(pos, anchorR)) {
                        _startPoseDragSnapshot = widget.goalPicker.startPose;
                        setState(() => _draggingStartPose = true);
                      }
                    },
                    onPanUpdate: (details) {
                      if (!_draggingStartPose && !_draggingStartHeading) {
                        return;
                      }
                      final unrotatedPos =
                          _unrotateLocalOffset(details.localPosition, boxSize);
                      final pos = PathPainterUtil.pixelOffsetToPoint(
                        unrotatedPos,
                        scale,
                        widget.fieldImage,
                      );
                      if (_draggingStartHeading) {
                        final start = widget.goalPicker.startPose.translation;
                        final angle = atan2(pos.y - start.y, pos.x - start.x);
                        setState(() {
                          widget.goalPicker.startPose =
                              Pose2d(start, Rotation2d(angle));
                          _syncStartPoseControllers();
                        });
                        _notifyPickerChanged(saveToDisk: false);
                      } else if (_draggingStartPose) {
                        setState(() {
                          widget.goalPicker.startPose = Pose2d(
                            pos,
                            widget.goalPicker.startPose.rotation,
                          );
                          _syncStartPoseControllers();
                        });
                        _notifyPickerChanged(saveToDisk: false);
                      }
                    },
                    onPanEnd: (_) {
                      if (_draggingStartPose || _draggingStartHeading) {
                        final before = _startPoseDragSnapshot;
                        final after = widget.goalPicker.startPose;
                        if (before != null && before != after) {
                          _recordStartPoseChange(before, after);
                        }
                        setState(() {
                          _draggingStartPose = false;
                          _draggingStartHeading = false;
                          _startPoseDragSnapshot = null;
                        });
                        _notifyPickerChanged();
                      }
                    },
                    child: Transform.rotate(
                      angle: _viewRotationRadians,
                      child: Stack(
                        children: [
                          Positioned.fill(
                              child: widget.fieldImage.getWidget()),
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _GoalPickerPainter(
                                colorScheme: colorScheme,
                                goalPicker: widget.goalPicker,
                                fieldImage: widget.fieldImage,
                                hideOtherGoalsOnHover: widget.prefs
                                        .getBool(PrefsKeys.hidePathsOnHover) ??
                                    Defaults.hidePathsOnHover,
                                hoveredGoalIndex: _hoveredGoalIndex,
                                highlightStartPose:
                                    _hoveringStartPose || _draggingStartPose,
                                highlightStartHeading:
                                    _hoveringStartHeading ||
                                        _draggingStartHeading,
                                prefs: widget.prefs,
                                showGrid: _showGrid,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    final treePanel = Card(
      margin: const EdgeInsets.all(0),
      elevation: 4.0,
      color: colorScheme.surface,
      surfaceTintColor: colorScheme.surfaceTint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: _treeOnRight ? const Radius.circular(12) : Radius.zero,
          topRight: _treeOnRight ? Radius.zero : const Radius.circular(12),
          bottomLeft: _treeOnRight ? const Radius.circular(12) : Radius.zero,
          bottomRight: _treeOnRight ? Radius.zero : const Radius.circular(12),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: _buildGoalPickerTree(context, colorScheme),
      ),
    );

    return Stack(
      children: [
        fieldViewer,
        if (_panelHidden)
          Positioned(
            top: 12,
            right: _treeOnRight ? 12 : null,
            left: _treeOnRight ? null : 12,
            child: FloatingActionButton.extended(
              heroTag: 'showGoalPickerPanel',
              onPressed: () => setState(() => _panelHidden = false),
              icon: const Icon(Icons.flag_rounded),
              label: const Text('Show GoalPicker'),
            ),
          )
        else
          MultiSplitViewTheme(
            data: MultiSplitViewThemeData(
              dividerPainter: DividerPainters.grooved1(
                color: colorScheme.surfaceContainerHighest,
                highlightedColor: colorScheme.primary,
              ),
            ),
            child: MultiSplitView(
              axis: Axis.horizontal,
              controller: _controller,
              onWeightChange: () {
                double? newWeight = _treeOnRight
                    ? _controller.areas[1].weight
                    : _controller.areas[0].weight;
                widget.prefs
                    .setDouble(PrefsKeys.editorTreeWeight, newWeight ?? 0.5);
              },
              children: [
                if (_treeOnRight) const IgnorePointer(child: SizedBox.expand()),
                treePanel,
                if (!_treeOnRight) const IgnorePointer(child: SizedBox.expand()),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildGoalPickerTree(BuildContext context, ColorScheme colorScheme) {
    final selectableGoals = _availableGoals();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.flag_rounded, color: colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'GoalPicker Configuration',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: _showGrid ? 'Hide Grid (0.5m)' : 'Show Grid (0.5m)',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.grid_4x4_rounded,
                color: _showGrid ? colorScheme.primary : null,
              ),
              onPressed: _toggleShowGrid,
            ),
            IconButton(
              tooltip: 'Rotate View ($_viewRotationDegrees°)',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.screen_rotation_rounded,
                color: _viewQuarterTurns != 0 ? colorScheme.primary : null,
              ),
              onPressed: _cycleViewRotation,
            ),
            IconButton(
              tooltip: 'Hide GoalPicker tab',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.visibility_off_rounded),
              onPressed: () => setState(() => _panelHidden = true),
            ),
            IconButton(
              tooltip: 'Move panel to other side',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _treeOnRight
                    ? Icons.align_horizontal_left_rounded
                    : Icons.align_horizontal_right_rounded,
              ),
              onPressed: () => setState(() {
                _treeOnRight = !_treeOnRight;
                widget.prefs.setBool(PrefsKeys.treeOnRight, _treeOnRight);
                _controller.areas = _controller.areas.reversed.toList();
              }),
            ),
          ],
        ),
        const Divider(),
        Card(
          elevation: 0,
          color: colorScheme.surfaceContainerHighest.withAlpha(80),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Start Pose (or drag on field)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 88,
                      child: TextField(
                        controller: _startXController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(
                          labelText: 'X (m)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (val) {
                          final x = double.tryParse(val);
                          if (x != null) {
                            final before = widget.goalPicker.startPose;
                            final after = Pose2d(
                              Translation2d(x, before.y),
                              before.rotation,
                            );
                            widget.goalPicker.startPose = after;
                            _recordStartPoseChange(before, after);
                            _notifyPickerChanged();
                            setState(() {});
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 88,
                      child: TextField(
                        controller: _startYController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(
                          labelText: 'Y (m)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (val) {
                          final y = double.tryParse(val);
                          if (y != null) {
                            final before = widget.goalPicker.startPose;
                            final after = Pose2d(
                              Translation2d(before.x, y),
                              before.rotation,
                            );
                            widget.goalPicker.startPose = after;
                            _recordStartPoseChange(before, after);
                            _notifyPickerChanged();
                            setState(() {});
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: 96,
                      child: TextField(
                        controller: _startRotController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true, signed: true),
                        decoration: const InputDecoration(
                          labelText: 'Heading (°)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (val) {
                          final deg = double.tryParse(val);
                          if (deg != null) {
                            final before = widget.goalPicker.startPose;
                            final after = Pose2d(
                              before.translation,
                              Rotation2d.fromDegrees(deg),
                            );
                            widget.goalPicker.startPose = after;
                            _recordStartPoseChange(before, after);
                            _notifyPickerChanged();
                            setState(() {});
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Goals (${widget.goalPicker.goals.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (selectableGoals.isNotEmpty)
              PopupMenuButton<Goal>(
                tooltip: 'Add existing goal',
                icon: const Icon(Icons.playlist_add_rounded),
                itemBuilder: (context) => [
                  for (final g in selectableGoals)
                    PopupMenuItem<Goal>(
                      value: g,
                      child: Text(g.name.isEmpty ? 'Unnamed Goal' : g.name),
                    ),
                ],
                onSelected: (selectedGoal) {
                  final before = _snapshotGoalNames();
                  final liveGoal = _findOrRegisterGoal(selectedGoal);
                  widget.goalPicker.goals.add(liveGoal);
                  _recordGoalsChange(before, _snapshotGoalNames());
                  _notifyPickerChanged();
                  setState(() {});
                },
              ),
            IconButton(
              tooltip: 'Add new goal',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_rounded),
              onPressed: () {
                final before = _snapshotGoalNames();
                final newGoal = _findOrRegisterGoal(
                  Goal(
                    name: 'Goal ${widget.goalPicker.goals.length + 1}',
                    waypoints: [
                      Waypoint(anchor: const Translation2d(0.0, 0.0)),
                    ],
                  ),
                );
                widget.onPromoteGoalToProject?.call(newGoal);
                widget.goalPicker.goals.add(newGoal);
                _recordGoalsChange(before, _snapshotGoalNames());
                _notifyPickerChanged();
                setState(() {});
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: widget.goalPicker.goals.isEmpty
              ? Center(
                  child: Text(
                    'No goals added yet.\nClick + to add a goal to this picker.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: widget.goalPicker.goals.length,
                  onReorder: (oldIndex, newIndex) {
                    final before = _snapshotGoalNames();
                    if (newIndex > oldIndex) newIndex -= 1;
                    final moved = widget.goalPicker.goals.removeAt(oldIndex);
                    widget.goalPicker.goals.insert(newIndex, moved);
                    _recordGoalsChange(before, _snapshotGoalNames());
                    _notifyPickerChanged();
                    setState(() {});
                  },
                  itemBuilder: (context, index) {
                    final goal = widget.goalPicker.goals[index];
                    final displayName = goal.name.isNotEmpty
                        ? goal.name
                        : 'Goal ${index + 1}';
                    final backupName = goal.backUpGoal.trim();

                    return MouseRegion(
                      key: ValueKey('goal_item_$index'),
                      onEnter: (_) => setState(() => _hoveredGoalIndex = index),
                      onExit: (_) {
                        if (_hoveredGoalIndex == index) {
                          setState(() => _hoveredGoalIndex = null);
                        }
                      },
                      child: Card(
                        elevation: 1,
                        margin: const EdgeInsets.only(bottom: 8),
                        color: _hoveredGoalIndex == index
                            ? colorScheme.primaryContainer.withAlpha(110)
                            : colorScheme.surfaceContainerHighest.withAlpha(70),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(Icons.drag_handle_rounded),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colorScheme.primary
                                                .withAlpha(28),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '${index + 1}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: colorScheme.primary,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 10,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${goal.waypoints.length} waypoint${goal.waypoints.length == 1 ? '' : 's'}'
                                      '${goal.command.isNotEmpty ? ' • Cmd: ${goal.command}' : ''}'
                                      '${backupName.isNotEmpty ? ' • Backup: $backupName' : ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Wrap(
                                spacing: 0,
                                runSpacing: 0,
                                children: [
                                  if (widget.onEditGoalPressed != null)
                                    IconButton(
                                      tooltip: 'Edit Goal Waypoints',
                                      visualDensity: VisualDensity.compact,
                                      style: IconButton.styleFrom(
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 26,
                                        minHeight: 26,
                                      ),
                                      icon: const Icon(Icons.edit_rounded,
                                          size: 16),
                                      onPressed: () =>
                                          widget.onEditGoalPressed!(goal),
                                    ),
                                  IconButton(
                                    tooltip: 'Duplicate Goal',
                                    visualDensity: VisualDensity.compact,
                                    style: IconButton.styleFrom(
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 26,
                                      minHeight: 26,
                                    ),
                                    icon:
                                        const Icon(Icons.copy_rounded, size: 16),
                                    onPressed: () {
                                      final before = _snapshotGoalNames();
                                      final copy = goal.clone();
                                      if (copy.name.isNotEmpty) {
                                        copy.name = 'Copy of ${copy.name}';
                                      }
                                      final liveCopy =
                                          _findOrRegisterGoal(copy);
                                      widget.onPromoteGoalToProject
                                          ?.call(liveCopy);
                                      widget.goalPicker.goals
                                          .insert(index + 1, liveCopy);
                                      _recordGoalsChange(
                                          before, _snapshotGoalNames());
                                      _notifyPickerChanged();
                                      setState(() {});
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Remove Goal',
                                    visualDensity: VisualDensity.compact,
                                    style: IconButton.styleFrom(
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 26,
                                      minHeight: 26,
                                    ),
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16),
                                    onPressed: () {
                                      final before = _snapshotGoalNames();
                                      widget.goalPicker.goals.removeAt(index);
                                      if (_hoveredGoalIndex == index) {
                                        _hoveredGoalIndex = null;
                                      }
                                      _recordGoalsChange(
                                          before, _snapshotGoalNames());
                                      _notifyPickerChanged();
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _GoalPickerPainter extends CustomPainter {
  final ColorScheme colorScheme;
  final GoalPicker goalPicker;
  final FieldImage fieldImage;
  final bool hideOtherGoalsOnHover;
  final int? hoveredGoalIndex;
  final bool highlightStartPose;
  final bool highlightStartHeading;
  final SharedPreferences prefs;
  final bool showGrid;

  late final RobotConfig robotConfig;
  final List<Feature> robotFeatures = [];

  _GoalPickerPainter({
    required this.colorScheme,
    required this.goalPicker,
    required this.fieldImage,
    required this.hideOtherGoalsOnHover,
    required this.hoveredGoalIndex,
    required this.highlightStartPose,
    required this.highlightStartHeading,
    required this.prefs,
    required this.showGrid,
  }) {
    robotConfig = RobotConfig.fromPrefs(prefs);
    for (String featureJson in prefs.getStringList(PrefsKeys.robotFeatures) ??
        Defaults.robotFeatures) {
      try {
        robotFeatures.add(Feature.fromJson(jsonDecode(featureJson))!);
      } catch (_) {}
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / fieldImage.defaultSize.width;

    if (showGrid) {
      final gridPaint = Paint()
        ..color = colorScheme.secondary.withAlpha(50)
        ..strokeWidth = 1;
      final gridSpacing =
          PathPainterUtil.metersToPixels(0.5, scale, fieldImage);

      if (gridSpacing > 0) {
        final originPx = PathPainterUtil.pointToPixelOffset(
          const Translation2d(0, 0),
          scale,
          fieldImage,
        );

        final firstX =
            originPx.dx - ((originPx.dx / gridSpacing).floor() * gridSpacing);
        for (double x = firstX; x <= size.width; x += gridSpacing) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
        }

        final firstY =
            originPx.dy - ((originPx.dy / gridSpacing).floor() * gridSpacing);
        for (double y = firstY; y <= size.height; y += gridSpacing) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
        }
      }
    }

    PathPainterUtil.paintRobotOutline(
      goalPicker.startPose,
      fieldImage,
      robotConfig.bumperSize,
      robotConfig.bumperOffset,
      scale,
      canvas,
      (highlightStartPose || highlightStartHeading)
          ? Colors.lightGreenAccent
          : Colors.green.withAlpha(180),
      colorScheme.surfaceContainer,
      robotFeatures,
    );

    final startOffset = PathPainterUtil.pointToPixelOffset(
      goalPicker.startPose.translation,
      scale,
      fieldImage,
    );

    final headingHandleWorld = goalPicker.startPose.translation +
        Translation2d(
          0.75 * cos(goalPicker.startPose.rotation.radians),
          0.75 * sin(goalPicker.startPose.rotation.radians),
        );
    final headingOffset = PathPainterUtil.pointToPixelOffset(
      headingHandleWorld,
      scale,
      fieldImage,
    );

    final handleLinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.green;
    canvas.drawLine(startOffset, headingOffset, handleLinePaint);

    final anchorRadius =
        PathPainterUtil.uiPointSizeToPixels(24, scale, fieldImage);
    final headingRadius =
        PathPainterUtil.uiPointSizeToPixels(18, scale, fieldImage);

    canvas.drawCircle(
      startOffset,
      anchorRadius,
      Paint()
        ..style = PaintingStyle.fill
        ..color = highlightStartPose ? Colors.lightGreenAccent : Colors.green,
    );
    canvas.drawCircle(
      startOffset,
      anchorRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colorScheme.surfaceContainer,
    );

    canvas.drawCircle(
      headingOffset,
      headingRadius,
      Paint()
        ..style = PaintingStyle.fill
        ..color =
            highlightStartHeading ? Colors.lightGreenAccent : Colors.green,
    );
    canvas.drawCircle(
      headingOffset,
      headingRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colorScheme.surfaceContainer,
    );

    final bool hidePoints =
        prefs.getBool(PrefsKeys.hidePointsAndTolerances) ??
            Defaults.hidePointsAndTolerances;

    final segments = buildGoalPreview(goalPicker.startPose, goalPicker.goals);
    for (int i = 0; i < segments.length; i++) {
      if (hideOtherGoalsOnHover &&
          hoveredGoalIndex != null &&
          hoveredGoalIndex != i) {
        continue;
      }

      final segment = segments[i];
      // A goal that holds its pose draws nothing.
      if (segment.kind == GoalPreviewKind.hold) continue;

      final isHovered = hoveredGoalIndex == i;
      final color = isHovered ? Colors.orange : colorScheme.secondary;

      final linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..color = color
        ..strokeWidth = isHovered ? 3.5 : 2.0;

      final first = PathPainterUtil.pointToPixelOffset(
          segment.points.first, scale, fieldImage);
      final path = Path()..moveTo(first.dx, first.dy);
      for (final point in segment.points.skip(1)) {
        final pt =
            PathPainterUtil.pointToPixelOffset(point, scale, fieldImage);
        path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, linePaint);

      PathPainterUtil.paintRobotOutline(
        segment.end,
        fieldImage,
        robotConfig.bumperSize,
        robotConfig.bumperOffset,
        scale,
        canvas,
        (isHovered ? Colors.orange : Colors.red).withAlpha(125),
        colorScheme.surfaceContainer,
        robotFeatures,
      );

      if (!hidePoints) {
        // The first point is where the goal starts, not one of its targets.
        final targets = segment.points.skip(1).toList();
        for (int wIdx = 0; wIdx < targets.length; wIdx++) {
          final wpOffset = PathPainterUtil.pointToPixelOffset(
              targets[wIdx], scale, fieldImage);
          final radius =
              PathPainterUtil.uiPointSizeToPixels(22, scale, fieldImage);

          final fillPaint = Paint()
            ..style = PaintingStyle.fill
            ..color = isHovered
                ? Colors.orange
                : (wIdx == targets.length - 1
                    ? Colors.red
                    : colorScheme.secondary);
          canvas.drawCircle(wpOffset, radius, fillPaint);

          final strokePaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colorScheme.surfaceContainer;
          canvas.drawCircle(wpOffset, radius, strokePaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GoalPickerPainter oldDelegate) => true;
}