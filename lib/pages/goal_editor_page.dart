import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/global_waypoints_service.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';
import 'package:pathplanner/services/stores_Service.dart';
import 'package:pathplanner/util/path_painter_util.dart';
import 'package:pathplanner/util/prefs.dart';
import 'package:pathplanner/util/wpimath/geometry.dart';
import 'package:pathplanner/widgets/conditional_widget.dart';
import 'package:pathplanner/widgets/custom_appbar.dart';
import 'package:pathplanner/widgets/editor/path_painter.dart';
import 'package:pathplanner/widgets/field_image.dart';
import 'package:pathplanner/widgets/keyboard_shortcuts.dart';
import 'package:pathplanner/widgets/renamable_title.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:undo/undo.dart';

class GoalEditorPage extends StatefulWidget {
  final SharedPreferences prefs;
  final Goal goal;
  final FieldImage fieldImage;
  final ValueChanged<String> onRenamed;
  final ChangeStack undoStack;
  final bool shortcuts;
  final VoidCallback? onGoalChanged;

  const GoalEditorPage({
    super.key,
    required this.prefs,
    required this.goal,
    required this.fieldImage,
    required this.onRenamed,
    required this.undoStack,
    this.shortcuts = true,
    this.onGoalChanged,
  });

  @override
  State<GoalEditorPage> createState() => _GoalEditorPageState();
}

class _GoalEditorPageState extends State<GoalEditorPage> {
  static const double _gridSpacingMeters = 0.5;
  static const double _arrowStepMeters = 0.05;
  static const double _toleranceStepMeters = 0.05;
  static const String _snapToGridPrefKey = 'snapToGrid';
  static const String _viewRotationPrefKey = 'fieldViewRotationDeg';

  final GlobalKey _fieldKey = GlobalKey();
  final FocusNode _canvasFocusNode = FocusNode();
  int? _selectedWaypoint;
  int? _hoveredWaypoint;
  int? _draggingWaypoint;
  int? _activePointerId;
  bool _sidebarHidden = false;
  late bool _showGrid;
  late bool _snapToGrid;
  late int _viewQuarterTurns;
  List<Waypoint>? _dragStartSnapshot;
  List<Waypoint>? _scrollStartSnapshot;
  Timer? _scrollUndoTimer;
  late String _lastKnownName;
  late final GlobalWaypointLiveListener _globalWaypointListener;
  bool _applyingExternalGlobalUpdate = false;

  @override
  void initState() {
    super.initState();
    _lastKnownName = widget.goal.name.trim();
    _showGrid = widget.prefs.getBool(PrefsKeys.showGrid) ?? Defaults.showGrid;
    _snapToGrid = widget.prefs.getBool(_snapToGridPrefKey) ?? false;
    final savedDeg = widget.prefs.getInt(_viewRotationPrefKey) ?? 0;
    _viewQuarterTurns = ((savedDeg ~/ 90) % 4 + 4) % 4;

    _globalWaypointListener = _handleGlobalWaypointLiveUpdate;
    GlobalWaypointsService.addLiveListener(_globalWaypointListener);
    GlobalWaypointsService.revision.addListener(_onGlobalRevisionChanged);
    _syncLinkedWaypointsFromService();
  }

  @override
  void dispose() {
    GlobalWaypointsService.removeLiveListener(_globalWaypointListener);
    GlobalWaypointsService.revision.removeListener(_onGlobalRevisionChanged);
    _canvasFocusNode.dispose();
    _scrollUndoTimer?.cancel();
    _flushScrollUndo();
    super.dispose();
  }

  void _onGlobalRevisionChanged() {
    if (!mounted || _applyingExternalGlobalUpdate) return;
    _applyingExternalGlobalUpdate = true;
    try {
      _syncLinkedWaypointsFromService();
      setState(() {});
    } finally {
      _applyingExternalGlobalUpdate = false;
    }
  }

  void _syncLinkedWaypointsFromService() {
    for (final wp in widget.goal.waypoints) {
      final entry = _findMatchingGlobalEntry(wp);
      if (entry != null) {
        _copyGlobalEntryIntoWaypoint(wp, entry);
      }
    }
  }

  GlobalWaypointEntry? _findMatchingGlobalEntry(Waypoint wp) {
    final name = wp.globalWaypointName?.trim();
    if (name == null || name.isEmpty) return null;
    return GlobalWaypointsService.getByName(name);
  }

  bool _copyGlobalEntryIntoWaypoint(
    Waypoint wp,
    GlobalWaypointEntry entry, {
    String? previousName,
  }) {
    final wpNameLower = wp.globalWaypointName?.trim().toLowerCase();
    final matchesName = wpNameLower != null &&
        wpNameLower.isNotEmpty &&
        (wpNameLower == entry.name.trim().toLowerCase() ||
            (previousName != null &&
                previousName.trim().isNotEmpty &&
                wpNameLower == previousName.trim().toLowerCase()));

    if (!matchesName) return false;

    final nameChanged = wp.globalWaypointName != entry.name;
    final anchorChanged = wp.anchor != entry.waypoint.anchor;
    final tolMChanged = wp.toleranceM != entry.waypoint.toleranceM;
    final tolDegChanged = wp.toleranceDeg != entry.waypoint.toleranceDeg;
    final headingChanged = wp.headingStratName != entry.waypoint.headingStratName;
    final controllerChanged =
        wp.controllerSettingName != entry.waypoint.controllerSettingName;
    final lockChanged = wp.isLocked != entry.waypoint.isLocked;

    wp.globalWaypointName = entry.name;
    wp.anchor = entry.waypoint.anchor;
    wp.toleranceM = entry.waypoint.toleranceM;
    wp.toleranceDeg = entry.waypoint.toleranceDeg;
    wp.headingStratName = entry.waypoint.headingStratName;
    wp.controllerSettingName = entry.waypoint.controllerSettingName;
    wp.isLocked = entry.waypoint.isLocked;

    return nameChanged ||
        anchorChanged ||
        tolMChanged ||
        tolDegChanged ||
        headingChanged ||
        controllerChanged ||
        lockChanged;
  }

  void _handleGlobalWaypointLiveUpdate(
    GlobalWaypointEntry entry, {
    String? previousName,
  }) {
    if (_applyingExternalGlobalUpdate) return;
    _applyingExternalGlobalUpdate = true;
    try {
      for (final wp in widget.goal.waypoints) {
        _copyGlobalEntryIntoWaypoint(wp, entry, previousName: previousName);
      }
      widget.onGoalChanged?.call();
      if (mounted) {
        setState(() {});
      }
    } finally {
      _applyingExternalGlobalUpdate = false;
    }
  }

  void _propagateWaypointIfGlobal(Waypoint wp) {
    final name = wp.globalWaypointName?.trim();
    if (name == null || name.isEmpty) return;
    final entry = GlobalWaypointsService.getByName(name);
    unawaited(
      GlobalWaypointsService.upsertAndPropagate(
        name: entry?.name ?? name,
        previousName: null,
        waypoint: wp,
      ),
    );
  }

  void _propagateAnyGlobalWaypointsInList(List<Waypoint> list) {
    for (final wp in list) {
      _propagateWaypointIfGlobal(wp);
    }
  }

  Future<void> _insertGlobalWaypoint(GlobalWaypointEntry entry) async {
    final before = _cloneWaypoints();
    final wp = entry.waypoint.clone();
    wp.globalWaypointName = entry.name;
    widget.goal.waypoints.add(wp);
    _selectedWaypoint = widget.goal.waypoints.length - 1;
    _recordUndo(before, _cloneWaypoints());
    _notifyChanged(propagateGlobal: false);
  }

  Future<void> _showInsertGlobalWaypointDialog() async {
    final globals = GlobalWaypointsService.allWaypoints;
    if (!mounted) return;
    if (globals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No global waypoints yet. Select a waypoint and tap "Make Global" to create one.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final chosen = await showDialog<GlobalWaypointEntry>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Insert Global Waypoint'),
        children: [
          for (final g in globals)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, g),
              child: Row(
                children: [
                  const Icon(Icons.public_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(g.name)),
                  Text(
                    '(${g.waypoint.anchor.x.toStringAsFixed(2)}, ${g.waypoint.anchor.y.toStringAsFixed(2)})',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    if (chosen != null) {
      await _insertGlobalWaypoint(chosen);
    }
  }

  Future<void> _saveWaypointAsGlobal(Waypoint w, int index) async {
    final existingEntry = _findMatchingGlobalEntry(w);
    final previousName = existingEntry?.name ?? w.globalWaypointName;
    final controller = TextEditingController(
      text: previousName ?? 'Global Waypoint ${index + 1}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          existingEntry != null
              ? 'Update Global Waypoint'
              : 'Save as Global Waypoint',
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Global Waypoint Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());

    if (name == null || name.isEmpty) return;

    final entry = await GlobalWaypointsService.upsertAndPropagate(
      name: name,
      previousName: previousName,
      waypoint: w,
    );
    w.globalWaypointName = entry.name;
    if (index >= 0 && index < widget.goal.waypoints.length) {
      widget.goal.waypoints[index].globalWaypointName = entry.name;
    }

    _notifyChanged(propagateGlobal: false);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _renameGlobalWaypoint(
    Waypoint w,
    GlobalWaypointEntry entry,
  ) async {
    final oldName = entry.name;
    final controller = TextEditingController(text: oldName);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename Global Waypoint'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'New Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());

    if (newName == null ||
        newName.isEmpty ||
        newName.toLowerCase() == oldName.toLowerCase()) {
      return;
    }

    final updated = await GlobalWaypointsService.upsertAndPropagate(
      name: newName,
      previousName: oldName,
      waypoint: w,
    );

    final oldLower = oldName.trim().toLowerCase();
    final newLower = updated.name.trim().toLowerCase();
    for (final item in widget.goal.waypoints) {
      final refLower = item.globalWaypointName?.trim().toLowerCase();
      if (refLower == oldLower || refLower == newLower) {
        item.globalWaypointName = updated.name;
      }
    }
    w.globalWaypointName = updated.name;

    _notifyChanged(propagateGlobal: false);
    if (mounted) {
      setState(() {});
    }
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

  double _snapValue(double value) {
    return (value / _gridSpacingMeters).round() * _gridSpacingMeters;
  }

  Translation2d _applyGridSnap(Translation2d point) {
    if (!_snapToGrid) return point;
    return Translation2d(
      _snapValue(point.x.toDouble()),
      _snapValue(point.y.toDouble()),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus != null &&
        primaryFocus != _canvasFocusNode &&
        primaryFocus.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }

    if (_selectedWaypoint == null ||
        _selectedWaypoint! < 0 ||
        _selectedWaypoint! >= widget.goal.waypoints.length) {
      return KeyEventResult.ignored;
    }

    double dx = 0;
    double dy = 0;
    final double step = _snapToGrid ? _gridSpacingMeters : _arrowStepMeters;

    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      dx = step;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      dx = -step;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      dy = -step;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      dy = step;
    } else {
      return KeyEventResult.ignored;
    }

    final waypoint = widget.goal.waypoints[_selectedWaypoint!];
    if (waypoint.isLocked) {
      return KeyEventResult.handled;
    }

    final before = _cloneWaypoints();
    final rawTarget = Translation2d(
      waypoint.anchor.x + dx,
      waypoint.anchor.y + dy,
    );
    final nextPos = _snapToGrid
        ? _applyGridSnap(rawTarget)
        : Translation2d(
            double.parse(rawTarget.x.toStringAsFixed(3)),
            double.parse(rawTarget.y.toStringAsFixed(3)),
          );

    if (nextPos == waypoint.anchor) {
      return KeyEventResult.handled;
    }

    waypoint.anchor = nextPos;
    _recordUndo(before, _cloneWaypoints());
    _notifyChanged(changedWaypoint: waypoint);
    return KeyEventResult.handled;
  }

  void _toggleShowGrid() {
    setState(() {
      _showGrid = !_showGrid;
      widget.prefs.setBool(PrefsKeys.showGrid, _showGrid);
    });
  }

  void _toggleSnapToGrid() {
    setState(() {
      _snapToGrid = !_snapToGrid;
      widget.prefs.setBool(_snapToGridPrefKey, _snapToGrid);
    });
  }

  void _flushScrollUndo() {
    if (_scrollStartSnapshot != null) {
      _recordUndo(_scrollStartSnapshot!, _cloneWaypoints());
      _scrollStartSnapshot = null;
    }
  }

  double? _currentFieldScale() {
    final renderBox =
        _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return null;
    return renderBox.size.width / widget.fieldImage.defaultSize.width;
  }

  Translation2d? _globalToField(Offset globalPos) {
    final renderBox =
        _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return null;
    final rawLocalPos = renderBox.globalToLocal(globalPos);
    final localPos = _unrotateLocalOffset(rawLocalPos, renderBox.size);
    final scale = renderBox.size.width / widget.fieldImage.defaultSize.width;
    return _offsetToField(localPos, scale);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;

    final int? targetIndex =
        (_selectedWaypoint != null &&
                _selectedWaypoint! >= 0 &&
                _selectedWaypoint! < widget.goal.waypoints.length)
            ? _selectedWaypoint
            : _hoveredWaypoint;

    if (targetIndex == null ||
        targetIndex < 0 ||
        targetIndex >= widget.goal.waypoints.length) {
      return;
    }

    final waypoint = widget.goal.waypoints[targetIndex];
    if (waypoint.isLocked) return;

    final double direction = event.scrollDelta.dy < 0 ? 1.0 : -1.0;
    final double nextTolerance =
        max(0.0, waypoint.toleranceM + direction * _toleranceStepMeters);
    final double roundedTolerance =
        double.parse(nextTolerance.toStringAsFixed(2));

    if (roundedTolerance == waypoint.toleranceM) return;

    _scrollStartSnapshot ??= _cloneWaypoints();
    waypoint.toleranceM = roundedTolerance;
    _notifyChanged(changedWaypoint: waypoint);

    _scrollUndoTimer?.cancel();
    _scrollUndoTimer = Timer(const Duration(milliseconds: 250), _flushScrollUndo);
  }

  Future<void> _handleGoalRenamed(String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    final prev =
        _lastKnownName.isNotEmpty ? _lastKnownName : widget.goal.name.trim();
    if (clean.toLowerCase() != prev.toLowerCase() &&
        GoalPickerSyncService.isDuplicateGoalName(clean,
            currentGoal: widget.goal)) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('A goal named "$clean" already exists')),
        );
      }
      return;
    }
    widget.goal.name = clean;
    _lastKnownName = clean;
    if (mounted) {
      setState(() {});
    }
    await GoalPickerSyncService.syncGoalAcrossPickersAndSave(
      updatedGoal: widget.goal,
      previousName: prev,
    );
    widget.onGoalChanged?.call();
    widget.onRenamed(clean);
  }

  void _notifyChanged({
    String? previousName,
    Waypoint? changedWaypoint,
    bool propagateGlobal = true,
  }) {
    if (propagateGlobal && !_applyingExternalGlobalUpdate) {
      if (changedWaypoint != null) {
        _propagateWaypointIfGlobal(changedWaypoint);
      } else {
        _propagateAnyGlobalWaypointsInList(widget.goal.waypoints);
      }
    }
    final prev = (previousName ?? _lastKnownName).trim();
    final current = widget.goal.name.trim();
    _lastKnownName = current;
    unawaited(
      GoalPickerSyncService.syncGoalAcrossPickersAndSave(
        updatedGoal: widget.goal,
        previousName: prev,
      ),
    );
    widget.onGoalChanged?.call();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshStores() async {
    final ok = await StoresService.refreshFromSettingsJson(
      prefs: widget.prefs,
    );
    if (!mounted) return;
    if (ok) {
      _notifyChanged(propagateGlobal: false);
    } else {
      setState(() {});
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Refreshed stores from settings.json'
              : 'Could not reload settings.json',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  List<Waypoint> _cloneWaypoints() =>
      [for (final w in widget.goal.waypoints) w.clone()];

  void _moveWaypoint(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= widget.goal.waypoints.length ||
        newIndex < 0 ||
        newIndex > widget.goal.waypoints.length ||
        oldIndex == newIndex) {
      return;
    }

    // ReorderableListView reports the insertion position before
    // accounting for the item being removed.
    if (oldIndex < newIndex) {
      newIndex--;
    }

    if (oldIndex == newIndex) return;

    final before = _cloneWaypoints();
    final item = widget.goal.waypoints.removeAt(oldIndex);
    widget.goal.waypoints.insert(newIndex, item);

    if (_selectedWaypoint == oldIndex) {
      _selectedWaypoint = newIndex;
    } else if (_selectedWaypoint != null) {
      if (oldIndex < _selectedWaypoint! && newIndex >= _selectedWaypoint!) {
        _selectedWaypoint = _selectedWaypoint! - 1;
      } else if (oldIndex > _selectedWaypoint! &&
          newIndex <= _selectedWaypoint!) {
        _selectedWaypoint = _selectedWaypoint! + 1;
      }
    }

    _recordUndo(before, _cloneWaypoints());
    _notifyChanged(propagateGlobal: false);
  }

  void _recordUndo(List<Waypoint> before, List<Waypoint> after) {
    widget.undoStack.add(
      Change<List<Waypoint>>(
        before,
        () {
          widget.goal.waypoints = [for (final w in after) w.clone()];
          _clampSelection();
          // Undo/redo can restore linked waypoint data, so sync the restored
          // state back to the global waypoint service as well.
          _notifyChanged();
        },
        (oldValue) {
          widget.goal.waypoints = [for (final w in oldValue) w.clone()];
          _clampSelection();
          // Undo/redo can restore linked waypoint data, so sync the restored
          // state back to the global waypoint service as well.
          _notifyChanged();
        },
      ),
    );
  }

  void _clampSelection() {
    if (_selectedWaypoint != null &&
        _selectedWaypoint! >= widget.goal.waypoints.length) {
      _selectedWaypoint = widget.goal.waypoints.isEmpty
          ? null
          : widget.goal.waypoints.length - 1;
    }
  }

  Translation2d _offsetToField(Offset localPos, double scale) {
    return PathPainterUtil.pixelOffsetToPoint(
        localPos, scale, widget.fieldImage);
  }

  double _anchorRadiusMeters(double scale) {
    final px =
        PathPainterUtil.uiPointSizeToPixels(25, scale, widget.fieldImage);
    return PathPainterUtil.pixelsToMeters(px, scale, widget.fieldImage);
  }

  bool _isNearAnchor(Waypoint w, Translation2d pos, double radius) {
    return (w.anchor - pos).norm <= radius;
  }

  Widget _buildSelectedWaypointCard(
    Waypoint w,
    int index,
    ColorScheme colorScheme,
  ) {
    final controllers =
        ControllerSettingsStore.settings.map((e) => e.name).toList();
    final headingStrats =
        HeadingStratsStore.headingStrats.map((e) => e.name).toList();
    final linkedGlobal = _findMatchingGlobalEntry(w);
    final displayGlobalName = linkedGlobal?.name ??
        ((w.globalWaypointName?.trim().isNotEmpty ?? false)
            ? w.globalWaypointName!.trim()
            : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                displayGlobalName != null
                    ? 'Waypoint ${index + 1} • $displayGlobalName'
                    : 'Waypoint ${index + 1}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (linkedGlobal == null && displayGlobalName == null)
              TextButton.icon(
                onPressed: () => _saveWaypointAsGlobal(w, index),
                icon: const Icon(Icons.public_rounded, size: 16),
                label: const Text('Make Global'),
              ),
            IconButton(
              tooltip: w.isLocked ? 'Unlock Waypoint' : 'Lock Waypoint',
              icon: Icon(
                  w.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded),
              onPressed: () {
                final before = _cloneWaypoints();
                w.isLocked = !w.isLocked;
                _recordUndo(before, _cloneWaypoints());
                _notifyChanged(changedWaypoint: w);
              },
            ),
          ],
        ),
        if (displayGlobalName != null) ...[
          Row(
            children: [
              Icon(Icons.link_rounded, size: 16, color: colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Auto-syncs: $displayGlobalName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              IconButton(
                tooltip: 'Rename Global Waypoint',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_rounded, size: 16),
                onPressed: () => _renameGlobalWaypoint(
                  w,
                  linkedGlobal ??
                      GlobalWaypointEntry(
                        name: displayGlobalName,
                        waypoint: w,
                      ),
                ),
              ),
              TextButton(
                onPressed: () {
                  final before = _cloneWaypoints();
                  w.globalWaypointName = null;
                  _recordUndo(before, _cloneWaypoints());
                  _notifyChanged(propagateGlobal: false);
                },
                child: const Text('Unlink'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('wp_${index}_x_${w.anchor.x}'),
                initialValue: w.anchor.x.toStringAsFixed(2),
                enabled: !w.isLocked,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true),
                decoration: const InputDecoration(
                  labelText: 'X (m)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onFieldSubmitted: (val) {
                  final parsed = double.tryParse(val);
                  if (parsed != null) {
                    final before = _cloneWaypoints();
                    w.anchor = Translation2d(parsed, w.anchor.y);
                    _recordUndo(before, _cloneWaypoints());
                    _notifyChanged(changedWaypoint: w);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                key: ValueKey('wp_${index}_y_${w.anchor.y}'),
                initialValue: w.anchor.y.toStringAsFixed(2),
                enabled: !w.isLocked,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true),
                decoration: const InputDecoration(
                  labelText: 'Y (m)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onFieldSubmitted: (val) {
                  final parsed = double.tryParse(val);
                  if (parsed != null) {
                    final before = _cloneWaypoints();
                    w.anchor = Translation2d(w.anchor.x, parsed);
                    _recordUndo(before, _cloneWaypoints());
                    _notifyChanged(changedWaypoint: w);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('wp_${index}_tolM_${w.toleranceM}'),
                initialValue: w.toleranceM.toString(),
                enabled: !w.isLocked,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: false),
                decoration: const InputDecoration(
                  labelText: 'Tolerance (m)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onFieldSubmitted: (val) {
                  final parsed = double.tryParse(val);
                  if (parsed != null && parsed >= 0) {
                    final before = _cloneWaypoints();
                    w.toleranceM = parsed;
                    _recordUndo(before, _cloneWaypoints());
                    _notifyChanged(changedWaypoint: w);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                key: ValueKey('wp_${index}_tolDeg_${w.toleranceDeg}'),
                initialValue: w.toleranceDeg.toString(),
                enabled: !w.isLocked,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: false),
                decoration: const InputDecoration(
                  labelText: 'Tolerance (°)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onFieldSubmitted: (val) {
                  final parsed = double.tryParse(val);
                  if (parsed != null && parsed >= 0) {
                    final before = _cloneWaypoints();
                    w.toleranceDeg = parsed;
                    _recordUndo(before, _cloneWaypoints());
                    _notifyChanged(changedWaypoint: w);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          value: controllers.contains(w.controllerSettingName)
              ? w.controllerSettingName
              : null,
          decoration: const InputDecoration(
            labelText: 'Controller Settings',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('None')),
            for (final name in controllers)
              DropdownMenuItem<String?>(value: name, child: Text(name)),
          ],
          onChanged: w.isLocked
              ? null
              : (val) {
                  final before = _cloneWaypoints();
                  w.controllerSettingName = val;
                  _recordUndo(before, _cloneWaypoints());
                  _notifyChanged(changedWaypoint: w);
                },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          value: headingStrats.contains(w.headingStratName)
              ? w.headingStratName
              : null,
          decoration: const InputDecoration(
            labelText: 'Heading Strategy',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('None')),
            for (final name in headingStrats)
              DropdownMenuItem<String?>(value: name, child: Text(name)),
          ],
          onChanged: w.isLocked
              ? null
              : (val) {
                  final before = _cloneWaypoints();
                  w.headingStratName = val;
                  _recordUndo(before, _cloneWaypoints());
                  _notifyChanged(changedWaypoint: w);
                },
        ),
      ],
    );
  }

  void _goalSettingChanged(VoidCallback change) {
    setState(change);
    _notifyChanged(propagateGlobal: false);
  }

  Widget _buildSectionHeader(String title, {String? subtitle}) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleSmall),
          if (subtitle != null)
            Text(
              subtitle,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  /// A number field for a goal-level setting. Each valid edit is applied
  /// right away, so leaving the field without pressing Enter keeps the value.
  Widget _buildGoalNumberField({
    required String keyName,
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
    bool allowNegative = false,
  }) {
    return TextFormField(
      key: ValueKey('goal_${keyName}_field'),
      initialValue: value.toString(),
      keyboardType:
          TextInputType.numberWithOptions(decimal: true, signed: allowNegative),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (val) {
        final parsed = double.tryParse(val?.trim() ?? '');
        if (parsed == null || !parsed.isFinite) return 'Enter a number';
        if (!allowNegative && parsed < 0) return 'Must be ≥ 0';
        return null;
      },
      onChanged: (val) {
        final parsed = double.tryParse(val.trim());
        if (parsed == null || !parsed.isFinite) return;
        if (!allowNegative && parsed < 0) return;
        if (parsed == value) return;
        onChanged(parsed);
      },
    );
  }

  List<Widget> _buildGoalOptions() {
    final goal = widget.goal;
    final controllers =
        ControllerSettingsStore.settings.map((e) => e.name).toList();
    return [
      _buildStoreDropdown(
        label: 'Command',
        noneLabel: 'No Command',
        currentValue: goal.command,
        options: CommandsStore.commands,
        onChanged: (val) => _goalSettingChanged(() => goal.command = val ?? ''),
      ),
      const SizedBox(height: 8),
      _buildStoreDropdown(
        label: 'After Goal Command',
        noneLabel: 'No After Goal Command',
        currentValue: goal.afterGoalCommand,
        options: CommandsStore.commands,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.afterGoalCommand = val ?? ''),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Transparent🧛'),
        subtitle: const Text('Never mirrored when the auto is mirrored'),
        value: goal.transparent,
        onChanged: (val) => _goalSettingChanged(() => goal.transparent = val),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Distance Mode📏'),
        subtitle: const Text('Drive an offset from where the goal starts'),
        value: goal.withDistanceMode,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.withDistanceMode = val),
      ),
      if (goal.withDistanceMode) ...[
        if (goal.waypoints.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'This goal has waypoints, so the robot drives them and ignores '
              'distance mode. Remove the waypoints to use distance mode.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: _buildGoalNumberField(
                keyName: 'distanceX',
                label: 'X (m)',
                value: goal.distanceX,
                allowNegative: true,
                onChanged: (v) => _goalSettingChanged(() => goal.distanceX = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildGoalNumberField(
                keyName: 'distanceY',
                label: 'Y (m)',
                value: goal.distanceY,
                allowNegative: true,
                onChanged: (v) => _goalSettingChanged(() => goal.distanceY = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildGoalNumberField(
                keyName: 'distanceRot',
                label: 'Rot (°)',
                value: goal.distanceRotDeg,
                allowNegative: true,
                onChanged: (v) =>
                    _goalSettingChanged(() => goal.distanceRotDeg = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _buildGoalNumberField(
                keyName: 'distanceTolM',
                label: 'Tolerance (m)',
                value: goal.distanceToleranceM,
                onChanged: (v) =>
                    _goalSettingChanged(() => goal.distanceToleranceM = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildGoalNumberField(
                keyName: 'distanceTolDeg',
                label: 'Tolerance (°)',
                value: goal.distanceToleranceDeg,
                onChanged: (v) =>
                    _goalSettingChanged(() => goal.distanceToleranceDeg = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildStoreDropdown(
          label: 'Distance Controller Settings',
          noneLabel: 'Default',
          currentValue: goal.distanceControllerSettingName,
          options: controllers,
          onChanged: (val) => _goalSettingChanged(
              () => goal.distanceControllerSettingName = val ?? ''),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  List<Widget> _buildCompletionConditions() {
    final goal = widget.goal;
    final triggerNames = TriggersStore.triggers.map((t) => t.name).toList();
    return [
      _buildSectionHeader(
        'Completion Conditions',
        subtitle: 'The goal ends as soon as any enabled condition is met.',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Command-Based Goal🎮'),
        subtitle: const Text('Ends when the command ends'),
        value: goal.commandBasedGoal,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.commandBasedGoal = val),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Finish When Drive Finishes🏁'),
        value: goal.finishWhenDriveFinishes,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.finishWhenDriveFinishes = val),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('With Success Condition✅'),
        value: goal.withSuccessCondition,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.withSuccessCondition = val),
      ),
      if (goal.withSuccessCondition) ...[
        _buildStoreDropdown(
          label: 'Success Condition',
          noneLabel: 'No Trigger',
          currentValue: goal.successCondition,
          options: triggerNames,
          onChanged: (val) =>
              _goalSettingChanged(() => goal.successCondition = val ?? ''),
        ),
        const SizedBox(height: 8),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Success After Time⏱️'),
        value: goal.withTimerSuccessCondition,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.withTimerSuccessCondition = val),
      ),
      if (goal.withTimerSuccessCondition) ...[
        _buildGoalNumberField(
          keyName: 'timerSuccess',
          label: 'Succeed after (s)',
          value: goal.timerSuccessSeconds,
          onChanged: (v) =>
              _goalSettingChanged(() => goal.timerSuccessSeconds = v),
        ),
        const SizedBox(height: 8),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('With Failure Condition❌'),
        value: goal.withFailiureCondition,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.withFailiureCondition = val),
      ),
      if (goal.withFailiureCondition) ...[
        _buildStoreDropdown(
          label: 'Failure Condition',
          noneLabel: 'No Trigger',
          currentValue: goal.failiureCondition,
          options: triggerNames,
          onChanged: (val) =>
              _goalSettingChanged(() => goal.failiureCondition = val ?? ''),
        ),
        const SizedBox(height: 8),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Fail After Time⌛'),
        value: goal.withTimerFailureCondition,
        onChanged: (val) =>
            _goalSettingChanged(() => goal.withTimerFailureCondition = val),
      ),
      if (goal.withTimerFailureCondition) ...[
        _buildGoalNumberField(
          keyName: 'timerFailure',
          label: 'Fail after (s)',
          value: goal.timerFailureSeconds,
          onChanged: (v) =>
              _goalSettingChanged(() => goal.timerFailureSeconds = v),
        ),
        const SizedBox(height: 8),
      ],
      if (goal.hasAnyFailureCondition)
        _buildStoreDropdown(
          label: 'Backup Goal',
          noneLabel: 'No Backup Goal',
          currentValue: goal.backUpGoal,
          options: NamedGoalsStore.namedGoals
              .map((g) => g.name)
              .where((name) => name != goal.name.trim())
              .toList(),
          onChanged: (val) =>
              _goalSettingChanged(() => goal.backUpGoal = val ?? ''),
        ),
    ];
  }

  Widget _buildStoreDropdown({
    required String label,
    required String noneLabel,
    required String currentValue,
    required List<String> options,
    required ValueChanged<String?> onChanged,
  }) {
    final normalizedOptions = <String>[
      for (final opt in options)
        if (opt.trim().isNotEmpty) opt.trim(),
    ];
    if (currentValue.trim().isNotEmpty &&
        !normalizedOptions.contains(currentValue.trim())) {
      normalizedOptions.insert(0, currentValue.trim());
    }

    return DropdownButtonFormField<String>(
      value: currentValue.trim().isEmpty ? null : currentValue.trim(),
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        DropdownMenuItem<String>(
          value: null,
          child: Text(noneLabel),
        ),
        for (final opt in normalizedOptions)
          DropdownMenuItem<String>(
            value: opt,
            child: Text(opt, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }

  Widget _buildWaypointListTile(int index, ColorScheme colorScheme) {
    final w = widget.goal.waypoints[index];
    final isSelected = _selectedWaypoint == index;
    final linkedGlobal = _findMatchingGlobalEntry(w);
    final displayGlobalName = linkedGlobal?.name ??
        ((w.globalWaypointName?.trim().isNotEmpty ?? false)
            ? w.globalWaypointName!.trim()
            : null);

    return Card(
      key: ObjectKey(w),
      elevation: 0,
      color: isSelected
          ? colorScheme.primaryContainer.withAlpha(120)
          : colorScheme.surfaceContainerHighest.withAlpha(80),
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        selected: isSelected,
        onTap: () {
          _canvasFocusNode.requestFocus();
          setState(() => _selectedWaypoint = index);
        },
        title: Text(
          displayGlobalName != null
              ? '#${index + 1} [$displayGlobalName] (${w.anchor.x.toStringAsFixed(2)}, ${w.anchor.y.toStringAsFixed(2)})'
              : '#${index + 1}  (${w.anchor.x.toStringAsFixed(2)}, ${w.anchor.y.toStringAsFixed(2)})',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.drag_handle_rounded, size: 22),
              ),
            ),
            IconButton(
              tooltip: 'Delete Waypoint',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              onPressed: () {
                final before = _cloneWaypoints();
                widget.goal.waypoints.removeAt(index);

                if (_selectedWaypoint == index) {
                  _selectedWaypoint = null;
                } else if (_selectedWaypoint != null &&
                    _selectedWaypoint! > index) {
                  _selectedWaypoint = _selectedWaypoint! - 1;
                }

                _recordUndo(before, _cloneWaypoints());
                _notifyChanged(propagateGlobal: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaypointsSection(ColorScheme colorScheme) {
    return ValueListenableBuilder<int>(
      valueListenable: GlobalWaypointsService.revision,
      builder: (context, rev, _) {
        return Column(
          key: ValueKey('global_waypoints_rev_$rev'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedWaypoint != null &&
                _selectedWaypoint! < widget.goal.waypoints.length) ...[
              _buildSelectedWaypointCard(
                widget.goal.waypoints[_selectedWaypoint!],
                _selectedWaypoint!,
                colorScheme,
              ),
              const Divider(height: 24),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Waypoints (${widget.goal.waypoints.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _showInsertGlobalWaypointDialog,
                  icon: const Icon(Icons.public_rounded, size: 18),
                  label: const Text('Insert Global'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: widget.goal.waypoints.length,
              onReorder: _moveWaypoint,
              itemBuilder: (context, index) {
                return _buildWaypointListTile(index, colorScheme);
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final editorBody = Focus(
      focusNode: _canvasFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerSignal: _handlePointerSignal,
              onPointerDown: (event) {
                if (!_canvasFocusNode.hasFocus) {
                  _canvasFocusNode.requestFocus();
                }
                if (event.buttons != kPrimaryMouseButton) return;
                final scale = _currentFieldScale();
                final pos = _globalToField(event.position);
                if (scale == null || pos == null) return;
                final anchorR = _anchorRadiusMeters(scale);

                for (int i = widget.goal.waypoints.length - 1; i >= 0; i--) {
                  final w = widget.goal.waypoints[i];
                  if (w.isLocked) continue;
                  if (_isNearAnchor(w, pos, anchorR)) {
                    _dragStartSnapshot = _cloneWaypoints();
                    _draggingWaypoint = i;
                    _activePointerId = event.pointer;
                    setState(() => _selectedWaypoint = i);
                    return;
                  }
                }
              },
              onPointerMove: (event) {
                if (_draggingWaypoint == null ||
                    event.pointer != _activePointerId) {
                  return;
                }
                final pos = _globalToField(event.position);
                if (pos == null ||
                    _draggingWaypoint! < 0 ||
                    _draggingWaypoint! >= widget.goal.waypoints.length) {
                  return;
                }
                final w = widget.goal.waypoints[_draggingWaypoint!];
                if (w.isLocked) return;
                final snapped = _applyGridSnap(pos);
                w.anchor = Translation2d(snapped.x, snapped.y);
                _notifyChanged(changedWaypoint: w);
              },
              onPointerUp: (event) {
                if (event.pointer != _activePointerId) return;
                if (_draggingWaypoint != null) {
                  final draggedWp = (_draggingWaypoint! >= 0 &&
                          _draggingWaypoint! < widget.goal.waypoints.length)
                      ? widget.goal.waypoints[_draggingWaypoint!]
                      : null;
                  if (_dragStartSnapshot != null) {
                    _recordUndo(_dragStartSnapshot!, _cloneWaypoints());
                  }
                  _draggingWaypoint = null;
                  _activePointerId = null;
                  _dragStartSnapshot = null;
                  _notifyChanged(changedWaypoint: draggedWp);
                }
              },
              onPointerCancel: (event) {
                if (event.pointer != _activePointerId) return;
                _draggingWaypoint = null;
                _activePointerId = null;
                _dragStartSnapshot = null;
                setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.touch_app_rounded,
                            size: 18, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Click to place • Arrows to nudge • Scroll for tolerance • Right-click to delete',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          label: const Text('Grid (0.5m)'),
                          selected: _showGrid,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _toggleShowGrid(),
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          label: const Text('Snap to Grid'),
                          selected: _snapToGrid,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _toggleSnapToGrid(),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Rotate View ($_viewRotationDegrees°)',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.screen_rotation_rounded,
                            color: _viewQuarterTurns != 0
                                ? colorScheme.primary
                                : null,
                          ),
                          onPressed: _cycleViewRotation,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          key: _fieldKey,
                          aspectRatio: widget.fieldImage.defaultSize.width /
                              widget.fieldImage.defaultSize.height,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final boxSize = Size(
                                  constraints.maxWidth, constraints.maxHeight);
                              final scale = constraints.maxWidth /
                                  widget.fieldImage.defaultSize.width;
                              final anchorR = _anchorRadiusMeters(scale);

                              return MouseRegion(
                                onHover: (event) {
                                  final unrotatedPos = _unrotateLocalOffset(
                                      event.localPosition, boxSize);
                                  final pos =
                                      _offsetToField(unrotatedPos, scale);
                                  int? found;
                                  for (int i =
                                          widget.goal.waypoints.length - 1;
                                      i >= 0;
                                      i--) {
                                    final w = widget.goal.waypoints[i];
                                    if (_isNearAnchor(w, pos, anchorR)) {
                                      found = i;
                                      break;
                                    }
                                  }
                                  if (found != _hoveredWaypoint) {
                                    setState(() => _hoveredWaypoint = found);
                                  }
                                },
                                onExit: (_) {
                                  if (_hoveredWaypoint != null) {
                                    setState(() => _hoveredWaypoint = null);
                                  }
                                },
                                child: GestureDetector(
                                  onTapUp: (details) {
                                    final unrotatedPos = _unrotateLocalOffset(
                                        details.localPosition, boxSize);
                                    final pos =
                                        _offsetToField(unrotatedPos, scale);

                                    for (int i =
                                            widget.goal.waypoints.length - 1;
                                        i >= 0;
                                        i--) {
                                      final w = widget.goal.waypoints[i];
                                      if (_isNearAnchor(w, pos, anchorR)) {
                                        setState(() => _selectedWaypoint = i);
                                        return;
                                      }
                                    }

                                    final snapped = _applyGridSnap(pos);
                                    final before = _cloneWaypoints();
                                    widget.goal.waypoints
                                        .add(Waypoint(anchor: snapped));
                                    _selectedWaypoint =
                                        widget.goal.waypoints.length - 1;
                                    _recordUndo(before, _cloneWaypoints());
                                    _notifyChanged(propagateGlobal: false);
                                  },
                                  onSecondaryTapUp: (details) {
                                    final unrotatedPos = _unrotateLocalOffset(
                                        details.localPosition, boxSize);
                                    final pos =
                                        _offsetToField(unrotatedPos, scale);
                                    for (int i =
                                            widget.goal.waypoints.length - 1;
                                        i >= 0;
                                        i--) {
                                      if (_isNearAnchor(
                                          widget.goal.waypoints[i],
                                          pos,
                                          anchorR)) {
                                        final before = _cloneWaypoints();
                                        widget.goal.waypoints.removeAt(i);
                                        if (_selectedWaypoint == i) {
                                          _selectedWaypoint = null;
                                        } else if (_selectedWaypoint != null &&
                                            _selectedWaypoint! > i) {
                                          _selectedWaypoint =
                                              _selectedWaypoint! - 1;
                                        }
                                        _recordUndo(before, _cloneWaypoints());
                                        _notifyChanged(propagateGlobal: false);
                                        return;
                                      }
                                    }
                                  },
                                  child: Transform.rotate(
                                    angle: _viewRotationRadians,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            child:
                                                widget.fieldImage.getWidget(),
                                          ),
                                        ),
                                        Positioned.fill(
                                          child: CustomPaint(
                                            painter: PathPainter(
                                              colorScheme: colorScheme,
                                              waypoints: widget.goal.waypoints,
                                              fieldImage: widget.fieldImage,
                                              hoveredWaypoint: _hoveredWaypoint,
                                              selectedWaypoint:
                                                  _selectedWaypoint,
                                              prefs: widget.prefs,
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
                  ],
                ),
              ),
            ),
          ),
          if (!_sidebarHidden)
            SizedBox(
              width: 340,
              child: Card(
                margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                elevation: 1,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      children: [
                        Text(
                          'Goal Settings',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Hide Goal tab',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.visibility_off_rounded),
                          onPressed: () =>
                              setState(() => _sidebarHidden = true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ..._buildGoalOptions(),
                    const Divider(height: 24),
                    ..._buildCompletionConditions(),
                    const Divider(height: 24),
                    _buildWaypointsSection(colorScheme),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

    return Scaffold(
      appBar: CustomAppBar(
        titleWidget: Row(
          children: [
            Expanded(
              child: RenamableTitle(
                title: widget.goal.name,
                textStyle: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  color: colorScheme.onSurface,
                ),
                onRename: _handleGoalRenamed,
              ),
            ),
            if (_sidebarHidden)
              IconButton(
                tooltip: 'Show Goal tab',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => setState(() => _sidebarHidden = false),
              ),
            IconButton(
              tooltip: 'Refresh stores from settings.json',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _refreshStores,
            ),
          ],
        ),
        leading: BackButton(
          onPressed: () {
            _flushScrollUndo();
            widget.undoStack.clearHistory();
            Navigator.of(context).pop();
          },
        ),
      ),
      body: ConditionalWidget(
        condition: widget.shortcuts,
        trueChild: KeyBoardShortcuts(
          keysToPress: shortCut(BasicShortCuts.undo),
          onKeysPressed: widget.undoStack.undo,
          child: KeyBoardShortcuts(
            keysToPress: shortCut(BasicShortCuts.redo),
            onKeysPressed: widget.undoStack.redo,
            child: editorBody,
          ),
        ),
        falseChild: editorBody,
      ),
    );
  }
}
