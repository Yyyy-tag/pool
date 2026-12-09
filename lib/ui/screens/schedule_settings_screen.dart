import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../widgets/calendar_webview_crawler.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/zoom_image_viewer.dart';
import 'school_calendar_webview_screen.dart';

/// Unified schedule & school calendar screen with left/right swipeable `PageView` tabs:
/// - Left (`0` / 作息时间): Built-in presets (冬季/夏季作息), persistent custom presets,
///   and editable 11-period schedule.
/// - Right (`1` / 学校校历): Native cached school calendar gallery scraped from
///   `https://jiaowu.hbwe.edu.cn/xl.htm` (per-year Spring & Autumn images), with year
///   filter chips, pinch-to-zoom viewer, pull-to-refresh, and WebView capture fallback.
class ScheduleSettingsScreen extends StatefulWidget {
  final AppController controller;
  final int initialTab;

  const ScheduleSettingsScreen({
    super.key,
    required this.controller,
    this.initialTab = 0,
  });

  @override
  State<ScheduleSettingsScreen> createState() => _ScheduleSettingsScreenState();
}

class _ScheduleSettingsScreenState extends State<ScheduleSettingsScreen> {
  late int _tabIndex; // 0 = 作息时间, 1 = 学校校历
  late final PageController _pageController;
  final Set<String> _expandedYears = {};

  // Background real-WebView crawler state (replaces blocked Dio scraper!)
  bool _crawlingCalendars = false;
  bool _crawlForce = false;
  int _crawlRunId = 0;
  String _crawlStatus = '';

  ScheduleConfig get _cfg => widget.controller.scheduleConfig;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 1);
    _pageController = PageController(initialPage: _tabIndex);
    if (_tabIndex == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !widget.controller.isDemoMode &&
            widget.controller.schoolCalendars.isEmpty) {
          _startAutoCalendarCrawl(force: false);
        }
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _startAutoCalendarCrawl({required bool force}) {
    if (widget.controller.isDemoMode || _crawlingCalendars) return;
    setState(() {
      _crawlingCalendars = true;
      _crawlForce = force;
      _crawlRunId++;
      _crawlStatus = '正在连接校历官网...';
    });
  }

  void _selectTab(int index) {
    if (_tabIndex == index) return;
    setState(() => _tabIndex = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    if (index == 1 &&
        !widget.controller.isDemoMode &&
        widget.controller.schoolCalendars.isEmpty) {
      _startAutoCalendarCrawl(force: false);
    }
  }

  TimeOfDay _parseTod(String hhmm) {
    final parts = hhmm.split(':');
    return TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: int.tryParse(parts[1]) ?? 0,
    );
  }

  String _formatTod(TimeOfDay tod) =>
      '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';

  Future<void> _createNewPreset() async {
    final nameCtrl = TextEditingController(
      text: '自定义${_cfg.customPresets.length + 1}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('新建作息预设', style: TextStyle(fontSize: 17)),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '预设名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, nameCtrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null) return;
    await widget.controller.saveCustomPreset(
      name: name.isEmpty ? '自定义${_cfg.customPresets.length + 1}' : name,
      periods: List<ClassPeriodTime>.from(_cfg.periods),
    );
    if (mounted) setState(() {});
  }

  Future<void> _renameOrDeletePreset(SchedulePreset preset) async {
    final nameCtrl = TextEditingController(text: preset.name);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('编辑预设', style: TextStyle(fontSize: 17)),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '预设名称'),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('删除'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    final newName = nameCtrl.text.trim();
    nameCtrl.dispose();

    if (action == 'delete') {
      await widget.controller.deleteCustomPreset(preset.id);
      if (mounted) setState(() {});
    } else if (action == 'save' && newName.isNotEmpty) {
      await widget.controller.saveCustomPreset(
        id: preset.id,
        name: newName,
        periods: preset.periods,
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _editPeriod(int index) async {
    final periods = List<ClassPeriodTime>.from(_cfg.periods);
    final p = periods[index];

    final start = await showTimePicker(
      context: context,
      initialTime: _parseTod(p.start),
      helpText: '第 ${p.index} 节上课时间',
    );
    if (start == null || !mounted) return;

    final startMin = start.hour * 60 + start.minute;
    final suggestedEndMin = startMin + 45;
    final end = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (suggestedEndMin ~/ 60) % 24,
        minute: suggestedEndMin % 60,
      ),
      helpText: '第 ${p.index} 节下课时间',
    );
    if (end == null || !mounted) return;

    periods[index] = p.copyWith(
      start: _formatTod(start),
      end: _formatTod(end),
    );

    final activeCustom = _cfg.activeCustomPreset;
    if (activeCustom != null) {
      await widget.controller.saveCustomPreset(
        id: activeCustom.id,
        name: activeCustom.name,
        periods: periods,
      );
    } else {
      await widget.controller.saveCustomPreset(
        name: '自定义${_cfg.customPresets.length + 1}',
        periods: periods,
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _quickBatchCustom() async {
    final periods = _cfg.periods;
    int morning = periods[0].startMinutes;
    int noon = periods[4].startMinutes;
    int afternoon = periods[5].startMinutes;
    int evening = periods[9].startMinutes;

    String fmt(int m) =>
        '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          Future<void> pick(
            String title,
            int current,
            ValueChanged<int> onSet,
          ) async {
            final res = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
              helpText: title,
            );
            if (res != null) {
              setLocal(() => onSet(res.hour * 60 + res.minute));
            }
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('按规则生成作息', style: TextStyle(fontSize: 17)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  dense: true,
                  title: const Text('上午第 1 节'),
                  trailing: Text(fmt(morning),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => pick('上午第 1 节', morning, (v) => morning = v),
                ),
                ListTile(
                  dense: true,
                  title: const Text('午间第 5 节'),
                  trailing: Text(fmt(noon),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => pick('第 5 节', noon, (v) => noon = v),
                ),
                ListTile(
                  dense: true,
                  title: const Text('下午第 6 节'),
                  trailing: Text(fmt(afternoon),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () =>
                      pick('下午第 6 节', afternoon, (v) => afternoon = v),
                ),
                ListTile(
                  dense: true,
                  title: const Text('晚自习第 10 节'),
                  trailing: Text(fmt(evening),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => pick('晚自习第 10 节', evening, (v) => evening = v),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('保存为预设'),
              ),
            ],
          );
        },
      ),
    );

    if (apply == true) {
      final generated = ScheduleConfig.buildFromStarts(
        morningStartMin: morning,
        noonStartMin: noon,
        afternoonStartMin: afternoon,
        eveningStartMin: evening,
      );
      final activeCustom = _cfg.activeCustomPreset;
      await widget.controller.saveCustomPreset(
        id: activeCustom?.id,
        name: activeCustom?.name ?? '自定义${_cfg.customPresets.length + 1}',
        periods: generated,
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _openCalendarWebCapture() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SchoolCalendarWebViewScreen(controller: widget.controller),
      ),
    );
  }

  String _sectionTag(int periodIndex) {
    if (periodIndex <= 4) return '上午';
    if (periodIndex == 5) return '午休 / 第5节';
    if (periodIndex <= 9) return '下午';
    return '晚自习';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final cfg = _cfg;
        final calendars = widget.controller.schoolCalendars;
        final loadingCal =
            _crawlingCalendars || widget.controller.loadingCalendars;

        return Scaffold(
          appBar: AppBar(
            title: const Text('作息与校历'),
            actions: [
              if (_tabIndex == 0)
                TextButton.icon(
                  onPressed: _quickBatchCustom,
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                  label: const Text('快捷生成'),
                )
              else ...[
                IconButton(
                  tooltip: '校历官网',
                  icon: const Icon(Icons.public_rounded, size: 20),
                  onPressed: _openCalendarWebCapture,
                ),
                IconButton(
                  tooltip: '刷新校历',
                  icon: loadingCal
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 21),
                  onPressed: loadingCal
                      ? null
                      : () => _startAutoCalendarCrawl(force: true),
                ),
              ],
            ],
          ),
          body: Stack(
            children: [
              Column(
                children: [
                  // Side-by-side Segmented Switch (synchronized with swipeable PageView)
                  Container(
                    width: double.infinity,
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: SizedBox(
                      height: 36,
                      child: SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(
                            value: 0,
                            icon: Icon(Icons.access_time_rounded, size: 15),
                            label:
                                Text('作息时间', style: TextStyle(fontSize: 13)),
                          ),
                          ButtonSegment(
                            value: 1,
                            icon:
                                Icon(Icons.calendar_month_outlined, size: 15),
                            label:
                                Text('学校校历', style: TextStyle(fontSize: 13)),
                          ),
                        ],
                        selected: {_tabIndex},
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onSelectionChanged: (v) => _selectTab(v.first),
                      ),
                    ),
                  ),
                  Container(
                    height: 1,
                    color: Colors.black.withValues(alpha: 0.06),
                  ),
                  Expanded(
                    child: PageView(
                      key: const ValueKey('schedule_calendar_pager'),
                      controller: _pageController,
                      onPageChanged: (page) {
                        if (_tabIndex != page) {
                          setState(() => _tabIndex = page);
                          if (page == 1 &&
                              !widget.controller.isDemoMode &&
                              widget.controller.schoolCalendars.isEmpty) {
                            _startAutoCalendarCrawl(force: false);
                          }
                        }
                      },
                      children: [
                        _buildScheduleTab(context, cfg),
                        _buildCalendarTab(context, calendars),
                      ],
                    ),
                  ),
                ],
              ),
              if (_crawlingCalendars)
                CalendarWebViewCrawler(
                  key: ValueKey('cal_crawler_$_crawlRunId'),
                  controller: widget.controller,
                  forceRefresh: _crawlForce,
                  onStatusChanged: (s) {
                    if (mounted) setState(() => _crawlStatus = s);
                  },
                  onFinished: () {
                    if (mounted) {
                      setState(() {
                        _crawlingCalendars = false;
                        _crawlStatus = '';
                      });
                    }
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildScheduleTab(BuildContext context, ScheduleConfig cfg) {
    final periods = cfg.periods;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Built-in + Saved Custom Presets
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _PresetPill(
              icon: Icons.ac_unit_rounded,
              label: '冬季作息',
              sub: '14:00 / 19:00',
              selected: cfg.season == ScheduleSeason.winter,
              color: const Color(0xFF1565C0),
              onTap: () =>
                  widget.controller.switchSeason(ScheduleSeason.winter),
            ),
            _PresetPill(
              icon: Icons.wb_sunny_rounded,
              label: '夏季作息',
              sub: '14:30 / 19:30',
              selected: cfg.season == ScheduleSeason.summer,
              color: const Color(0xFFEF6C00),
              onTap: () =>
                  widget.controller.switchSeason(ScheduleSeason.summer),
            ),
            ...cfg.customPresets.map((preset) {
              final selected = cfg.season == ScheduleSeason.custom &&
                  cfg.activePresetId == preset.id;
              return _PresetPill(
                icon: Icons.bookmark_rounded,
                label: preset.name,
                sub: '${preset.periods[5].start} / ${preset.periods[9].start}',
                selected: selected,
                color: const Color(0xFF00897B),
                onTap: () =>
                    widget.controller.activateCustomPreset(preset.id),
                onLongPress: () => _renameOrDeletePreset(preset),
                trailingAction: GestureDetector(
                  onTap: () => _renameOrDeletePreset(preset),
                  child: Icon(
                    Icons.more_horiz_rounded,
                    size: 16,
                    color: selected ? Colors.white70 : Colors.black45,
                  ),
                ),
              );
            }),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 17),
              label: const Text(
                '新建预设',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              onPressed: _createNewPreset,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Editable 11-period schedule
        Card(
          child: Column(
            children: List.generate(periods.length, (i) {
              final p = periods[i];
              final showGroupHeader = i == 0 || i == 4 || i == 5 || i == 9;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showGroupHeader)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 9, 16, 5),
                      color: const Color(0xFFF8FAFC),
                      child: Text(
                        _sectionTag(p.index),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.black45,
                        ),
                      ),
                    ),
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      child: Text(
                        '${p.index}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    title: Text(
                      p.index == 5
                          ? '第 5 节'
                          : (p.index >= 10
                              ? '第 ${p.index} 节（晚自习）'
                              : '第 ${p.index} 节'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${p.start} - ${p.end}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_outlined,
                            size: 15, color: Colors.black38),
                      ],
                    ),
                    onTap: () => _editPeriod(i),
                  ),
                  if (i < periods.length - 1 && !(i == 3 || i == 4 || i == 8))
                    const Divider(height: 1, indent: 54),
                ],
              );
            }),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildCalendarTab(
    BuildContext context,
    List<SchoolCalendarItem> calendars,
  ) {
    final loadingCal = _crawlingCalendars || widget.controller.loadingCalendars;
    final primary = Theme.of(context).colorScheme.primary;

    // Group strictly by canonical academic year (newest first — 1 collapsible card per year!)
    final grouped = <String, List<SchoolCalendarItem>>{};
    for (final c in calendars) {
      grouped.putIfAbsent(c.displayYear, () => []).add(c);
    }
    final yearEntries = grouped.entries.toList();

    return ShuichiRefreshWrapper(
      onRefresh: () async {
        _startAutoCalendarCrawl(force: true);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_crawlingCalendars && yearEntries.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _crawlStatus.isNotEmpty ? _crawlStatus : '正在同步校历...',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (yearEntries.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 28,
                ),
                child: Column(
                  children: [
                    if (loadingCal)
                      const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    else
                      Icon(
                        Icons.calendar_month_outlined,
                        size: 40,
                        color: Colors.grey.shade400,
                      ),
                    const SizedBox(height: 12),
                    Text(
                      loadingCal
                          ? (_crawlStatus.isNotEmpty
                              ? _crawlStatus
                              : '正在自动获取校历...')
                          : '暂无已缓存校历',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.black54,
                      ),
                    ),
                    if (!loadingCal) ...[
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                _startAutoCalendarCrawl(force: true),
                            icon: const Icon(Icons.sync_rounded, size: 17),
                            label: const Text('自动获取'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openCalendarWebCapture,
                            icon: const Icon(Icons.public_rounded, size: 17),
                            label: const Text('官网网页抓取'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            ...yearEntries.map((entry) {
              final yearLabel = entry.key;
              final items = entry.value;
              final isExpanded = yearEntries.length == 1 ||
                  _expandedYears.contains(yearLabel);
              final summaryTag = '${items.length} 张';

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () {
                          setState(() {
                            if (_expandedYears.contains(yearLabel)) {
                              _expandedYears.remove(yearLabel);
                            } else {
                              _expandedYears.add(yearLabel);
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 4,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: primary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  yearLabel,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: primary.withValues(alpha: 0.09),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  summaryTag,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              AnimatedRotation(
                                turns: isExpanded ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: const Icon(
                                  Icons.expand_more_rounded,
                                  size: 20,
                                  color: Colors.black45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ClipRect(
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: isExpanded
                              ? Column(
                                  children: [
                                    for (int idx = 0;
                                        idx < items.length;
                                        idx++) ...[
                                      Divider(
                                        height: 1,
                                        color: Colors.black
                                            .withValues(alpha: 0.06),
                                      ),
                                      _CalendarImagePane(item: items[idx]),
                                    ],
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _CalendarImagePane extends StatelessWidget {
  final SchoolCalendarItem item;

  const _CalendarImagePane({required this.item});

  @override
  Widget build(BuildContext context) {
    final file = File(item.localImagePath);
    final exists = file.existsSync();
    if (!exists) return const SizedBox.shrink();

    return InkWell(
      onTap: () => ZoomImageViewer.open(
        context,
        title: item.displayYear,
        filePath: item.localImagePath,
      ),
      child: Stack(
        children: [
          Image.file(
            file,
            width: double.infinity,
            fit: BoxFit.fitWidth,
          ),
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.zoom_in_rounded,
                size: 16,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final bool selected;
  final Color color;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget? trailingAction;

  const _PresetPill({
    required this.icon,
    required this.label,
    required this.sub,
    required this.selected,
    required this.color,
    required this.onTap,
    this.onLongPress,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: selected ? Colors.white : color),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : Colors.black87,
                    ),
                  ),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: selected ? Colors.white70 : Colors.black45,
                    ),
                  ),
                ],
              ),
              if (trailingAction != null) ...[
                const SizedBox(width: 6),
                trailingAction!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
