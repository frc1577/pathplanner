import 'dart:convert';
import 'dart:io';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pathplanner/services/deploy_folders.dart';
import 'package:pathplanner/services/log.dart';
import 'package:pathplanner/util/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NamedItem {
  final String name;

  const NamedItem({required this.name});

  factory NamedItem.fromJson(dynamic json) {
    final raw = json is Map ? json['name'] : json;
    return NamedItem(name: raw?.toString().trim() ?? '');
  }

  Map<String, dynamic> toJson() {
    return {'name': name};
  }

  @override
  String toString() => name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is NamedItem && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

class CommandsStore {
  static List<String> _commands = [];
  static VoidCallback? _onChangedCallback;

  static List<String> get commands => List.unmodifiable(_commands);

  static void setOnChangedCallback(VoidCallback? callback) {
    _onChangedCallback = callback;
  }

  static void setCommands(List<String> commands) {
    _commands = List.of(commands);
    _onChangedCallback?.call();
  }

  static void loadFromJson(dynamic json) {
    if (json is List) {
      final parsed = <String>[];
      final seen = <String>{};

      for (final entry in json) {
        final value = entry?.toString().trim() ?? '';
        if (value.isNotEmpty && seen.add(value)) {
          parsed.add(value);
        }
      }

      _commands = parsed;
      return;
    }

    _commands = [];
  }

  static List<String> toJson() {
    return List.of(_commands);
  }
}

class TriggersStore {
  static List<NamedItem> _triggers = [];
  static VoidCallback? _onChangedCallback;

  static List<NamedItem> get triggers => List.unmodifiable(_triggers);

  static void setOnChangedCallback(VoidCallback? callback) {
    _onChangedCallback = callback;
  }

  static void setTriggers(List<NamedItem> triggers) {
    _triggers = List.of(triggers);
    _onChangedCallback?.call();
  }

  static void loadFromJson(dynamic json) {
    if (json is List) {
      final parsed = <NamedItem>[];
      final seen = <String>{};

      for (final entry in json) {
        final item = NamedItem.fromJson(entry);
        final value = item.name.trim();
        if (value.isNotEmpty && seen.add(value)) {
          parsed.add(NamedItem(name: value));
        }
      }

      _triggers = parsed;
      return;
    }

    _triggers = [];
  }

  static List<Map<String, dynamic>> toJson() {
    return [for (final item in _triggers) item.toJson()];
  }
}

class ControllerSettingsStore {
  static List<NamedItem> _settings = [];
  static VoidCallback? _onChangedCallback;

  static List<NamedItem> get settings => List.unmodifiable(_settings);

  static void setOnChangedCallback(VoidCallback? callback) {
    _onChangedCallback = callback;
  }

  static void setSettings(List<NamedItem> settings) {
    _settings = List.of(settings);
    _onChangedCallback?.call();
  }

  static void loadFromJson(dynamic json) {
    if (json is List) {
      final parsed = <NamedItem>[];
      final seen = <String>{};

      for (final entry in json) {
        final item = NamedItem.fromJson(entry);
        final value = item.name.trim();
        if (value.isNotEmpty && seen.add(value)) {
          parsed.add(NamedItem(name: value));
        }
      }

      _settings = parsed;
      return;
    }

    _settings = [];
  }

  static List<Map<String, dynamic>> toJson() {
    return [for (final item in _settings) item.toJson()];
  }
}

class HeadingStratsStore {
  static List<NamedItem> _headingStrats = [];
  static VoidCallback? _onChangedCallback;

  static List<NamedItem> get headingStrats => List.unmodifiable(_headingStrats);

  static void setOnChangedCallback(VoidCallback? callback) {
    _onChangedCallback = callback;
  }

  static void setHeadingStrats(List<NamedItem> headingStrats) {
    _headingStrats = List.of(headingStrats);
    _onChangedCallback?.call();
  }

  static void loadFromJson(dynamic json) {
    if (json is List) {
      final parsed = <NamedItem>[];
      final seen = <String>{};

      for (final entry in json) {
        final item = NamedItem.fromJson(entry);
        final value = item.name.trim();
        if (value.isNotEmpty && seen.add(value)) {
          parsed.add(NamedItem(name: value));
        }
      }

      _headingStrats = parsed;
      return;
    }

    _headingStrats = [];
  }

  static List<Map<String, dynamic>> toJson() {
    return [for (final item in _headingStrats) item.toJson()];
  }
}

class NamedGoalsStore {
  static List<NamedItem> _namedGoals = [];
  static VoidCallback? _onChangedCallback;

  static List<NamedItem> get namedGoals => List.unmodifiable(_namedGoals);

  static void setOnChangedCallback(VoidCallback? callback) {
    _onChangedCallback = callback;
  }

  static void setNamedGoals(List<NamedItem> namedGoals) {
    _namedGoals = List.of(namedGoals);
    _onChangedCallback?.call();
  }

  static void loadFromJson(dynamic json) {
    if (json is List) {
      final parsed = <NamedItem>[];
      final seen = <String>{};

      for (final entry in json) {
        final item = NamedItem.fromJson(entry);
        final value = item.name.trim();
        if (value.isNotEmpty && seen.add(value)) {
          parsed.add(NamedItem(name: value));
        }
      }

      _namedGoals = parsed;
      return;
    }

    _namedGoals = [];
  }

  static List<Map<String, dynamic>> toJson() {
    return [for (final item in _namedGoals) item.toJson()];
  }
}

class StoresService {
  static Future<bool> refreshFromSettingsJson({
    required SharedPreferences prefs,
    FileSystem fs = const LocalFileSystem(),
  }) async {
    final projectDir = prefs.getString(PrefsKeys.currentProjectDir);
    if (projectDir == null || projectDir.isEmpty) {
      return false;
    }

    final isWpilLb = fs.file(p.join(projectDir, 'build.gradle')).existsSync();
    final spathDir = isWpilLb
        ? p.join(projectDir, 'src', 'main', 'deploy', spathFolderName)
        : p.join(projectDir, 'deploy', spathFolderName);
    final settingsFile = fs.file(p.join(spathDir, 'settings.json'));

    if (!await settingsFile.exists()) {
      return false;
    }

    try {
      final contents = await settingsFile.readAsString();
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) {
        return false;
      }

      ControllerSettingsStore.loadFromJson(decoded[PrefsKeys.controllerSettings]);
      HeadingStratsStore.loadFromJson(decoded[PrefsKeys.headingStrats]);
      CommandsStore.loadFromJson(decoded[PrefsKeys.commands]);
      TriggersStore.loadFromJson(decoded[PrefsKeys.triggers]);
      NamedGoalsStore.loadFromJson(decoded[PrefsKeys.goals] ?? decoded['goals']);
      return true;
    } catch (e, stack) {
      Log.error('Failed to refresh stores from settings.json', e, stack);
      return false;
    }
  }
}