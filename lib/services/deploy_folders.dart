/// Deploy folder holding the SPath files: goals, goalPickers, settings.json and
/// global_waypoints.json. The robot code reads the same folder.
const String spathFolderName = 'SPath';

/// Deploy folder holding navgrid.json. PathPlannerLib loads the navgrid from
/// this exact folder, so it can't move to [spathFolderName].
const String navGridFolderName = 'pathplanner';
