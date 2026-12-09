class GradeItem {
  final String courseId;
  final String courseName;
  final String xnm;
  final String xqm;
  final String scoreText; // e.g. "91", "优秀", "良好", "合格"
  final double? numericScore;
  final double credit;
  final double gpa;
  final String courseNature; // 必修课 / 选修课 / 实践环节
  final String courseCategory;
  final String examNature; // 正常考试 / 补考 / 重修
  final String teacher;
  final String college;
  final String regularScore;
  final String finalScore;
  final String jxbId;

  const GradeItem({
    required this.courseId,
    required this.courseName,
    required this.xnm,
    required this.xqm,
    required this.scoreText,
    this.numericScore,
    required this.credit,
    required this.gpa,
    this.courseNature = '',
    this.courseCategory = '',
    this.examNature = '正常考试',
    this.teacher = '',
    this.college = '',
    this.regularScore = '',
    this.finalScore = '',
    this.jxbId = '',
  });

  bool get isPassed {
    if (numericScore != null) return numericScore! >= 60.0;
    final s = scoreText.trim();
    if (s.contains('不及格') || s.contains('不合格') || s.contains('缺考') || s == 'F') {
      return false;
    }
    return gpa > 0 || s.isNotEmpty;
  }

  double get effectiveNumericScore {
    if (numericScore != null) return numericScore!;
    final s = scoreText.trim();
    if (s.contains('优')) return 95;
    if (s.contains('良')) return 85;
    if (s.contains('中')) return 75;
    if (s.contains('及格') || s.contains('合格')) return 65;
    if (s.contains('不及格') || s.contains('不合格')) return 50;
    return 0;
  }

  Map<String, dynamic> toJson() => {
        'courseId': courseId,
        'courseName': courseName,
        'xnm': xnm,
        'xqm': xqm,
        'scoreText': scoreText,
        'numericScore': numericScore,
        'credit': credit,
        'gpa': gpa,
        'courseNature': courseNature,
        'courseCategory': courseCategory,
        'examNature': examNature,
        'teacher': teacher,
        'college': college,
        'regularScore': regularScore,
        'finalScore': finalScore,
        'jxbId': jxbId,
      };

  factory GradeItem.fromJson(Map<String, dynamic> json) => GradeItem(
        courseId: (json['courseId'] ?? '').toString(),
        courseName: (json['courseName'] ?? '').toString(),
        xnm: (json['xnm'] ?? '').toString(),
        xqm: (json['xqm'] ?? '').toString(),
        scoreText: (json['scoreText'] ?? '').toString(),
        numericScore: json['numericScore'] == null
            ? double.tryParse('${json['scoreText']}')
            : double.tryParse('${json['numericScore']}'),
        credit: double.tryParse('${json['credit']}') ?? 0.0,
        gpa: double.tryParse('${json['gpa']}') ?? 0.0,
        courseNature: (json['courseNature'] ?? '').toString(),
        courseCategory: (json['courseCategory'] ?? '').toString(),
        examNature: (json['examNature'] ?? '正常考试').toString(),
        teacher: (json['teacher'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        regularScore: (json['regularScore'] ?? '').toString(),
        finalScore: (json['finalScore'] ?? '').toString(),
        jxbId: (json['jxbId'] ?? '').toString(),
      );
}

class GradeSummary {
  final int totalCourses;
  final int passedCourses;
  final double totalCredits;
  final double earnedCredits;
  final double weightedGpa;
  final double weightedAverage;

  const GradeSummary({
    required this.totalCourses,
    required this.passedCourses,
    required this.totalCredits,
    required this.earnedCredits,
    required this.weightedGpa,
    required this.weightedAverage,
  });

  factory GradeSummary.fromGrades(List<GradeItem> items) {
    if (items.isEmpty) {
      return const GradeSummary(
        totalCourses: 0,
        passedCourses: 0,
        totalCredits: 0,
        earnedCredits: 0,
        weightedGpa: 0,
        weightedAverage: 0,
      );
    }

    double creditSum = 0;
    double earnedSum = 0;
    double gpaWeighted = 0;
    double scoreWeighted = 0;
    double scoreCreditSum = 0;
    int passed = 0;

    for (final g in items) {
      creditSum += g.credit;
      if (g.isPassed) {
        passed++;
        earnedSum += g.credit;
      }
      if (g.credit > 0) {
        gpaWeighted += g.gpa * g.credit;
        final eff = g.effectiveNumericScore;
        if (eff > 0) {
          scoreWeighted += eff * g.credit;
          scoreCreditSum += g.credit;
        }
      }
    }

    return GradeSummary(
      totalCourses: items.length,
      passedCourses: passed,
      totalCredits: creditSum,
      earnedCredits: earnedSum,
      weightedGpa: creditSum > 0 ? gpaWeighted / creditSum : 0,
      weightedAverage: scoreCreditSum > 0 ? scoreWeighted / scoreCreditSum : 0,
    );
  }
}
