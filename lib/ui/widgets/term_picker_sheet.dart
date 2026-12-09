import 'package:flutter/material.dart';

import '../../core/constants.dart';

Future<AcademicTerm?> showTermPickerSheet(
  BuildContext context, {
  required AcademicTerm current,
  int? enrollmentYear,
  bool includeAllOption = false,
}) {
  final def = JwxtConstants.defaultTermForDate(DateTime.now());
  final activeDefault = AcademicTerm(xnm: def.xnm, xqm: def.xqm);
  final terms = <AcademicTerm>[
    if (includeAllOption) const AcademicTerm(xnm: '', xqm: ''),
    ...JwxtConstants.availableTerms(enrollmentYear: enrollmentYear),
  ];

  return showModalBottomSheet<AcademicTerm>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      final primary = Theme.of(context).colorScheme.primary;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  '选择学期',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: terms.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final term = terms[index];
                    final selected = term == current;
                    final isCurrentDefault = term == activeDefault;
                    final title =
                        term.gradeDisplayName(enrollmentYear: enrollmentYear);
                    final showSubtitle =
                        term.xnm.isNotEmpty && title != term.displayName;

                    return ListTile(
                      dense: true,
                      title: Row(
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  selected ? FontWeight.w800 : FontWeight.w600,
                              color: selected ? primary : Colors.black87,
                            ),
                          ),
                          if (isCurrentDefault) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '当前',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: showSubtitle
                          ? Text(
                              term.displayName,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Colors.black45,
                              ),
                            )
                          : null,
                      trailing: selected
                          ? Icon(Icons.check_circle_rounded, color: primary)
                          : null,
                      onTap: () => Navigator.of(context).pop(term),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
}
