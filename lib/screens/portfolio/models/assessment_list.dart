import 'package:flutter/foundation.dart';

/// One course and the assessments the student took in it.
@immutable
class AssessmentCourse {
  const AssessmentCourse({required this.name, required this.assessments});

  final String name;
  final List<String> assessments;

  Map<String, dynamic> toJson() => {'name': name, 'assessments': assessments};
}

/// The courses and assessments of one year level (1 to 4).
@immutable
class AssessmentYear {
  const AssessmentYear({required this.yearLevel, required this.courses});

  final int yearLevel;
  final List<AssessmentCourse> courses;

  /// The year levels a student can list, same as the profile's choices.
  static const levels = [1, 2, 3, 4];

  /// Limits the server applies to every list.
  static const maxCourses = 40;
  static const maxAssessments = 60;
  static const maxTextLength = 200;

  static String nameOf(int yearLevel) =>
      '${const ['First', 'Second', 'Third', 'Fourth'][yearLevel - 1]} Year';

  /// The heading printed in the exported portfolio.
  String get heading => '${nameOf(yearLevel)} Assessment';

  Map<String, dynamic> toJson() => {
    'yearLevel': yearLevel,
    'courses': [for (final course in courses) course.toJson()],
  };

  static List<AssessmentYear> listFromJson(Object? value) {
    if (value == null) return const [];
    return List.unmodifiable([
      for (final year in value as List)
        AssessmentYear(
          yearLevel: (year as Map)['yearLevel'] as int,
          courses: List.unmodifiable([
            for (final course in year['courses'] as List)
              AssessmentCourse(
                name: (course as Map)['name'] as String,
                assessments: List<String>.unmodifiable(
                  course['assessments'] as List,
                ),
              ),
          ]),
        ),
    ]);
  }
}

extension AssessmentListTotals on List<AssessmentYear> {
  int get courseCount => fold(0, (sum, year) => sum + year.courses.length);
  int get assessmentCount => fold(
    0,
    (sum, year) =>
        sum +
        year.courses.fold(0, (n, course) => n + course.assessments.length),
  );

  /// "7 courses, 14 assessments".
  String get totalsLabel {
    String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
    return '${count(courseCount, 'course')}, '
        '${count(assessmentCount, 'assessment')}';
  }
}
