import 'package:flutter/material.dart';

import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/interactive_page_view.dart';
import '../widgets/shuichi_hub_button.dart';
import 'exams_screen.dart';
import 'grades_screen.dart';
import 'timetable_screen.dart';

/// Unified "学业" screen merging Grades (成绩) and Exams (考试)
/// with live PageView-linked Liquid Glass sliding segmented control.
class AcademicsScreen extends StatefulWidget {
  final AppController controller;

  const AcademicsScreen({super.key, required this.controller});

  @override
  State<AcademicsScreen> createState() => _AcademicsScreenState();
}

class _AcademicsScreenState extends State<AcademicsScreen> {
  int _segment = 0; // 0 = 成绩, 1 = 考试
  late final InteractivePageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = InteractivePageController(initialPage: 0);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _selectSegment(int index) {
    setState(() => _segment = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final now = DateTime.now();
    final upcomingCount = c.exams.where((e) => !e.isFinished(now)).length +
        c.cetData.exams.where((e) => !e.isFinished(now)).length;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: ScheduleGridMetrics.headerHeight + 0.8,
          child: PageView(
            controller: _pageController,
            physics: InteractivePageScrollPhysics(controller: _pageController),
            onPageChanged: (page) {
              if (_segment != page) {
                setState(() => _segment = page);
              }
            },
            children: [
              GradesScreen(controller: c),
              ExamsScreen(controller: c),
            ],
          ),
        ),
        // Divider right below 44px header
        Positioned(
          top: ScheduleGridMetrics.headerHeight,
          left: 0,
          right: 0,
          height: 0.8,
          child: ColoredBox(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
          ),
        ),
        // Paint header bar LAST so dragged `水池标` & segmented droplet float above page
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: ScheduleGridMetrics.headerHeight,
          child: Container(
            height: ScheduleGridMetrics.headerHeight,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: LiquidSegmentedControl(
                    height: 32,
                    pageController: _pageController,
                    selectedIndex: _segment,
                    items: [
                      const LiquidSegmentItem(
                        label: '成绩',
                        icon: Icons.school_outlined,
                      ),
                      LiquidSegmentItem(
                        label:
                            upcomingCount > 0 ? '考试 ($upcomingCount)' : '考试',
                        icon: Icons.event_note_outlined,
                      ),
                    ],
                    onChanged: _selectSegment,
                  ),
                ),
                const SizedBox(width: 10),
                ShuichiHubButton(controller: c),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
