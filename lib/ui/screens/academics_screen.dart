import 'package:flutter/material.dart';

import '../../state/app_controller.dart';
import '../widgets/shuichi_hub_button.dart';
import 'exams_screen.dart';
import 'grades_screen.dart';
import 'timetable_screen.dart';

/// Unified "学业" screen merging Grades (成绩) and Exams (考试)
/// with smooth left/right swipe switching (`PageView`).
class AcademicsScreen extends StatefulWidget {
  final AppController controller;

  const AcademicsScreen({super.key, required this.controller});

  @override
  State<AcademicsScreen> createState() => _AcademicsScreenState();
}

class _AcademicsScreenState extends State<AcademicsScreen> {
  int _segment = 0; // 0 = 成绩, 1 = 考试
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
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
        duration: const Duration(milliseconds: 240),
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

    return Column(
      children: [
        // Exact 44px Header Bar (pixel-aligned 0.0px drift across all 5 tabs)
        Container(
          height: ScheduleGridMetrics.headerHeight,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: SegmentedButton<int>(
                    segments: [
                      const ButtonSegment(
                        value: 0,
                        icon: Icon(Icons.school_outlined, size: 15),
                        label: Text('成绩', style: TextStyle(fontSize: 12.5)),
                      ),
                      ButtonSegment(
                        value: 1,
                        icon: const Icon(Icons.event_note_outlined, size: 15),
                        label: Text(
                          upcomingCount > 0 ? '考试 ($upcomingCount)' : '考试',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                    selected: {_segment},
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 10),
                      ),
                    ),
                    onSelectionChanged: (v) => _selectSegment(v.first),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ShuichiHubButton(controller: c),
            ],
          ),
        ),
        Container(height: 1, color: Colors.black.withValues(alpha: 0.06)),
        Expanded(
          child: PageView(
            controller: _pageController,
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
      ],
    );
  }
}
