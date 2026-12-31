import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/goal_picker.dart';
import 'package:pathplanner/services/deploy_folders.dart';
import 'package:pathplanner/services/global_waypoints_service.dart';

class GoalRenameResult {
  final bool renamed;
  final String? conflictPath;

  const GoalRenameResult._({
    required this.renamed,
    this.conflictPath,
  });

  const GoalRenameResult.success() : this._(renamed: true);

  const GoalRenameResult.conflict(String path)
      : this._(renamed: false, conflictPath: path);

  const GoalRenameResult.unchanged() : this._(renamed: false);
}

class GoalPickerSyncService {
  static final Map<String, GoalPicker> _pickersByKey = {};
  static final Map<String, File> _pickerFilesByKey = {};
  static final Map<String, File> _goalFilesByName = {};
  static final Map<String, Goal> _canonicalGoalsByName = {};
  static Directory? _projectDeployDir;

  /// Bumps whenever a canonical goal or registered picker is saved/updated,
  /// allowing live previews to refresh automatically.
  static final ValueNotifier<int> previewRevision = ValueNotifier<int>(0);

  static void _notifyPreviewUpdated() {
    previewRevision.value++;
  }

  static Directory? _resolveDeploySPathDir(Directory? candidate) {
    if (candidate == null) return null;
    final sep = Platform.pathSeparator;
    final normalized =
        candidate.path.replaceAll('/', sep).replaceAll('\\', sep);
    final parts = normalized.split(sep).where((p) => p.isNotEmpty).toList();

    for (int i = 0; i < parts.length - 1; i++) {
      if (parts[i].toLowerCase() == 'deploy' &&
          parts[i + 1].toLowerCase() == spathFolderName.toLowerCase()) {
        final hasDriveOrRoot = normalized.startsWith(sep) ||
            RegExp(r'^[A-Za-z]:').hasMatch(normalized);
        final prefix = hasDriveOrRoot &&
                !parts.first.contains(':') &&
                normalized.startsWith(sep)
            ? sep
            : '';
        return Directory('$prefix${parts.sublist(0, i + 2).join(sep)}');
      }
    }

    final leaf = parts.isNotEmpty ? parts.last.toLowerCase() : '';
    if (leaf == 'goals' || leaf == 'goalpickers') {
      return candidate.parent;
    }

    final frcDeploySPath = Directory(
      '${candidate.path}${sep}src${sep}main${sep}deploy${sep}$spathFolderName',
    );
    if (frcDeploySPath.existsSync()) {
      return frcDeploySPath;
    }

    final directDeploySPath = Directory(
      '${candidate.path}${sep}deploy${sep}$spathFolderName',
    );
    if (directDeploySPath.existsSync()) {
      return directDeploySPath;
    }

    return candidate;
  }

  static void resetProjectState() {
    _pickersByKey.clear();
    _pickerFilesByKey.clear();
    _goalFilesByName.clear();
    _canonicalGoalsByName.clear();
    _projectDeployDir = null;
    _notifyPreviewUpdated();
  }

  /// Sets the project or `deploy/SPath` directory used to locate
  /// `goals` and `goalPickers` on disk.
  static void setProjectDeployDirectory(Directory? deployDir) {
    _pickersByKey.clear();
    _pickerFilesByKey.clear();
    _goalFilesByName.clear();
    _canonicalGoalsByName.clear();
    _projectDeployDir = _resolveDeploySPathDir(deployDir);
    _notifyPreviewUpdated();
  }

  static Directory? _goalsDirectory() {
    if (_projectDeployDir != null) {
      return Directory(
        '${_projectDeployDir!.path}${Platform.pathSeparator}goals',
      );
    }
    if (_goalFilesByName.isNotEmpty) {
      return _goalFilesByName.values.first.parent;
    }
    return null;
  }

  static Directory? _goalPickersDirectory() {
    if (_projectDeployDir != null) {
      return Directory(
        '${_projectDeployDir!.path}${Platform.pathSeparator}goalPickers',
      );
    }
    if (_pickerFilesByKey.isNotEmpty) {
      return _pickerFilesByKey.values.first.parent;
    }
    if (_goalFilesByName.isNotEmpty) {
      final goalsDir = _goalFilesByName.values.first.parent;
      return Directory(
        '${goalsDir.parent.path}${Platform.pathSeparator}goalPickers',
      );
    }
    return null;
  }

  static bool isDuplicateGoalName(
    String candidateName, {
    Goal? currentGoal,
    Iterable<Goal>? existingGoals,
  }) {
    final target = candidateName.trim().toLowerCase();
    if (target.isEmpty) return false;

    final pool = <Goal>[
      ...?existingGoals,
      ..._canonicalGoalsByName.values,
    ];

    for (final g in pool) {
      if (currentGoal != null && identical(g, currentGoal)) continue;
      final other = g.name.trim().toLowerCase();
      if (other.isNotEmpty && other == target) {
        return true;
      }
    }
    return false;
  }

  static String? getGoalFilePath(String goalName) {
    return _goalFilesByName[goalName.trim()]?.path;
  }

  /// Ensures registered pickers reference the canonical Goal instance.
  ///
  /// This handles the case where a picker is registered before its goals
  /// have been loaded into the canonical cache.
  static void _linkGoalToRegisteredPickers(
    Goal goal, {
    String? previousName,
    Map<String, GoalPicker>? additionalPickers,
  }) {
    final currentName = goal.name.trim().toLowerCase();
    final previous = previousName?.trim().toLowerCase();

    final allPickers = <String, GoalPicker>{
      ..._pickersByKey,
      ...?additionalPickers,
    };

    for (final picker in allPickers.values) {
      for (int i = 0; i < picker.goals.length; i++) {
        final pickerGoal = picker.goals[i];
        final pickerName = pickerGoal.name.trim().toLowerCase();

        final matchesCurrent =
            currentName.isNotEmpty && pickerName == currentName;

        final matchesPrevious =
            previous != null && previous.isNotEmpty &&
                pickerName == previous;

        if (identical(pickerGoal, goal) ||
            matchesCurrent ||
            matchesPrevious) {
          picker.goals[i] = goal;
        }
      }
    }
  }

  static void registerGoalFile(String goalName, File file, {Goal? goal}) {
    final key = goalName.trim();
    if (key.isEmpty) return;

    _projectDeployDir ??= _resolveDeploySPathDir(file.parent.parent);
    _goalFilesByName[key] = file;

    if (goal != null) {
      _canonicalGoalsByName[key] = goal;

      // Update pickers that may have been registered before this goal.
      _linkGoalToRegisteredPickers(goal);

      _notifyPreviewUpdated();
    }
  }

  static void unregisterGoalFile(String goalName) {
    final key = goalName.trim();
    if (key.isEmpty) return;
    _goalFilesByName.remove(key);
    _canonicalGoalsByName.remove(key);
    _notifyPreviewUpdated();
  }

  static Goal? getCanonicalGoal(String goalName) {
    return _canonicalGoalsByName[goalName.trim()];
  }

  static List<Goal> get canonicalGoals => _canonicalGoalsByName.values.toList();

  static void registerPicker(
    String key,
    GoalPicker picker, {
    File? file,
  }) {
    if (file != null) {
      _projectDeployDir ??= _resolveDeploySPathDir(file.parent.parent);
      _pickerFilesByKey[key] = file;
    }
    _pickersByKey[key] = picker;
    refreshPickerFromCanonicalGoals(picker);
    _notifyPreviewUpdated();
  }

  static GoalPicker? getRegisteredPicker(String key) => _pickersByKey[key];

  static Map<String, GoalPicker> get registeredPickers =>
      Map<String, GoalPicker>.unmodifiable(_pickersByKey);

  static void unregisterPicker(String key) {
    _pickersByKey.remove(key);
    _pickerFilesByKey.remove(key);
  }

  static void clearRegisteredPickers() {
    _pickersByKey.clear();
    _pickerFilesByKey.clear();
  }

  /// Re-links a picker's goal entries to the canonical [Goal] instances
  /// loaded from `.goal` files.
  static bool refreshPickerFromCanonicalGoals(GoalPicker picker) {
    bool modified = false;
    for (int i = 0; i < picker.goals.length; i++) {
      final goalName = picker.goals[i].name.trim();
      final canonical = _canonicalGoalsByName[goalName];
      if (canonical != null && !identical(picker.goals[i], canonical)) {
        picker.goals[i] = canonical;
        modified = true;
      }
    }
    return modified;
  }

  /// Eagerly loads all `.goal` and `.goalpicker` files from disk so previews
  /// render immediately without opening each picker first.
  static Future<void> loadProjectAssets({
    Goal Function(Map<String, dynamic> json)? goalFromJson,
    GoalPicker Function(Map<String, dynamic> json)? pickerFromJson,
  }) async {
    final parseGoal = goalFromJson ?? Goal.fromJson;
    final parsePicker = pickerFromJson ?? GoalPicker.fromJson;

    final goalsDir = _goalsDirectory();
    if (goalsDir != null && await goalsDir.exists()) {
      await for (final entity in goalsDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.goal')) {
          try {
            final decoded = jsonDecode(await entity.readAsString());
            if (decoded is Map<String, dynamic>) {
              final goal = parseGoal(decoded);
              final fallbackName = entity.uri.pathSegments.last
                  .replaceFirst(RegExp(r'\.goal$', caseSensitive: false), '');
              if (goal.name.trim().isEmpty && fallbackName.isNotEmpty) {
                goal.name = fallbackName;
              }
              registerGoalFile(goal.name, entity, goal: goal);
            }
          } catch (_) {
            // Skip malformed .goal files
          }
        }
      }
    }

    final pickersDir = _goalPickersDirectory();
    if (pickersDir != null && await pickersDir.exists()) {
      await for (final entity in pickersDir.list()) {
        if (entity is File &&
            entity.path.toLowerCase().endsWith('.goalpicker')) {
          try {
            final decoded = jsonDecode(await entity.readAsString());
            if (decoded is Map<String, dynamic>) {
              final picker = parsePicker(decoded);
              final pickerKey = entity.uri.pathSegments.last.replaceFirst(
                RegExp(r'\.goalpicker$', caseSensitive: false),
                '',
              );
              registerPicker(pickerKey, picker, file: entity);
            }
          } catch (_) {
            // Skip malformed .goalpicker files
          }
        }
      }
    }

    _notifyPreviewUpdated();
  }

  static Future<File?> _findExistingGoalFile(String goalName) async {
    final clean = goalName.trim();
    if (clean.isEmpty) return null;

    final registered = _goalFilesByName[clean];
    if (registered != null && await registered.exists()) {
      return registered;
    }

    final goalsDir = _goalsDirectory();
    if (goalsDir != null && await goalsDir.exists()) {
      final direct = File('${goalsDir.path}${Platform.pathSeparator}$clean.goal');
      if (await direct.exists()) {
        _goalFilesByName[clean] = direct;
        return direct;
      }
      await for (final entity in goalsDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.goal')) {
          final base = entity.uri.pathSegments.last
              .replaceFirst(RegExp(r'\.goal$', caseSensitive: false), '');
          if (base.toLowerCase() == clean.toLowerCase()) {
            _goalFilesByName[clean] = entity;
            return entity;
          }
        }
      }
    }

    return registered;
  }

  static String _normPath(String path) =>
      path.replaceAll(r'\', '/').toLowerCase();

  /// True if both paths name the same file on a case-insensitive file system.
  static bool _samePathIgnoringCase(String a, String b) =>
      _normPath(a) == _normPath(b);

  static Future<void> _writeJsonAtomically(File targetFile, Object data) {
    return FileWriteCoordinator.writeJsonAtomically(targetFile, data);
  }

  static Future<void> saveGoalFile(
    Goal goal, {
    String? previousName,
    File? goalFile,
  }) async {
    final newName = goal.name.trim();
    final prevName = previousName?.trim();
    final hasValidRename = prevName != null &&
        prevName.isNotEmpty &&
        newName.isNotEmpty &&
        prevName != newName;

    if (hasValidRename) {
      final owner = _canonicalGoalsByName[newName];
      if (owner != null && !identical(owner, goal)) {
        throw StateError(
          'Cannot rename "$prevName" to "$newName": a goal with that name '
          'already exists.',
        );
      }
    }

    if (newName.isNotEmpty) {
      _canonicalGoalsByName[newName] = goal;
    }

    // Keep registered pickers linked to this canonical instance.
    _linkGoalToRegisteredPickers(
      goal,
      previousName: hasValidRename ? prevName : null,
    );

    File? oldFile = goalFile;
    if (oldFile == null && prevName != null && prevName.isNotEmpty) {
      oldFile = await _findExistingGoalFile(prevName);
    }
    oldFile ??= newName.isNotEmpty ? await _findExistingGoalFile(newName) : null;

    File? targetFile = oldFile;
    if (hasValidRename) {
      _goalFilesByName.remove(prevName);
      _canonicalGoalsByName.remove(prevName);

      if (oldFile != null) {
        final sep = Platform.pathSeparator;
        targetFile = File('${oldFile.parent.path}$sep$newName.goal');
      } else {
        final goalsDir = _goalsDirectory();
        if (goalsDir != null) {
          targetFile = File(
            '${goalsDir.path}${Platform.pathSeparator}$newName.goal',
          );
        }
      }

      if (targetFile != null) {
        _goalFilesByName[newName] = targetFile;
      }
    } else if (newName.isNotEmpty && targetFile != null) {
      _goalFilesByName[newName] = targetFile;
    }

    if (targetFile != null) {
      await _writeJsonAtomically(targetFile, goal.toJson());
    }

    if (hasValidRename &&
        oldFile != null &&
        targetFile != null &&
        oldFile.path != targetFile.path &&
        (!_samePathIgnoringCase(oldFile.path, targetFile.path) ||
            !Platform.isWindows && !Platform.isMacOS)) {
      try {
        if (await oldFile.exists()) {
          await oldFile.delete();
        }
      } on PathNotFoundException {
        // Already removed
      } on FileSystemException {
        // Ignore transient Windows file lock
      }
    }

    _notifyPreviewUpdated();
  }

  static bool _replaceGoalNameInJson(
    dynamic node,
    String oldGoalName,
    String newGoalName,
  ) {
    final oldLower = oldGoalName.trim().toLowerCase();
    if (oldLower.isEmpty) return false;

    bool changed = false;
    if (node is List) {
      for (int i = 0; i < node.length; i++) {
        final item = node[i];
        if (item is String && item.trim().toLowerCase() == oldLower) {
          node[i] = newGoalName;
          changed = true;
        } else if (_replaceGoalNameInJson(item, oldGoalName, newGoalName)) {
          changed = true;
        }
      }
    } else if (node is Map) {
      for (final key in node.keys.toList()) {
        final val = node[key];
        if (val is String &&
            (key == 'name' || key == 'goalName' || key == 'goal') &&
            val.trim().toLowerCase() == oldLower) {
          node[key] = newGoalName;
          changed = true;
        } else if (_replaceGoalNameInJson(val, oldGoalName, newGoalName)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  static Future<void> _updatePickerFilesOnDisk({
    required String oldGoalName,
    required String newGoalName,
    Map<String, File>? pickerFilesByKey,
  }) async {
    final filesToCheck = <String, File>{};

    void addFile(File file) {
      filesToCheck[file.path.toLowerCase()] = file;
    }

    for (final file in _pickerFilesByKey.values) {
      addFile(file);
    }
    if (pickerFilesByKey != null) {
      for (final file in pickerFilesByKey.values) {
        addFile(file);
      }
    }

    final pickersDir = _goalPickersDirectory();
    if (pickersDir != null && await pickersDir.exists()) {
      await for (final entity in pickersDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.goalpicker')) {
          addFile(entity);
        }
      }
    }

    for (final entry in _pickersByKey.entries) {
      final picker = entry.value;
      bool inMemoryChanged = false;
      for (int i = 0; i < picker.goals.length; i++) {
        final g = picker.goals[i];
        if (g.name.trim().toLowerCase() == oldGoalName.trim().toLowerCase()) {
          g.name = newGoalName;
          inMemoryChanged = true;
        }
      }
      final registeredFile =
          _pickerFilesByKey[entry.key] ?? pickerFilesByKey?[entry.key];
      if (inMemoryChanged && registeredFile != null) {
        await _writeJsonAtomically(registeredFile, picker.toJson());
        filesToCheck.remove(registeredFile.path.toLowerCase());
      }
    }

    for (final file in filesToCheck.values) {
      if (!await file.exists()) continue;
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (_replaceGoalNameInJson(decoded, oldGoalName, newGoalName)) {
          await _writeJsonAtomically(file, decoded);
        }
      } catch (_) {
        // Skip unreadable or non-JSON picker files
      }
    }
  }

  static Future<GoalRenameResult> renameGoalAndSync({
    required Goal goal,
    required String newName,
    File? goalFile,
    Map<String, GoalPicker>? pickersByKey,
    Map<String, File>? pickerFilesByKey,
  }) async {
    final cleanNewName = newName.trim();
    if (cleanNewName.isEmpty) {
      return const GoalRenameResult.unchanged();
    }

    final previousName = goal.name.trim();
    final isCaseOnlyChange =
        previousName.toLowerCase() == cleanNewName.toLowerCase();
    if (!isCaseOnlyChange &&
        isDuplicateGoalName(cleanNewName, currentGoal: goal)) {
      return GoalRenameResult.conflict(
        getGoalFilePath(cleanNewName) ?? cleanNewName,
      );
    }
    final currentFile = goalFile ??
        (previousName.isNotEmpty
            ? await _findExistingGoalFile(previousName)
            : null) ??
        await _findExistingGoalFile(cleanNewName);

    File? targetFile;
    if (currentFile != null) {
      final candidatePath =
          '${currentFile.parent.path}${Platform.pathSeparator}$cleanNewName.goal';
      targetFile = File(candidatePath);

      final isSameFile =
          _samePathIgnoringCase(targetFile.path, currentFile.path);
      if (!isSameFile && await targetFile.exists()) {
        return GoalRenameResult.conflict(targetFile.path);
      }
    }

    goal.name = cleanNewName;
    await syncGoalAcrossPickersAndSave(
      updatedGoal: goal,
      previousName: previousName,
      goalFile: currentFile,
      pickersByKey: pickersByKey,
      pickerFilesByKey: pickerFilesByKey,
    );

    if (previousName == cleanNewName) {
      return const GoalRenameResult.unchanged();
    }
    return const GoalRenameResult.success();
  }

  static Future<void> syncGoalAcrossPickersAndSave({
    required Goal updatedGoal,
    String? previousName,
    File? goalFile,
    Map<String, GoalPicker>? pickersByKey,
    Map<String, File>? pickerFilesByKey,
  }) async {
    await saveGoalFile(
      updatedGoal,
      previousName: previousName,
      goalFile: goalFile,
    );

    final currentTrimmed = updatedGoal.name.trim();
    final prevTrimmed = previousName?.trim();
    final wasRenamed = prevTrimmed != null &&
        prevTrimmed.isNotEmpty &&
        currentTrimmed.isNotEmpty &&
        prevTrimmed != currentTrimmed;

    if (currentTrimmed.isEmpty && (prevTrimmed == null || prevTrimmed.isEmpty)) {
      _notifyPreviewUpdated();
      return;
    }

    final activePickers = <String, GoalPicker>{
      ..._pickersByKey,
      ...?pickersByKey,
    };
    final activeFiles = <String, File>{
      ..._pickerFilesByKey,
      ...?pickerFilesByKey,
    };

    // Also link any additional pickers supplied by the caller.
    _linkGoalToRegisteredPickers(
      updatedGoal,
      previousName: wasRenamed ? prevTrimmed : null,
      additionalPickers: pickersByKey,
    );

    for (final entry in activePickers.entries) {
      final key = entry.key;
      final picker = entry.value;
      bool referenceChanged = false;

      for (int i = 0; i < picker.goals.length; i++) {
        final goalItem = picker.goals[i];
        final existingName = goalItem.name.trim();
        final matchesPrevious = prevTrimmed != null &&
            prevTrimmed.isNotEmpty &&
            existingName == prevTrimmed;
        final matchesCurrent =
            currentTrimmed.isNotEmpty && existingName == currentTrimmed;

        if (identical(goalItem, updatedGoal) ||
            matchesPrevious ||
            matchesCurrent) {
          if (!identical(picker.goals[i], updatedGoal)) {
            picker.goals[i] = updatedGoal;
          }
          if (wasRenamed &&
              (matchesPrevious || identical(goalItem, updatedGoal))) {
            referenceChanged = true;
          }
        }
      }

      if (referenceChanged) {
        final file = activeFiles[key];
        if (file != null) {
          await _writeJsonAtomically(file, picker.toJson());
        }
      }
    }

    if (wasRenamed) {
      await _updatePickerFilesOnDisk(
        oldGoalName: prevTrimmed,
        newGoalName: currentTrimmed,
        pickerFilesByKey: pickerFilesByKey,
      );
    }

    _notifyPreviewUpdated();
  }

  static Future<void> savePickerFile(
    String key, {
    GoalPicker? picker,
    File? file,
  }) async {
    final targetPicker = picker ?? _pickersByKey[key];
    final targetFile = file ?? _pickerFilesByKey[key];
    if (targetPicker == null || targetFile == null) return;
    refreshPickerFromCanonicalGoals(targetPicker);
    await _writeJsonAtomically(targetFile, targetPicker.toJson());
    _notifyPreviewUpdated();
  }
}
