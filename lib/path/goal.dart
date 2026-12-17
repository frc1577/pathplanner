import 'package:collection/collection.dart';
import 'package:pathplanner/path/waypoint.dart';

class Goal {
  static const double defaultDistanceToleranceM = 0.1;
  static const double defaultDistanceToleranceDeg = 1.0;

  String name;
  List<Waypoint> waypoints;
  String command;

  /// Command the robot code schedules once this goal has finished.
  String afterGoalCommand;

  /// When true the goal is not mirrored when the whole auto is mirrored.
  bool transparent;

  // Completion conditions: the goal ends as soon as any enabled one is met.
  bool finishWhenDriveFinishes;
  bool withSuccessCondition;
  String successCondition;
  bool withTimerSuccessCondition;
  double timerSuccessSeconds;
  bool withFailiureCondition;
  String failiureCondition;
  bool withTimerFailureCondition;
  double timerFailureSeconds;
  String backUpGoal;
  bool commandBasedGoal;

  // Distance mode: drive a relative offset from where the goal starts instead
  // of to waypoints.
  bool withDistanceMode;
  double distanceX;
  double distanceY;
  double distanceRotDeg;
  double distanceToleranceM;
  double distanceToleranceDeg;

  /// Controller setting for distance mode; empty uses the robot's default.
  String distanceControllerSettingName;

  Goal({
    this.name = '',
    required this.waypoints,
    this.command = '',
    this.afterGoalCommand = '',
    this.transparent = false,
    this.finishWhenDriveFinishes = true,
    this.withSuccessCondition = false,
    this.successCondition = '',
    this.withTimerSuccessCondition = false,
    this.timerSuccessSeconds = 0.0,
    this.withFailiureCondition = false,
    this.failiureCondition = '',
    this.withTimerFailureCondition = false,
    this.timerFailureSeconds = 0.0,
    this.backUpGoal = '',
    this.commandBasedGoal = false,
    this.withDistanceMode = false,
    this.distanceX = 0.0,
    this.distanceY = 0.0,
    this.distanceRotDeg = 0.0,
    this.distanceToleranceM = defaultDistanceToleranceM,
    this.distanceToleranceDeg = defaultDistanceToleranceDeg,
    this.distanceControllerSettingName = '',
  });

  /// True when the goal has any way to fail, so a backup goal can run.
  bool get hasAnyFailureCondition =>
      withFailiureCondition || withTimerFailureCondition;

  static double _num(Map<String, dynamic> json, String key, double fallback) {
    final value = json[key];
    if (value is num && value.isFinite) {
      return value.toDouble();
    }
    return fallback;
  }

  static double _nonNegative(
      Map<String, dynamic> json, String key, double fallback) {
    final value = _num(json, key, fallback);
    return value < 0 ? fallback : value;
  }

  factory Goal.fromJson(Map<String, dynamic> json) {
    final legacyHeadingStrat = json['headingStratName'] as String?;
    final legacyControllerSetting = json['controllerSettingName'] as String?;

    final waypoints = (json['waypoints'] as List<dynamic>? ?? []).map((w) {
      final wp = Waypoint.fromJson(w as Map<String, dynamic>);
      wp.headingStratName ??= legacyHeadingStrat;
      wp.controllerSettingName ??= legacyControllerSetting;
      return wp;
    }).toList();

    return Goal(
      name: (json['name'] as String?) ?? '',
      waypoints: waypoints,
      command: (json['command'] as String?) ?? '',
      afterGoalCommand: (json['afterGoalCommand'] as String?) ?? '',
      transparent: (json['transparent'] as bool?) ?? false,
      finishWhenDriveFinishes:
          (json['finishWhenDriveFinishes'] as bool?) ?? true,
      withSuccessCondition: (json['withSuccessCondition'] as bool?) ?? false,
      successCondition: (json['successCondition'] as String?) ?? '',
      withTimerSuccessCondition:
          (json['withTimerSuccessCondition'] as bool?) ?? false,
      timerSuccessSeconds: _nonNegative(json, 'timerSuccessSeconds', 0.0),
      withFailiureCondition: (json['withFailiureCondition'] as bool?) ?? false,
      failiureCondition: (json['failiureCondition'] as String?) ?? '',
      withTimerFailureCondition:
          (json['withTimerFailureCondition'] as bool?) ?? false,
      timerFailureSeconds: _nonNegative(json, 'timerFailureSeconds', 0.0),
      backUpGoal: (json['backUpGoal'] as String?) ?? '',
      commandBasedGoal: (json['commandBasedGoal'] as bool?) ?? false,
      withDistanceMode: (json['withDistanceMode'] as bool?) ?? false,
      distanceX: _num(json, 'distanceX', 0.0),
      distanceY: _num(json, 'distanceY', 0.0),
      distanceRotDeg: _num(json, 'distanceRotDeg', 0.0),
      distanceToleranceM:
          _nonNegative(json, 'distanceToleranceM', defaultDistanceToleranceM),
      distanceToleranceDeg: _nonNegative(
          json, 'distanceToleranceDeg', defaultDistanceToleranceDeg),
      distanceControllerSettingName:
          (json['distanceControllerSettingName'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'waypoints': [for (final wp in waypoints) wp.toJson()],
      'command': command,
      'afterGoalCommand': afterGoalCommand,
      'transparent': transparent,
      'finishWhenDriveFinishes': finishWhenDriveFinishes,
      'withSuccessCondition': withSuccessCondition,
      'successCondition': successCondition,
      'withTimerSuccessCondition': withTimerSuccessCondition,
      'timerSuccessSeconds': timerSuccessSeconds,
      'withFailiureCondition': withFailiureCondition,
      'failiureCondition': failiureCondition,
      'withTimerFailureCondition': withTimerFailureCondition,
      'timerFailureSeconds': timerFailureSeconds,
      'backUpGoal': backUpGoal,
      'commandBasedGoal': commandBasedGoal,
      'withDistanceMode': withDistanceMode,
      'distanceX': distanceX,
      'distanceY': distanceY,
      'distanceRotDeg': distanceRotDeg,
      'distanceToleranceM': distanceToleranceM,
      'distanceToleranceDeg': distanceToleranceDeg,
      'distanceControllerSettingName': distanceControllerSettingName,
    };
  }

  Goal clone() {
    return Goal(
      name: name,
      waypoints: [for (final wp in waypoints) wp.clone()],
      command: command,
      afterGoalCommand: afterGoalCommand,
      transparent: transparent,
      finishWhenDriveFinishes: finishWhenDriveFinishes,
      withSuccessCondition: withSuccessCondition,
      successCondition: successCondition,
      withTimerSuccessCondition: withTimerSuccessCondition,
      timerSuccessSeconds: timerSuccessSeconds,
      withFailiureCondition: withFailiureCondition,
      failiureCondition: failiureCondition,
      withTimerFailureCondition: withTimerFailureCondition,
      timerFailureSeconds: timerFailureSeconds,
      backUpGoal: backUpGoal,
      commandBasedGoal: commandBasedGoal,
      withDistanceMode: withDistanceMode,
      distanceX: distanceX,
      distanceY: distanceY,
      distanceRotDeg: distanceRotDeg,
      distanceToleranceM: distanceToleranceM,
      distanceToleranceDeg: distanceToleranceDeg,
      distanceControllerSettingName: distanceControllerSettingName,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Goal &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          const ListEquality().equals(waypoints, other.waypoints) &&
          command == other.command &&
          afterGoalCommand == other.afterGoalCommand &&
          transparent == other.transparent &&
          finishWhenDriveFinishes == other.finishWhenDriveFinishes &&
          withSuccessCondition == other.withSuccessCondition &&
          successCondition == other.successCondition &&
          withTimerSuccessCondition == other.withTimerSuccessCondition &&
          timerSuccessSeconds == other.timerSuccessSeconds &&
          withFailiureCondition == other.withFailiureCondition &&
          failiureCondition == other.failiureCondition &&
          withTimerFailureCondition == other.withTimerFailureCondition &&
          timerFailureSeconds == other.timerFailureSeconds &&
          backUpGoal == other.backUpGoal &&
          commandBasedGoal == other.commandBasedGoal &&
          withDistanceMode == other.withDistanceMode &&
          distanceX == other.distanceX &&
          distanceY == other.distanceY &&
          distanceRotDeg == other.distanceRotDeg &&
          distanceToleranceM == other.distanceToleranceM &&
          distanceToleranceDeg == other.distanceToleranceDeg &&
          distanceControllerSettingName == other.distanceControllerSettingName;

  @override
  int get hashCode => Object.hashAll([
        name,
        const ListEquality().hash(waypoints),
        command,
        afterGoalCommand,
        transparent,
        finishWhenDriveFinishes,
        withSuccessCondition,
        successCondition,
        withTimerSuccessCondition,
        timerSuccessSeconds,
        withFailiureCondition,
        failiureCondition,
        withTimerFailureCondition,
        timerFailureSeconds,
        backUpGoal,
        commandBasedGoal,
        withDistanceMode,
        distanceX,
        distanceY,
        distanceRotDeg,
        distanceToleranceM,
        distanceToleranceDeg,
        distanceControllerSettingName,
      ]);
}
