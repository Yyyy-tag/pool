import '../core/bitmask_utils.dart';

class CourseItem {
  final String courseId;
  final String name;
  final String teacher;
  final String room;
  final String campus;
  final int dayOfWeek; // 1 = Mon .. 7 = Sun
  final int startPeriod; // 1..12
  final int endPeriod; // 1..12
  final String weeksText; // e.g. "1-16周"
  final Set<int> weeks;
  final String credits;
  final String courseType;
  final String classGroup;
  final String examType;

  const CourseItem({
    required this.courseId,
    required this.name,
    required this.teacher,
    required this.room,
    this.campus = '',
    required this.dayOfWeek,
    required this.startPeriod,
    required this.endPeriod,
    required this.weeksText,
    required this.weeks,
    this.credits = '',
    this.courseType = '',
    this.classGroup = '',
    this.examType = '',
  });

  int get span => (endPeriod - startPeriod + 1).clamp(1, 12);

  bool isInWeek(int week) {
    if (weeks.isEmpty) return true;
    return weeks.contains(week);
  }

  String get periodLabel =>
      startPeriod == endPeriod ? '第$startPeriod节' : '第$startPeriod-$endPeriod节';

  Map<String, dynamic> toJson() => {
        'courseId': courseId,
        'name': name,
        'teacher': teacher,
        'room': room,
        'campus': campus,
        'dayOfWeek': dayOfWeek,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'weeksText': weeksText,
        'weeks': weeks.toList()..sort(),
        'credits': credits,
        'courseType': courseType,
        'classGroup': classGroup,
        'examType': examType,
      };

  factory CourseItem.fromJson(Map<String, dynamic> json) {
    final weeksText = (json['weeksText'] ?? '').toString();
    final rawWeeks = json['weeks'];
    final weeks = rawWeeks is List
        ? rawWeeks.map((e) => int.tryParse('$e') ?? 0).where((w) => w > 0).toSet()
        : ZhengfangBitmask.parseWeeksText(weeksText);

    return CourseItem(
      courseId: (json['courseId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      teacher: (json['teacher'] ?? '').toString(),
      room: (json['room'] ?? '').toString(),
      campus: (json['campus'] ?? '').toString(),
      dayOfWeek: int.tryParse('${json['dayOfWeek']}') ?? 1,
      startPeriod: int.tryParse('${json['startPeriod']}') ?? 1,
      endPeriod: int.tryParse('${json['endPeriod']}') ?? 2,
      weeksText: weeksText,
      weeks: weeks,
      credits: (json['credits'] ?? '').toString(),
      courseType: (json['courseType'] ?? '').toString(),
      classGroup: (json['classGroup'] ?? '').toString(),
      examType: (json['examType'] ?? '').toString(),
    );
  }
}

class TimetableData {
  final String xnm;
  final String xqm;
  final String studentId;
  final String studentName;
  final String className;
  final String college;
  final String major;
  final String gradeYear;
  final List<CourseItem> courses;
  final DateTime syncedAt;

  const TimetableData({
    required this.xnm,
    required this.xqm,
    this.studentId = '',
    this.studentName = '',
    this.className = '',
    this.college = '',
    this.major = '',
    this.gradeYear = '',
    required this.courses,
    required this.syncedAt,
  });

  List<CourseItem> coursesForWeek(int week) =>
      courses.where((c) => c.isInWeek(week)).toList();

  List<CourseItem> coursesForDay(int week, int dayOfWeek) {
    final list = courses
        .where((c) => c.isInWeek(week) && c.dayOfWeek == dayOfWeek)
        .toList();
    list.sort((a, b) => a.startPeriod.compareTo(b.startPeriod));
    return list;
  }

  Map<String, dynamic> toJson() => {
        'xnm': xnm,
        'xqm': xqm,
        'studentId': studentId,
        'studentName': studentName,
        'className': className,
        'college': college,
        'major': major,
        'gradeYear': gradeYear,
        'courses': courses.map((e) => e.toJson()).toList(),
        'syncedAt': syncedAt.toIso8601String(),
      };

  factory TimetableData.fromJson(Map<String, dynamic> json) => TimetableData(
        xnm: (json['xnm'] ?? '').toString(),
        xqm: (json['xqm'] ?? '').toString(),
        studentId: (json['studentId'] ?? '').toString(),
        studentName: (json['studentName'] ?? '').toString(),
        className: (json['className'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        major: (json['major'] ?? '').toString(),
        gradeYear: (json['gradeYear'] ?? '').toString(),
        courses: (json['courses'] as List? ?? const [])
            .map((e) => CourseItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        syncedAt: DateTime.tryParse('${json['syncedAt']}') ?? DateTime.now(),
      );
}
