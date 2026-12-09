class StudentProfile {
  final String studentId;
  final String name;
  final String college;
  final String major;
  final String className;
  final String gradeYear;

  const StudentProfile({
    required this.studentId,
    required this.name,
    this.college = '',
    this.major = '',
    this.className = '',
    this.gradeYear = '',
  });

  String get displayName => name.isNotEmpty ? name : studentId;

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'name': name,
        'college': college,
        'major': major,
        'className': className,
        'gradeYear': gradeYear,
      };

  factory StudentProfile.fromJson(Map<String, dynamic> json) => StudentProfile(
        studentId: (json['studentId'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        major: (json['major'] ?? '').toString(),
        className: (json['className'] ?? '').toString(),
        gradeYear: (json['gradeYear'] ?? '').toString(),
      );
}

class SavedCredentials {
  final String studentId;
  final String password;
  final bool autoLogin;

  const SavedCredentials({
    required this.studentId,
    required this.password,
    this.autoLogin = true,
  });

  bool get isComplete => studentId.trim().isNotEmpty && password.isNotEmpty;
}

/// Discovered Zhengfang menu routes & gnmkdm codes from index_initMenu.html.
class DiscoveredEndpoints {
  final String timetableGnmkdm;
  final String emptyRoomGnmkdm;
  final String roomScheduleGnmkdm;
  final String roomSchedulePath;
  final String gradesGnmkdm;
  final String examsGnmkdm;

  const DiscoveredEndpoints({
    this.timetableGnmkdm = 'N2151',
    this.emptyRoomGnmkdm = 'N2155',
    this.roomScheduleGnmkdm = 'N2155',
    this.roomSchedulePath = '',
    this.gradesGnmkdm = 'N305005',
    this.examsGnmkdm = 'N358105',
  });

  Map<String, dynamic> toJson() => {
        'timetableGnmkdm': timetableGnmkdm,
        'emptyRoomGnmkdm': emptyRoomGnmkdm,
        'roomScheduleGnmkdm': roomScheduleGnmkdm,
        'roomSchedulePath': roomSchedulePath,
        'gradesGnmkdm': gradesGnmkdm,
        'examsGnmkdm': examsGnmkdm,
      };

  factory DiscoveredEndpoints.fromJson(Map<String, dynamic> json) =>
      DiscoveredEndpoints(
        timetableGnmkdm: (json['timetableGnmkdm'] ?? 'N2151').toString(),
        emptyRoomGnmkdm: (json['emptyRoomGnmkdm'] ?? 'N2155').toString(),
        roomScheduleGnmkdm: (json['roomScheduleGnmkdm'] ?? 'N2155').toString(),
        roomSchedulePath: (json['roomSchedulePath'] ?? '').toString(),
        gradesGnmkdm: (json['gradesGnmkdm'] ?? 'N305005').toString(),
        examsGnmkdm: (json['examsGnmkdm'] ?? 'N358105').toString(),
      );
}
