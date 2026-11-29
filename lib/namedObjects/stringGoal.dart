import 'package:pathplanner/namedObjects/named_json_data_serializer.dart';
import 'package:pathplanner/namedObjects/named_goal.dart';

abstract class StringGoal with NamedJSONDataSerializable<StringGoal> {
  static StringGoal? fromJson(Map<String, dynamic> json) {
    final data = (json['data'] as Map<String, dynamic>?) ?? const {};
    return NamedGoal.fromDataJson(data);
  }
}