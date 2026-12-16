class SecondClassCategory {
  final String categoryId;
  final String name;
  final double score;
  final double targetScore;
  final double invalidCredit;
  final bool? qualified;
  final int activityCount;

  const SecondClassCategory({
    this.categoryId = '',
    required this.name,
    required this.score,
    this.targetScore = 0.0,
    this.invalidCredit = 0.0,
    this.qualified,
    this.activityCount = 0,
  });

  double get progress => targetScore > 0
      ? (score / targetScore).clamp(0.0, 1.0)
      : (score >= 0 ? 1.0 : 0.0);

  bool get isMet =>
      qualified ?? (targetScore > 0 ? score >= targetScore : score > 0);

  Map<String, dynamic> toJson() => {
        'categoryId': categoryId,
        'name': name,
        'score': score,
        'targetScore': targetScore,
        'invalidCredit': invalidCredit,
        if (qualified != null) 'qualified': qualified,
        'activityCount': activityCount,
      };

  factory SecondClassCategory.fromJson(Map<String, dynamic> json) =>
      SecondClassCategory(
        categoryId: (json['categoryId'] ?? '').toString(),
        name: (json['name'] ?? '其他').toString(),
        score: double.tryParse('${json['score']}') ?? 0.0,
        targetScore: double.tryParse('${json['targetScore']}') ?? 0.0,
        invalidCredit: double.tryParse('${json['invalidCredit']}') ?? 0.0,
        qualified: json['qualified'] is bool ? json['qualified'] as bool : null,
        activityCount: int.tryParse('${json['activityCount']}') ?? 0,
      );
}

/// Top-level credit group in 中青二课 (e.g. 必修 / 选修) with sub-categories.
class SecondClassGroup {
  final String categoryId;
  final String name; // e.g. 必修, 选修
  final double score; // e.g. 2.8
  final double requiredScore; // e.g. 4.0
  final double invalidCredit;
  final bool? qualified;
  final List<SecondClassCategory> children;

  const SecondClassGroup({
    this.categoryId = '',
    required this.name,
    required this.score,
    required this.requiredScore,
    this.invalidCredit = 0.0,
    this.qualified,
    required this.children,
  });

  bool get isRequiredGroup => name.contains('必修');
  bool get isElectiveGroup => name.contains('选修');

  /// Per-child credit requirement under HBWE rules:
  /// - 必修: EVERY sub-item requires 1.0 credit
  /// - 选修: no per-item requirement (only the elective group total requires 1.0)
  double childTargetScore(SecondClassCategory child) {
    if (isRequiredGroup) return 1.0;
    if (isElectiveGroup) return 0.0;
    return child.targetScore;
  }

  bool isChildMet(SecondClassCategory child) {
    if (isRequiredGroup) return child.score >= 1.0;
    if (isElectiveGroup) return child.score > 0;
    return child.isMet;
  }

  int get metChildrenCount => children.where(isChildMet).length;

  /// Effective required score for the group:
  /// - 必修: `children.length * 1.0` (1 credit per required sub-item)
  /// - 选修: `1.0` total across all elective sub-items
  double get effectiveRequiredScore {
    if (isRequiredGroup) {
      if (children.isNotEmpty) return children.length.toDouble();
      return requiredScore > 0 ? requiredScore : 4.0;
    }
    if (isElectiveGroup) return 1.0;
    return requiredScore;
  }

  /// Effective credit contributing toward graduation (caps each 必修 sub-item
  /// at 1.0 so overflowing one required category never masks missing ones,
  /// and caps 选修 total at 1.0).
  double get effectiveScore {
    if (isRequiredGroup && children.isNotEmpty) {
      return children.fold<double>(
        0.0,
        (sum, c) => sum + c.score.clamp(0.0, 1.0),
      );
    }
    if (isElectiveGroup) {
      return score.clamp(0.0, 1.0);
    }
    return score;
  }

  double get progress {
    final target = effectiveRequiredScore;
    if (target > 0) return (effectiveScore / target).clamp(0.0, 1.0);
    return score >= 0 ? 1.0 : 0.0;
  }

  int get percent => (progress * 100).round();

  bool get isMet {
    if (isRequiredGroup) {
      return children.isNotEmpty
          ? children.every((c) => c.score >= 1.0)
          : score >= effectiveRequiredScore;
    }
    if (isElectiveGroup) {
      return score >= 1.0;
    }
    return qualified ??
        (requiredScore > 0 ? score >= requiredScore : score >= 0);
  }

  Map<String, dynamic> toJson() => {
        'categoryId': categoryId,
        'name': name,
        'score': score,
        'requiredScore': requiredScore,
        'invalidCredit': invalidCredit,
        if (qualified != null) 'qualified': qualified,
        'children': children.map((e) => e.toJson()).toList(),
      };

  factory SecondClassGroup.fromJson(Map<String, dynamic> json) =>
      SecondClassGroup(
        categoryId: (json['categoryId'] ?? '').toString(),
        name: (json['name'] ?? '其他').toString(),
        score: double.tryParse('${json['score']}') ?? 0.0,
        requiredScore: double.tryParse('${json['requiredScore']}') ?? 0.0,
        invalidCredit: double.tryParse('${json['invalidCredit']}') ?? 0.0,
        qualified: json['qualified'] is bool ? json['qualified'] as bool : null,
        children: (json['children'] as List? ?? const [])
            .map((e) =>
                SecondClassCategory.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class SecondClassRecord {
  final String id;
  final String title; // bizName, e.g. 参加文艺类竞赛 / 第二课堂活动
  final String category; // typeFullName, e.g. 必修-美育实践
  final String source; // e.g. 项目申报 / 历史成绩(活动参与) / 报名活动
  final int? bizType; // raw 0..8 bizType from API
  final String categoryId; // parent group/categoryId if known
  final String remark; // optional remark or rewardName
  final double score; // magnitude of credit
  final bool isAddition; // true => '+', false => '-'
  final double invalidCredit;
  final String date; // YYYY-MM-DD
  final String status;

  const SecondClassRecord({
    required this.id,
    required this.title,
    required this.category,
    this.source = '',
    this.bizType,
    this.categoryId = '',
    this.remark = '',
    required this.score,
    this.isAddition = true,
    this.invalidCredit = 0.0,
    this.date = '',
    this.status = '已认定',
  });

  /// Canonical source group label used in filter chips (strips parenthetical suffix).
  String get sourceGroupLabel {
    if (source.isEmpty) return '其他来源';
    final idx = source.indexOf('(');
    return idx > 0 ? source.substring(0, idx) : source;
  }

  /// Whether this record belongs to a given [groupName] and optional [childName].
  bool matchesCategory({
    required String groupName,
    String? childName,
    String? groupCategoryId,
    String? childCategoryId,
    List<String> groupChildNames = const [],
  }) {
    final normCat = category.trim();
    if (childName != null && childName.isNotEmpty) {
      if (childCategoryId != null &&
          childCategoryId.isNotEmpty &&
          categoryId == childCategoryId) {
        return true;
      }
      if (normCat == '$groupName-$childName' || normCat == childName) {
        return true;
      }
      if (normCat.contains(childName)) {
        if (!normCat.contains('-') || normCat.contains(groupName)) {
          return true;
        }
      }
      return false;
    }

    if (groupCategoryId != null &&
        groupCategoryId.isNotEmpty &&
        categoryId == groupCategoryId) {
      return true;
    }
    if (normCat == groupName || normCat.startsWith('$groupName-')) {
      return true;
    }
    for (final c in groupChildNames) {
      if (c.isNotEmpty && (normCat == c || normCat.endsWith('-$c'))) {
        return true;
      }
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'source': source,
        if (bizType != null) 'bizType': bizType,
        'categoryId': categoryId,
        'remark': remark,
        'score': score,
        'isAddition': isAddition,
        'invalidCredit': invalidCredit,
        'date': date,
        'status': status,
      };

  factory SecondClassRecord.fromJson(Map<String, dynamic> json) =>
      SecondClassRecord(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        category: (json['category'] ?? '').toString(),
        source: (json['source'] ?? '').toString(),
        bizType: int.tryParse('${json['bizType'] ?? ''}'),
        categoryId: (json['categoryId'] ?? '').toString(),
        remark: (json['remark'] ?? '').toString(),
        score: double.tryParse('${json['score']}') ?? 0.0,
        isAddition: json['isAddition'] is bool ? json['isAddition'] as bool : true,
        invalidCredit: double.tryParse('${json['invalidCredit']}') ?? 0.0,
        date: (json['date'] ?? '').toString(),
        status: (json['status'] ?? '已认定').toString(),
      );
}

/// A submitted project declaration record from `/app/h5/projectApplication/declarationRecords`.
class SecondClassDeclaration {
  final String id;
  final String projectName;
  final String rewardName;
  final String category;
  final double score;
  final String status; // 待审核 / 已通过 / 已驳回 / 已撤回
  final String date;

  const SecondClassDeclaration({
    required this.id,
    required this.projectName,
    this.rewardName = '',
    this.category = '',
    this.score = 0.0,
    required this.status,
    this.date = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectName': projectName,
        'rewardName': rewardName,
        'category': category,
        'score': score,
        'status': status,
        'date': date,
      };

  factory SecondClassDeclaration.fromJson(Map<String, dynamic> json) =>
      SecondClassDeclaration(
        id: (json['id'] ?? '').toString(),
        projectName: (json['projectName'] ?? '').toString(),
        rewardName: (json['rewardName'] ?? '').toString(),
        category: (json['category'] ?? '').toString(),
        score: double.tryParse('${json['score']}') ?? 0.0,
        status: (json['status'] ?? '待审核').toString(),
        date: (json['date'] ?? '').toString(),
      );
}

class SecondClassData {
  final String studentName;
  final String studentNo;
  final double totalScore;
  final double targetScore;
  final double invalidScore;
  final String unitLabel; // 学分 / 学时
  final List<SecondClassGroup> groups;
  final List<SecondClassRecord> records;
  final List<SecondClassDeclaration> declarations;
  final DateTime syncedAt;

  const SecondClassData({
    this.studentName = '',
    this.studentNo = '',
    required this.totalScore,
    this.targetScore = 5.0,
    this.invalidScore = 0.0,
    this.unitLabel = '学分',
    required this.groups,
    required this.records,
    this.declarations = const [],
    required this.syncedAt,
  });

  double get effectiveTargetScore {
    if (groups.isNotEmpty) {
      final sum = groups.fold<double>(
        0.0,
        (acc, g) => acc + g.effectiveRequiredScore,
      );
      if (sum > 0) return sum;
    }
    return targetScore > 0 ? targetScore : 5.0;
  }

  double get effectiveEarnedScore {
    if (groups.isNotEmpty) {
      return groups.fold<double>(0.0, (acc, g) => acc + g.effectiveScore);
    }
    return totalScore;
  }

  bool get isAllMet => groups.isNotEmpty
      ? groups.every((g) => g.isMet)
      : totalScore >= effectiveTargetScore;

  double get progress => effectiveTargetScore > 0
      ? (effectiveEarnedScore / effectiveTargetScore).clamp(0.0, 1.0)
      : 1.0;

  Map<String, dynamic> toJson() => {
        'studentName': studentName,
        'studentNo': studentNo,
        'totalScore': totalScore,
        'targetScore': targetScore,
        'invalidScore': invalidScore,
        'unitLabel': unitLabel,
        'groups': groups.map((e) => e.toJson()).toList(),
        'records': records.map((e) => e.toJson()).toList(),
        'declarations': declarations.map((e) => e.toJson()).toList(),
        'syncedAt': syncedAt.toIso8601String(),
      };

  factory SecondClassData.fromJson(Map<String, dynamic> json) =>
      SecondClassData(
        studentName: (json['studentName'] ?? '').toString(),
        studentNo: (json['studentNo'] ?? '').toString(),
        totalScore: double.tryParse('${json['totalScore']}') ?? 0.0,
        targetScore: double.tryParse('${json['targetScore']}') ?? 5.0,
        invalidScore: double.tryParse('${json['invalidScore']}') ?? 0.0,
        unitLabel: (json['unitLabel'] ?? '学分').toString(),
        groups: (json['groups'] as List? ?? const [])
            .map((e) =>
                SecondClassGroup.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        records: (json['records'] as List? ?? const [])
            .map((e) =>
                SecondClassRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        declarations: (json['declarations'] as List? ?? const [])
            .map((e) => SecondClassDeclaration.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
        syncedAt: DateTime.tryParse('${json['syncedAt']}') ?? DateTime.now(),
      );
}
