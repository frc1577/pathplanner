# SPath

SPath is FRC Team 1577's autonomous planning tool for swerve robots. Instead of drawing curved paths, you describe an autonomous routine as **goals**: straight-line sequences of waypoints, each with its own commands, completion conditions and fallbacks. You then chain goals together in a **GoalPicker** to build a full auto.

SPath started as a fork of [PathPlanner](https://github.com/mjansen4857/pathplanner) by Michael Jansen and Team 3015, and has since been rebuilt around this goal-based model. It's a separate app and can be installed alongside PathPlanner.

## Download

Get the latest installer from [Releases](https://github.com/frc1577/pathplanner/releases/latest): download `spath-setup.exe` and run it. You don't need admin rights.

The installer isn't code-signed, so Windows may say *"Windows protected your PC"*. Click **More info → Run anyway**.

## Getting started

1. Click **Open Project** and select your robot code project folder.
2. SPath reads and writes its files in the project's `deploy/SPath` folder (`src/main/deploy/SPath` for Java/C++ projects), so they get deployed to the robot along with your code. The navigation grid stays in `deploy/pathplanner/navgrid.json`, because PathPlannerLib loads it from there.
3. Create goals and GoalPickers from the project page, and open them to edit on the field.

## Concepts

### Goals
A goal is one step of an autonomous routine: drive through a set of waypoints and/or run a command. Each goal has:

- **Waypoints:** the robot drives straight-line segments between them.
- **Command** to run during the goal, and an **After Goal Command** scheduled once it finishes.
- **Completion conditions:**
  - finish when the drive finishes or when the command ends
  - success and failure **triggers**
  - success and failure **timers**
- **Backup Goal:** runs instead if this goal fails.
- **Distance mode:** move a relative X / Y / rotation distance instead of driving to field positions.
- **Transparent:** the goal is never mirrored when the auto is mirrored.

### Waypoints
Each waypoint has:

- **Position:** X / Y, editable by hand
- **Tolerances:** position (m) and rotation (deg), shown as a ring on the field
- **Heading Strategy** and **Controller Settings**
- **Lock:** prevents accidental dragging

Waypoints can be reordered by dragging, snapped to a grid, and nudged with the arrow keys.

### Global waypoints
Save a waypoint as a **global waypoint** (for example "Source pickup") and insert it into any goal. Global waypoints stay linked: change one and every goal using it updates.

### GoalPickers
A GoalPicker is a full autonomous routine: a starting pose plus an ordered list of goals. Goals are numbered on the field and previewed in order. Editing a goal anywhere updates it in every picker that uses it.

### Named objects
Commands, triggers, controller settings, heading strategies and named goals are defined by name in `settings.json` and referenced from goals and waypoints. Manage them in the **Management** dialog, and use **Refresh Stores from settings.json** after your robot code changes them.

## Other features
- **Field view:** grid, snap-to-grid, rotatable map, and custom field images
- **Navigation grid editor** for pathfinding obstacles
- **Telemetry:** live robot pose, target pose and velocity over NetworkTables
- **Hot reload:** push changed goals and GoalPickers to a running robot without redeploying
- **Saving:** auto-save, plus undo/redo

The robot-side library and NetworkTables topics keep the `PathPlanner` / `PathPlannerLib` names so they stay compatible with robot code.

## Building from source

1. [Install Flutter](https://docs.flutter.dev/get-started/install).
2. Build the app:
   ```
   flutter build windows --release
   ```
   It ends up in `build/windows/x64/runner/Release/spath.exe`. Use `flutter run` instead to run in debug mode.
3. Build the installer with [Inno Setup](https://jrsoftware.org/isinfo.php):
   ```
   "C:\Program Files\Inno Setup 7\ISCC.exe" windows_installer.iss
   ```
   The output is `build/windows/x64/installer/spath-setup.exe`.
4. Before a release, bump `version:` in `pubspec.yaml`.

If you change the app's name, delete `build/windows` before rebuilding.

## Credits and license

SPath is based on [PathPlanner](https://github.com/mjansen4857/pathplanner), © Michael Jansen and FRC Team 3015, and is distributed under the same [MIT License](LICENSE).

Report bugs in [Issues](https://github.com/frc1577/pathplanner/issues).
