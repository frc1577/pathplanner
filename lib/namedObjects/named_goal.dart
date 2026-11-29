import 'package:pathplanner/namedObjects/stringGoal.dart'; // or wherever your base named/goal class lives

class NamedGoal extends StringGoal {
  String? name;

  NamedGoal({this.name});

  NamedGoal.fromDataJson(Map<String, dynamic> json)
      : this(name: json['name'] as String?);

  @override
  Map<String, dynamic> dataToJson() {
    return {
      'name': name,
    };
  }

  @override
  NamedGoal clone() {
    return NamedGoal(name: name);
  }

  @override
  bool operator ==(Object other) =>
      other is NamedGoal && other.name == name;

  @override
  int get hashCode => name.hashCode;
}