class ExamItem {
  final String courseId;
  final String courseName;
  final String examTimeText; // e.g. "2026-12-22(08:30-10:30)"
  final DateTime? startTime;
  final DateTime? endTime;
  final String campus;
  final String room;
  final String seatNumber;
  final String examBatch; // e.g. "期末考试"
  final String examMethod; // 闭卷 / 开卷 / 上机
  final String credits;
  final String studentClass;
  final String xnm;
  final String xqm;

  const ExamItem({
    required this.courseId,
    required this.courseName,
    required this.examTimeText,
    this.startTime,
    this.endTime,
    this.campus = '',
    required this.room,
    this.seatNumber = '',
    this.examBatch = '期末考试',
    this.examMethod = '',
    this.credits = '',
    this.studentClass = '',
    this.xnm = '',
    this.xqm = '',
  });

  bool isFinished(DateTime now) {
    final ref = endTime ?? startTime;
    if (ref == null) return false;
    return ref.isBefore(now);
  }

  int? daysRemaining(DateTime now) {
    if (startTime == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final examDay = DateTime(startTime!.year, startTime!.month, startTime!.day);
    return examDay.difference(today).inDays;
  }

  static ({DateTime? start, DateTime? end}) parseExamTime(String raw) {
    // Handles formats like:
    // "2026-12-22(08:30-10:30)"
    // "2026-12-22 08:30-10:30"
    // "2026年12月22日 08:30-10:30"
    final dateMatch =
        RegExp(r'(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})').firstMatch(raw);
    if (dateMatch == null) return (start: null, end: null);

    final y = int.parse(dateMatch.group(1)!);
    final m = int.parse(dateMatch.group(2)!);
    final d = int.parse(dateMatch.group(3)!);

    final timeMatch =
        RegExp(r'(\d{1,2}):(\d{2})\s*[-~至]\s*(\d{1,2}):(\d{2})').firstMatch(raw);
    if (timeMatch != null) {
      final sh = int.parse(timeMatch.group(1)!);
      final sm = int.parse(timeMatch.group(2)!);
      final eh = int.parse(timeMatch.group(3)!);
      final em = int.parse(timeMatch.group(4)!);
      return (
        start: DateTime(y, m, d, sh, sm),
        end: DateTime(y, m, d, eh, em),
      );
    }

    return (start: DateTime(y, m, d, 8, 30), end: DateTime(y, m, d, 10, 30));
  }

  Map<String, dynamic> toJson() => {
        'courseId': courseId,
        'courseName': courseName,
        'examTimeText': examTimeText,
        'startTime': startTime?.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'campus': campus,
        'room': room,
        'seatNumber': seatNumber,
        'examBatch': examBatch,
        'examMethod': examMethod,
        'credits': credits,
        'studentClass': studentClass,
        'xnm': xnm,
        'xqm': xqm,
      };

  factory ExamItem.fromJson(Map<String, dynamic> json) {
    final text = (json['examTimeText'] ?? '').toString();
    final parsed = parseExamTime(text);
    return ExamItem(
      courseId: (json['courseId'] ?? '').toString(),
      courseName: (json['courseName'] ?? '').toString(),
      examTimeText: text,
      startTime: json['startTime'] != null
          ? DateTime.tryParse('${json['startTime']}') ?? parsed.start
          : parsed.start,
      endTime: json['endTime'] != null
          ? DateTime.tryParse('${json['endTime']}') ?? parsed.end
          : parsed.end,
      campus: (json['campus'] ?? '').toString(),
      room: (json['room'] ?? '').toString(),
      seatNumber: (json['seatNumber'] ?? '').toString(),
      examBatch: (json['examBatch'] ?? '期末考试').toString(),
      examMethod: (json['examMethod'] ?? '').toString(),
      credits: (json['credits'] ?? '').toString(),
      studentClass: (json['studentClass'] ?? '').toString(),
      xnm: (json['xnm'] ?? '').toString(),
      xqm: (json['xqm'] ?? '').toString(),
    );
  }
}
