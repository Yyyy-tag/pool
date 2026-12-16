import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/shuichi_hub_button.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import 'timetable_screen.dart';
import 'zq2ke_webview_screen.dart';

String _fmtScore(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return double.parse(v.toStringAsFixed(2)).toString();
}

/// Unified minimalist "二课" (中青二课) screen:
/// - Flat solid-color hero banner (`AppTheme.bannerSecondClass`, no gradients)
/// - Native real-time display of total score, 必修/选修 grouped categories,
///   tap any group or sub-category to inspect its exact score sources (来源)
/// - Rich 学分明细 with 来源 filtering + 项目申报 records
class SecondClassScreen extends StatefulWidget {
  final AppController controller;

  const SecondClassScreen({super.key, required this.controller});

  @override
  State<SecondClassScreen> createState() => _SecondClassScreenState();
}

class _SecondClassScreenState extends State<SecondClassScreen> {
  int _recordTab = 0; // 0 = 学分明细, 1 = 申报记录
  String _selectedSource = ''; // '' = 全部

  Future<void> _loginZq2ke() async {
    final result = await Navigator.of(context).push<Zq2keWebLoginResult>(
      MaterialPageRoute(
        builder: (_) => Zq2keWebViewScreen(
          controller: widget.controller,
          loginMode: true,
        ),
      ),
    );
    if (result != null && mounted) {
      await widget.controller.saveZq2keSession(
        token: result.token,
        localStorage: result.localStorage,
      );
    }
  }

  Future<void> _openPortal({required String url, required String title}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Zq2keWebViewScreen(
          controller: widget.controller,
          loginMode: false,
          initialUrl: url,
          title: title,
        ),
      ),
    );
    if (mounted && widget.controller.isZq2keLinked) {
      widget.controller.syncSecondClass();
    }
  }

  Color _accentForGroup(String name) {
    if (name.contains('必修')) return AppTheme.bannerGrades;
    if (name.contains('选修')) return AppTheme.bannerExams;
    return AppTheme.bannerSecondClass;
  }

  void _openCategoryDetail({
    required SecondClassGroup group,
    SecondClassCategory? child,
    required List<SecondClassRecord> allRecords,
    required String unitLabel,
  }) {
    final childNames = group.children.map((e) => e.name).toList();
    final initialMatched = allRecords
        .where(
          (r) => r.matchesCategory(
            groupName: group.name,
            childName: child?.name,
            groupCategoryId: group.categoryId,
            childCategoryId: child?.categoryId,
            groupChildNames: childNames,
          ),
        )
        .toList();

    final effectiveTarget = child != null
        ? group.childTargetScore(child)
        : group.effectiveRequiredScore;
    final effectiveQualified = child != null
        ? (group.isRequiredGroup ? group.isChildMet(child) : null)
        : group.isMet;
    final String? ruleHint = group.isRequiredGroup
        ? (child != null ? '该必修项需修满 1 $unitLabel' : '每项必修均需修满 1 $unitLabel')
        : (group.isElectiveGroup ? '选修总计修满 1 $unitLabel 即可' : null);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _SecondClassCategoryDetailScreen(
          controller: widget.controller,
          categoryId: child?.categoryId.isNotEmpty == true
              ? child!.categoryId
              : group.categoryId,
          badgeLabel: child != null ? '${group.name} · ${child.name}' : group.name,
          score: child?.score ?? group.score,
          requiredScore: effectiveTarget,
          invalidCredit: child?.invalidCredit ?? group.invalidCredit,
          qualified: effectiveQualified,
          ruleHint: ruleHint,
          unitLabel: unitLabel,
          bannerColor: _accentForGroup(group.name),
          initialRecords: initialMatched,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final data = c.secondClass;
    final isLinked = c.isZq2keLinked || c.isDemoMode;
    final error = c.secondClassError;
    final primary = Theme.of(context).colorScheme.primary;

    final headerBar = Container(
      height: ScheduleGridMetrics.headerHeight,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
      child: Row(
        children: [
          const Text(
            '中青二课',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const Spacer(),
          ShuichiHubButton(controller: c),
        ],
      ),
    );
    final headerDivider = Positioned(
      top: ScheduleGridMetrics.headerHeight,
      left: 0,
      right: 0,
      height: 0.8,
      child: ColoredBox(
        color: const Color(0xFF0F172A).withValues(alpha: 0.06),
      ),
    );

    if (!isLinked) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: ScheduleGridMetrics.headerHeight + 0.8,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 32,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: AppTheme.bannerSecondClass
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.workspace_premium_rounded,
                            color: AppTheme.bannerSecondClass,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          '中青二课',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _loginZq2ke,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.bannerSecondClass,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('登录中青二课'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          headerDivider,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: ScheduleGridMetrics.headerHeight,
            child: headerBar,
          ),
        ],
      );
    }

    final unit = data?.unitLabel ?? '学分';
    final groups = data?.groups ?? const <SecondClassGroup>[];
    final records = data?.records ?? const <SecondClassRecord>[];
    final declarations = data?.declarations ?? const <SecondClassDeclaration>[];

    // Collect distinct source filter options present in records
    final sourceOptions = <String>[];
    for (final r in records) {
      final label = r.sourceGroupLabel;
      if (label.isNotEmpty && !sourceOptions.contains(label)) {
        sourceOptions.add(label);
      }
    }
    final activeSource =
        sourceOptions.contains(_selectedSource) ? _selectedSource : '';
    final filteredRecords = activeSource.isEmpty
        ? records
        : records.where((r) => r.sourceGroupLabel == activeSource).toList();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: ScheduleGridMetrics.headerHeight + 0.8,
          child: ShuichiRefreshWrapper(
            onRefresh: c.syncSecondClass,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                14,
                14,
                14,
                AppTheme.dockBottomClearance(context),
              ),
              children: [
                // 1. Unified 172px Second Class Hero Banner with Liquid Glass rim
                Container(
                  constraints:
                      const BoxConstraints(minHeight: AppTheme.heroBannerHeight),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.bannerSecondClass,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            AppTheme.bannerSecondClass.withValues(alpha: 0.26),
                        blurRadius: 18,
                        spreadRadius: -3,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '已获得$unit',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withValues(alpha: 0.82),
                            ),
                          ),
                          const Spacer(),
                          Material(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              onTap: () => _openPortal(
                                url: JwxtConstants.zq2keMineUrl,
                                title: '中青二课',
                              ),
                              borderRadius: BorderRadius.circular(10),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.person_outline_rounded,
                                      size: 13.5,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      '我的',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _fmtScore(data?.totalScore ?? 0),
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.8,
                              height: 1.05,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '/ ${_fmtScore(data?.effectiveTargetScore ?? 5)} $unit',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Colors.white.withValues(alpha: 0.78),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if ((data?.invalidScore ?? 0) > 0) ...[
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '无效 ${_fmtScore(data!.invalidScore)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: data?.progress ?? 0,
                          minHeight: 5,
                          backgroundColor: Colors.white.withValues(alpha: 0.22),
                          valueColor: const AlwaysStoppedAnimation(Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: Row(
                    children: [
                      Expanded(
                        child: _BannerActionButton(
                          icon: Icons.upload_file_rounded,
                          label: '项目申报',
                          onTap: () => _openPortal(
                            url: JwxtConstants.zq2keProjectReportUrl,
                            title: '项目申报',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BannerActionButton(
                          icon: Icons.qr_code_scanner_rounded,
                          label: '活动签到',
                          onTap: () => _openPortal(
                            url: JwxtConstants.zq2keSignInUrl,
                            title: '活动签到',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BannerActionButton(
                          icon: Icons.explore_outlined,
                          label: '校内活动',
                          onTap: () => _openPortal(
                            url: JwxtConstants.zq2keWebUrl,
                            title: '中青二课',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (error != null) ...[
            const SizedBox(height: 10),
            Card(
              color: Colors.orange.shade50,
              child: ListTile(
                dense: true,
                leading: Icon(Icons.info_outline, color: Colors.orange.shade800),
                title: Text(
                  error,
                  style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900),
                ),
                trailing: TextButton(
                  onPressed: _loginZq2ke,
                  child: const Text('重登'),
                ),
              ),
            ),
          ],

          // 2. Grouped 必修 / 选修 Credit Cards (tap group or sub-category for score sources!)
          if (groups.isNotEmpty) ...[
            const SizedBox(height: 14),
            ...groups.map((g) {
              final accent = _accentForGroup(g.name);
              final isRequired = g.isRequiredGroup;
              final isElective = g.isElectiveGroup;
              final groupMet = g.isMet;
              final groupTarget = g.effectiveRequiredScore;
              final groupScoreText = isRequired
                  ? '${_fmtScore(g.score)} $unit'
                  : (groupTarget > 0
                      ? '${_fmtScore(g.score)} / ${_fmtScore(groupTarget)}'
                      : '${_fmtScore(g.score)} $unit');
              final String badgeText;
              if (isRequired && g.children.isNotEmpty) {
                badgeText = groupMet
                    ? '已达标'
                    : '${g.metChildrenCount}/${g.children.length} 项达标';
              } else if (isElective) {
                badgeText = groupMet ? '已达标' : '${g.percent}%';
              } else {
                badgeText = groupTarget > 0 ? '${g.percent}%' : '明细';
              }
              final badgeColor =
                  groupMet ? const Color(0xFF15803D) : accent;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openCategoryDetail(
                            group: g,
                            allRecords: records,
                            unitLabel: unit,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Container(
                                  width: 4,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  g.name,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  groupScoreText,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.11),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    badgeText,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: Colors.black38,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: g.progress,
                            minHeight: 5,
                            backgroundColor: accent.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation(accent),
                          ),
                        ),
                        if (g.children.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ...List.generate(g.children.length, (i) {
                            final item = g.children[i];
                            final childTarget = g.childTargetScore(item);
                            final met = g.isChildMet(item);
                            return Column(
                              children: [
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: Colors.black.withValues(alpha: 0.05),
                                  ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => _openCategoryDetail(
                                    group: g,
                                    child: item,
                                    allRecords: records,
                                    unitLabel: unit,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                      horizontal: 2,
                                    ),
                                    child: Row(
                                      children: [
                                        if (isRequired && met)
                                          const Icon(
                                            Icons.check_circle_rounded,
                                            size: 14,
                                            color: Color(0xFF15803D),
                                          )
                                        else
                                          Container(
                                            width: 6,
                                            height: 6,
                                            margin: EdgeInsets.symmetric(
                                              horizontal: isRequired ? 4 : 0,
                                            ),
                                            decoration: BoxDecoration(
                                              color: met
                                                  ? accent
                                                  : Colors.black26,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _fmtScore(item.score),
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: isRequired && met
                                                ? const Color(0xFF15803D)
                                                : (met
                                                    ? accent
                                                    : Colors.black87),
                                          ),
                                        ),
                                        if (childTarget > 0)
                                          Text(
                                            ' / ${_fmtScore(childTarget)}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: Colors.black45,
                                            ),
                                          ),
                                        const SizedBox(width: 2),
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 16,
                                          color: Colors.black26,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],

          // 3. Switchable 学分明细 | 申报记录 (Liquid Glass Segmented Control)
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: LiquidSegmentedControl(
                  height: 34,
                  compact: true,
                  accentColor: AppTheme.bannerSecondClass,
                  selectedIndex: _recordTab,
                  items: [
                    LiquidSegmentItem(label: '学分明细 (${records.length})'),
                    LiquidSegmentItem(label: '申报记录 (${declarations.length})'),
                  ],
                  onChanged: (idx) => setState(() => _recordTab = idx),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: () => _openPortal(
                  url: _recordTab == 0
                      ? JwxtConstants.zq2kePointsListUrl
                      : JwxtConstants.zq2keProjectRecordUrl,
                  title: _recordTab == 0 ? '获得学分' : '申报记录',
                ),
                child: const Text('网页'),
              ),
            ],
          ),

          if (_recordTab == 0) ...[
            if (sourceOptions.length > 1) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('全部来源',
                            style: TextStyle(fontSize: 12)),
                        selected: activeSource.isEmpty,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _selectedSource = ''),
                      ),
                    ),
                    ...sourceOptions.map(
                      (src) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(src, style: const TextStyle(fontSize: 12)),
                          selected: activeSource == src,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setState(() => _selectedSource = src),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (filteredRecords.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Text('暂无学分明细',
                        style: TextStyle(color: Colors.black45)),
                  ),
                ),
              )
            else
              ...filteredRecords.map(
                (rec) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CreditRecordCard(
                    record: rec,
                    unitLabel: unit,
                    accent: rec.category.contains('选修')
                        ? AppTheme.bannerExams
                        : primary,
                  ),
                ),
              ),
          ] else ...[
            const SizedBox(height: 8),
            if (declarations.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Text('暂无申报记录',
                          style: TextStyle(color: Colors.black45)),
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        onPressed: () => _openPortal(
                          url: JwxtConstants.zq2keProjectReportUrl,
                          title: '项目申报',
                        ),
                        child: const Text('去申报项目'),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...declarations.map((d) {
                final statusColor = d.status.contains('通过')
                    ? const Color(0xFF15803D)
                    : (d.status.contains('驳回') || d.status.contains('撤回')
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFD97706));
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  d.projectName,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (d.rewardName.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    d.rewardName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.black54,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (d.category.isNotEmpty) d.category,
                                    if (d.date.isNotEmpty) d.date,
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  d.status,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                              if (d.score > 0) ...[
                                const SizedBox(height: 5),
                                Text(
                                  '+${_fmtScore(d.score)}$unit',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
          ],
        ],
      ),
        ),
      ),
      headerDivider,
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: ScheduleGridMetrics.headerHeight,
        child: headerBar,
      ),
      ],
    );
  }
}

/// Native detail screen for a specific 中青二课 category (`必修`/`选修` or sub-category),
/// showing the flat solid-color score banner, `来源` filter chips, and every score source record.
class _SecondClassCategoryDetailScreen extends StatefulWidget {
  final AppController controller;
  final String categoryId;
  final String badgeLabel;
  final double score;
  final double requiredScore;
  final double invalidCredit;
  final bool? qualified;
  final String? ruleHint;
  final String unitLabel;
  final Color bannerColor;
  final List<SecondClassRecord> initialRecords;

  const _SecondClassCategoryDetailScreen({
    required this.controller,
    required this.categoryId,
    required this.badgeLabel,
    required this.score,
    required this.requiredScore,
    required this.invalidCredit,
    required this.qualified,
    this.ruleHint,
    required this.unitLabel,
    required this.bannerColor,
    required this.initialRecords,
  });

  @override
  State<_SecondClassCategoryDetailScreen> createState() =>
      _SecondClassCategoryDetailScreenState();
}

class _SecondClassCategoryDetailScreenState
    extends State<_SecondClassCategoryDetailScreen> {
  late List<SecondClassRecord> _records;
  bool _loading = false;
  String _selectedSource = '';

  @override
  void initState() {
    super.initState();
    _records = List<SecondClassRecord>.from(widget.initialRecords);
    if (!widget.controller.isDemoMode && widget.categoryId.isNotEmpty) {
      _refreshLive();
    }
  }

  Future<void> _refreshLive() async {
    if (widget.controller.isDemoMode || widget.categoryId.isEmpty) return;
    setState(() => _loading = true);
    final fresh = await widget.controller.fetchSecondClassCategoryRecords(
      categoryId: widget.categoryId,
    );
    if (!mounted) return;
    setState(() {
      if (fresh != null) {
        _records = fresh;
      }
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unitLabel;
    final sourceOptions = <String>[];
    for (final r in _records) {
      final label = r.sourceGroupLabel;
      if (label.isNotEmpty && !sourceOptions.contains(label)) {
        sourceOptions.add(label);
      }
    }
    final activeSource =
        sourceOptions.contains(_selectedSource) ? _selectedSource : '';
    final visible = activeSource.isEmpty
        ? _records
        : _records.where((r) => r.sourceGroupLabel == activeSource).toList();

    final met = widget.qualified ??
        (widget.requiredScore > 0
            ? widget.score >= widget.requiredScore
            : widget.score >= 0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('学分明细'),
        actions: [
          if (!widget.controller.isDemoMode && widget.categoryId.isNotEmpty)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : _refreshLive,
              icon: _loading
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
            ),
        ],
      ),
      body: ShuichiRefreshWrapper(
        onRefresh: _refreshLive,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(14),
          children: [
            // Flat Solid-Color Category Score Banner (no gradient)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: widget.bannerColor,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: widget.bannerColor.withValues(alpha: 0.2),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.badgeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (widget.requiredScore > 0 || widget.ruleHint != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            widget.requiredScore > 0
                                ? (met
                                    ? '已达标'
                                    : (widget.ruleHint ??
                                        '最低要求 ${_fmtScore(widget.requiredScore)} $unit'))
                                : widget.ruleHint!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _fmtScore(widget.score),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.requiredScore > 0
                            ? '/ ${_fmtScore(widget.requiredScore)} $unit'
                            : unit,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_records.length} 条来源',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (widget.invalidCredit > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '无效$unit：${_fmtScore(widget.invalidCredit)}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            if (sourceOptions.isNotEmpty) ...[
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('全部 (${_records.length})',
                            style: const TextStyle(fontSize: 12)),
                        selected: activeSource.isEmpty,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _selectedSource = ''),
                      ),
                    ),
                    ...sourceOptions.map(
                      (src) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(src, style: const TextStyle(fontSize: 12)),
                          selected: activeSource == src,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setState(() => _selectedSource = src),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            if (_loading && visible.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (visible.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 36,
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 40, color: Colors.grey.shade400),
                      const SizedBox(height: 8),
                      const Text(
                        '暂无该分类学分来源记录',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...visible.map(
                (rec) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CreditRecordCard(
                    record: rec,
                    unitLabel: unit,
                    accent: widget.bannerColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CreditRecordCard extends StatelessWidget {
  final SecondClassRecord record;
  final String unitLabel;
  final Color accent;

  const _CreditRecordCard({
    required this.record,
    required this.unitLabel,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final hasSource = record.source.isNotEmpty;
    final headline = hasSource ? record.source : record.title;
    final showTitle = hasSource && record.title.isNotEmpty && record.title != headline;
    final scoreColor =
        record.isAddition ? accent : const Color(0xFFD32F2F);
    final sign = record.isAddition ? '+' : '-';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    headline,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '$sign${_fmtScore(record.score)}$unitLabel',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: scoreColor,
                  ),
                ),
              ],
            ),
            if (record.category.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                record.category,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
            if (showTitle) ...[
              const SizedBox(height: 3),
              Text(
                record.title,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Colors.black54,
                ),
              ),
            ],
            if (record.remark.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                record.remark,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.black45,
                ),
              ),
            ],
            if (record.date.isNotEmpty || record.invalidCredit > 0) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (record.date.isNotEmpty)
                    Text(
                      record.date,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.black45,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  const Spacer(),
                  if (record.invalidCredit > 0)
                    Text(
                      '无效$unitLabel：$sign${_fmtScore(record.invalidCredit)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black45,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BannerActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _BannerActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: Colors.white),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
