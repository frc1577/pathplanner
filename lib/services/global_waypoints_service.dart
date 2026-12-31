import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pathplanner/path/goal.dart';
import 'package:pathplanner/path/waypoint.dart';
import 'package:pathplanner/services/deploy_folders.dart';
import 'package:pathplanner/services/goal_picker_sync_service.dart';

class GlobalWaypointEntry {
  String name;
  Waypoint waypoint;

  GlobalWaypointEntry({
    required this.name,
    required this.waypoint,
  });

  GlobalWaypointEntry clone() {
    return GlobalWaypointEntry(
      name: name,
      waypoint: waypoint.clone(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'waypoint': waypoint.toJson(),
      };

  factory GlobalWaypointEntry.fromJson(Map<String, dynamic> json) {
    final rawWaypoint = json['waypoint'];
    final waypointMap = rawWaypoint is Map<String, dynamic>
        ? rawWaypoint
        : (rawWaypoint is Map
            ? rawWaypoint.map((k, v) => MapEntry(k.toString(), v))
            : <String, dynamic>{});
    return GlobalWaypointEntry(
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : 'Global Waypoint',
      waypoint: Waypoint.fromJson(waypointMap),
    );
  }
}

typedef GlobalWaypointLiveListener = void Function(
  GlobalWaypointEntry entry, {
  String? previousName,
});

class FileWriteCoordinator {
  static final Map<String, Future<void>> _writeQueues = {};
  static const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

  static Future<void> _deleteTempFileWithRetry(File tempFile) async {
    for (int attempt = 0; attempt < 6; attempt++) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
        return;
      } on PathNotFoundException {
        return;
      } on FileSystemException {
        if (attempt < 5) {
          await Future<void>.delayed(
              Duration(milliseconds: 25 * (attempt + 1)));
        }
      }
    }
  }

  static Future<void> cleanupTempFilesInDirectory(Directory? dir) async {
    if (dir == null || !await dir.exists()) return;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.tmp')) {
        await _deleteTempFileWithRetry(entity);
      }
    }
  }

  /// Deletes [targetFile] after any queued writes to the same path finish.
  static Future<void> deleteQueued(File targetFile) {
    final normalizedPath = targetFile.path.toLowerCase();
    final previous = _writeQueues[normalizedPath] ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) async {
      for (int attempt = 0; attempt < 8; attempt++) {
        try {
          if (await targetFile.exists()) await targetFile.delete();
          return;
        } on PathNotFoundException {
          return;
        } on FileSystemException {
          if (attempt == 7) rethrow;
          await Future<void>.delayed(
              Duration(milliseconds: 25 * (attempt + 1)));
        }
      }
    });
    _writeQueues[normalizedPath] = next;
    return next.whenComplete(() {
      if (identical(_writeQueues[normalizedPath], next)) {
        _writeQueues.remove(normalizedPath);
      }
    });
  }

  static Future<void> writeJsonAtomically(File targetFile, Object data) {
    final normalizedPath = targetFile.path.toLowerCase();
    final previous = _writeQueues[normalizedPath] ?? Future<void>.value();

    final next = previous.catchError((_) {}).then((_) async {
      File? tempFile;
      try {
        await targetFile.parent.create(recursive: true);
        final encoded = _encoder.convert(data);
        tempFile = File(
          '${targetFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        await tempFile.writeAsString(encoded, flush: true);

        const maxAttempts = 8;
        for (int attempt = 0; attempt < maxAttempts; attempt++) {
          try {
            await tempFile.rename(targetFile.path);
            return;
          } on FileSystemException {
            try {
              if (await targetFile.exists()) {
                await targetFile.delete();
              }
              await tempFile.rename(targetFile.path);
              return;
            } on FileSystemException {
              if (attempt == maxAttempts - 1) {
                await targetFile.writeAsString(encoded, flush: true);
                return;
              }
              await Future<void>.delayed(
                Duration(milliseconds: 25 * (attempt + 1)),
              );
            }
          }
        }
      } catch (_) {
      } finally {
        if (tempFile != null) {
          await _deleteTempFileWithRetry(tempFile);
        }
      }
    });

    _writeQueues[normalizedPath] = next;
    return next.whenComplete(() {
      if (identical(_writeQueues[normalizedPath], next)) {
        _writeQueues.remove(normalizedPath);
      }
    });
  }
}

class GlobalWaypointsService {
  static final Map<String, GlobalWaypointEntry> _entriesByNameLower = {};
  static final Set<GlobalWaypointLiveListener> _liveListeners = {};
  static Directory? _projectDeployDir;

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static void _notifyUpdated() {
    revision.value++;
  }

  static void addLiveListener(GlobalWaypointLiveListener listener) {
    _liveListeners.add(listener);
  }

  static void removeLiveListener(GlobalWaypointLiveListener listener) {
    _liveListeners.remove(listener);
  }

  static void _propagateToCanonicalGoals(
    GlobalWaypointEntry entry, {
    String? previousName,
  }) {
    final currentName = entry.name.trim().toLowerCase();
    final previousLower = previousName?.trim().toLowerCase();

    for (final goal in GoalPickerSyncService.canonicalGoals) {
      for (final waypoint in goal.waypoints) {
        final linkedName = waypoint.globalWaypointName?.trim().toLowerCase();
        if (linkedName == null ||
            linkedName.isEmpty ||
            (linkedName != currentName && linkedName != previousLower)) {
          continue;
        }

        waypoint.globalWaypointName = entry.name;
        waypoint.anchor = entry.waypoint.anchor;
        waypoint.toleranceM = entry.waypoint.toleranceM;
        waypoint.toleranceDeg = entry.waypoint.toleranceDeg;
        waypoint.headingStratName = entry.waypoint.headingStratName;
        waypoint.controllerSettingName = entry.waypoint.controllerSettingName;
        waypoint.isLocked = entry.waypoint.isLocked;
      }
    }
  }

  static void _emitLiveUpdate(
    GlobalWaypointEntry entry, {
    String? previousName,
  }) {
    for (final listener in _liveListeners.toList()) {
      try {
        listener(entry, previousName: previousName);
      } catch (_) {}
    }
    _notifyUpdated();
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
    if (leaf == 'goals' || leaf == 'goalpickers' || leaf == 'paths') {
      return candidate.parent;
    }

    final directDeploySPath = Directory(
      '${candidate.path}${sep}deploy${sep}$spathFolderName',
    );
    if (directDeploySPath.existsSync()) {
      return directDeploySPath;
    }

    final frcDeploySPath = Directory(
      '${candidate.path}${sep}src${sep}main${sep}deploy${sep}$spathFolderName',
    );
    if (frcDeploySPath.existsSync()) {
      return frcDeploySPath;
    }

    return candidate;
  }

  static Directory? _effectiveDeployDir() {
    if (_projectDeployDir != null) {
      return _projectDeployDir;
    }
    for (final goal in GoalPickerSyncService.canonicalGoals) {
      final path = GoalPickerSyncService.getGoalFilePath(goal.name);
      if (path != null && path.isNotEmpty) {
        final resolved = _resolveDeploySPathDir(File(path).parent.parent);
        if (resolved != null) {
          _projectDeployDir = resolved;
          return resolved;
        }
      }
    }
    return null;
  }

  static void resetProjectState() {
    _entriesByNameLower.clear();
    _projectDeployDir = null;
    _notifyUpdated();
  }

  static void setProjectDeployDirectory(Directory? deployDir) {
    _entriesByNameLower.clear();
    _projectDeployDir = _resolveDeploySPathDir(deployDir);
    _notifyUpdated();
  }

  static Directory? get projectDeployDirectory => _effectiveDeployDir();

  static File? _globalWaypointsFile() {
    final dir = _effectiveDeployDir();
    if (dir == null) return null;
    return File(
      '${dir.path}${Platform.pathSeparator}global_waypoints.json',
    );
  }

  static List<GlobalWaypointEntry> get allWaypoints =>
      List<GlobalWaypointEntry>.unmodifiable(_entriesByNameLower.values);

  static GlobalWaypointEntry? getByName(String name) =>
      _entriesByNameLower[name.trim().toLowerCase()];

  static Waypoint? resolveWaypoint({String? name}) {
    if (name == null || name.trim().isEmpty) return null;
    return _entriesByNameLower[name.trim().toLowerCase()]?.waypoint;
  }

  static Future<void> loadProjectAssets() async {
    _entriesByNameLower.clear();
    await FileWriteCoordinator.cleanupTempFilesInDirectory(
      _effectiveDeployDir(),
    );

    final file = _globalWaypointsFile();
    if (file != null && await file.exists()) {
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        List<dynamic> list = const [];
        if (decoded is Map<String, dynamic> && decoded['waypoints'] is List) {
          list = decoded['waypoints'] as List<dynamic>;
        } else if (decoded is List) {
          list = decoded;
        }
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            final entry = GlobalWaypointEntry.fromJson(item);
            final key = entry.name.trim().toLowerCase();
            if (key.isNotEmpty) _entriesByNameLower[key] = entry;
          } else if (item is Map) {
            final entry = GlobalWaypointEntry.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            );
            final key = entry.name.trim().toLowerCase();
            if (key.isNotEmpty) _entriesByNameLower[key] = entry;
          }
        }
      } catch (_) {}
    }

    _notifyUpdated();
  }

  static Future<void> saveToDisk() async {
    final file = _globalWaypointsFile();
    if (file == null) return;
    final payload = {
      'waypoints': [
        for (final entry in _entriesByNameLower.values) entry.toJson(),
      ],
    };
    await FileWriteCoordinator.writeJsonAtomically(file, payload);
  }

  static bool _matchesGlobalName(
    String? candidateName,
    GlobalWaypointEntry entry,
    String? previousName,
  ) {
    final target = candidateName?.trim().toLowerCase();
    if (target == null || target.isEmpty) return false;

    final currentLower = entry.name.trim().toLowerCase();
    if (target == currentLower) return true;

    final prevLower = previousName?.trim().toLowerCase();
    if (prevLower != null && prevLower.isNotEmpty && target == prevLower) {
      return true;
    }

    return false;
  }

  static Future<GlobalWaypointEntry> upsertAndPropagate({
    required String name,
    String? previousName,
    required Waypoint waypoint,
  }) async {
    final cleanName = name.trim();
    final prevClean = previousName?.trim();
    final prevKey = prevClean?.toLowerCase();
    final newKey = cleanName.toLowerCase();

    GlobalWaypointEntry? entry;
    if (prevKey != null && prevKey.isNotEmpty) {
      entry = _entriesByNameLower.remove(prevKey);
    }
    entry ??= _entriesByNameLower[newKey];

    if (entry == null) {
      entry = GlobalWaypointEntry(
        name: cleanName.isEmpty ? 'Global Waypoint' : cleanName,
        waypoint: waypoint.clone(),
      );
    } else {
      entry.name = cleanName.isEmpty ? entry.name : cleanName;
      entry.waypoint = waypoint.clone();
    }

    if (newKey.isNotEmpty) {
      _entriesByNameLower[newKey] = entry;
    }

    // Update the in-memory goals before notifying the UI. Disk propagation
    // alone is not enough when another goal is already loaded in the editor.
    _propagateToCanonicalGoals(entry, previousName: prevClean);
    _emitLiveUpdate(entry, previousName: prevClean);

    await saveToDisk();
    await _propagateToProjectFilesOnDisk(
      entry: entry,
      previousName: prevClean,
    );

    return entry;
  }

  static Future<GlobalWaypointEntry> promoteWaypoint({
    required String name,
    required Waypoint waypoint,
  }) {
    return upsertAndPropagate(
      name: name,
      waypoint: waypoint,
    );
  }

  static Future<void> deleteWaypoint(String name) async {
    final key = name.trim().toLowerCase();
    if (key.isEmpty || _entriesByNameLower.remove(key) == null) return;
    await saveToDisk();
    _notifyUpdated();
  }

  static bool _updateWaypointMapInJson(
    Map<dynamic, dynamic> map,
    GlobalWaypointEntry entry,
    String? previousName,
  ) {
    final rawRefName = (map['globalWaypointName'] ??
            map['globalName'] ??
            map['globalWaypoint'])
        ?.toString();
    if (!_matchesGlobalName(rawRefName, entry, previousName)) {
      return false;
    }

    bool changed = false;
    final updatedWaypointJson = entry.waypoint.toJson();

    if (map['waypoint'] is Map) {
      map['waypoint'] = updatedWaypointJson;
      changed = true;
    } else if (map.containsKey('anchor')) {
      for (final wKey in updatedWaypointJson.keys) {
        if (map[wKey] != updatedWaypointJson[wKey]) {
          map[wKey] = updatedWaypointJson[wKey];
          changed = true;
        }
      }
    }

    if (map['globalWaypointName'] != entry.name) {
      map['globalWaypointName'] = entry.name;
      changed = true;
    }
    if (map.containsKey('globalName') && map['globalName'] != entry.name) {
      map['globalName'] = entry.name;
      changed = true;
    }
    if (map.containsKey('globalWaypoint') &&
        map['globalWaypoint'] != entry.name) {
      map['globalWaypoint'] = entry.name;
      changed = true;
    }

    return changed;
  }

  static bool _replaceGlobalWaypointInJson(
    dynamic node,
    GlobalWaypointEntry entry,
    String? previousName,
  ) {
    bool changed = false;
    if (node is List) {
      for (int i = 0; i < node.length; i++) {
        final item = node[i];
        if (item is Map &&
            _updateWaypointMapInJson(item, entry, previousName)) {
          changed = true;
        } else if (_replaceGlobalWaypointInJson(item, entry, previousName)) {
          changed = true;
        }
      }
    } else if (node is Map) {
      if (_updateWaypointMapInJson(node, entry, previousName)) {
        changed = true;
      }
      for (final key in node.keys.toList()) {
        final val = node[key];
        if (val is Map && _updateWaypointMapInJson(val, entry, previousName)) {
          changed = true;
        } else if (_replaceGlobalWaypointInJson(val, entry, previousName)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  static bool _isTargetProjectFile(File file, File? globalWaypointsFile) {
    if (globalWaypointsFile != null &&
        file.path.toLowerCase() == globalWaypointsFile.path.toLowerCase()) {
      return false;
    }
    final lower = file.path.toLowerCase();
    return lower.endsWith('.json') ||
        lower.endsWith('.goal') ||
        lower.endsWith('.goalpicker');
  }

  static Future<void> _propagateToProjectFilesOnDisk({
    required GlobalWaypointEntry entry,
    String? previousName,
  }) async {
    final rootDir = _effectiveDeployDir();
    if (rootDir == null || !await rootDir.exists()) return;

    final globalFile = _globalWaypointsFile();

    await for (final entity in rootDir.list(recursive: true)) {
      if (entity is File && _isTargetProjectFile(entity, globalFile)) {
        try {
          final raw = await entity.readAsString();
          final decoded = jsonDecode(raw);
          if (_replaceGlobalWaypointInJson(decoded, entry, previousName)) {
            await FileWriteCoordinator.writeJsonAtomically(entity, decoded);
          }
        } catch (_) {}
      }
    }
  }

  static Goal toGoalSnapshot(GlobalWaypointEntry entry) {
    return Goal(
      name: entry.name,
      waypoints: [entry.waypoint.clone()],
    );
  }
}
