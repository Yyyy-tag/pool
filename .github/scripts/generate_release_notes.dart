import 'dart:convert';
import 'dart:io';

/// Generates ultra-concise single-line Chinese GitHub Release notes listing
/// only the main updates between the previous `v*` tag and the target tag.
///
/// Usage:
///   dart run .github/scripts/generate_release_notes.dart \
///     --tag v2.1.25 --repo Yyyy-tag/pool --out dist/RELEASE_NOTES.md
void main(List<String> args) {
  final opts = _parseArgs(args);
  final tag = opts['tag'] ?? '';
  if (tag.isEmpty) {
    stderr.writeln('Missing required --tag argument');
    exitCode = 2;
    return;
  }
  final outPath = opts['out'] ?? '';
  final notes = _buildNotes(tag: tag);

  if (outPath.isNotEmpty) {
    final outFile = File(outPath);
    outFile.parent.createSync(recursive: true);
    outFile.writeAsStringSync(notes);
  } else {
    stdout.write(notes);
  }
}

Map<String, String> _parseArgs(List<String> args) {
  final map = <String, String>{};
  for (int i = 0; i < args.length; i++) {
    final a = args[i];
    if (a.startsWith('--') && i + 1 < args.length) {
      map[a.substring(2)] = args[++i];
    }
  }
  return map;
}

String _runGit(List<String> args) {
  final res = Process.runSync(
    'git',
    args,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (res.exitCode != 0) return '';
  return (res.stdout ?? '').toString().trim();
}

(int, int, int, String) _parseSemver(String tag) {
  final clean = tag.trim().replaceFirst(RegExp(r'^[vV]'), '');
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)(.*)$').firstMatch(clean);
  if (m == null) return (0, 0, 0, clean);
  return (
    int.tryParse(m.group(1)!) ?? 0,
    int.tryParse(m.group(2)!) ?? 0,
    int.tryParse(m.group(3)!) ?? 0,
    m.group(4) ?? '',
  );
}

int _compareSemver(String a, String b) {
  final pa = _parseSemver(a);
  final pb = _parseSemver(b);
  if (pa.$1 != pb.$1) return pa.$1.compareTo(pb.$1);
  if (pa.$2 != pb.$2) return pa.$2.compareTo(pb.$2);
  if (pa.$3 != pb.$3) return pa.$3.compareTo(pb.$3);
  return pa.$4.compareTo(pb.$4);
}

String _findPreviousTag(String targetTag) {
  final anc = _runGit(['describe', '--tags', '--abbrev=0', '$targetTag^']);
  if (anc.isNotEmpty && anc != targetTag) return anc;

  final raw = _runGit(['tag', '--list', 'v*']);
  final tags = raw
      .split(RegExp(r'\r?\n'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty && e != targetTag)
      .toList();
  final older = tags.where((t) => _compareSemver(t, targetTag) < 0).toList()
    ..sort((a, b) => _compareSemver(b, a));
  return older.isNotEmpty ? older.first : '';
}

final List<(RegExp, String)> _phraseMap = [
  (RegExp(r'\bin-app APK updater\b', caseSensitive: false), '应用内直下更新与自动安装'),
  (RegExp(r'\bhub unread dot\b', caseSensitive: false), '右上角「池」未读红点提醒'),
  (RegExp(r'\bfloating toast\b', caseSensitive: false), '顶部轻量化悬浮提示'),
  (RegExp(r'\bempty-room race fix\b', caseSensitive: false), '修复空教室快切日期时段竞态问题'),
  (RegExp(r'\bempty-room\b', caseSensitive: false), '空教室查询体验'),
  (RegExp(r'\bdashboard device dedup\b', caseSensitive: false), '后台看板设备统计去重'),
  (RegExp(r'\bhaptic week slider\b', caseSensitive: false), '课表与空教室微震滑动条切周'),
  (RegExp(r'\bcold start\b', caseSensitive: false), '冷启动流畅度优化'),
  (RegExp(r'\bAPK size\b', caseSensitive: false), '安装包体积压缩优化'),
];

String _polishLine(String raw) {
  var s = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  s = s.replaceFirst(RegExp(r'^[-*•·\s]+'), '');
  s = s.replaceFirst(
    RegExp(
      r'^(feat|fix|perf|refactor|chore|docs|ci|style|test)(\([^)]*\))?:\s*',
      caseSensitive: false,
    ),
    '',
  );
  // Strip markdown emphasis / backticks for clean plain display in both GitHub & App
  s = s.replaceAll(RegExp(r'\*\*([^*]+)\*\*'), r'$1');
  s = s.replaceAll('`', '');
  for (final (pat, zh) in _phraseMap) {
    s = s.replaceAll(pat, zh);
  }
  s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  // Keep each highlight to one crisp clause (strip parenthetical implementation essays)
  s = s.replaceAll(RegExp(r'[（(][^）)]{18,}[）)]'), '').trim();
  s = s.replaceFirst(RegExp(r'[。；;，,]+$'), '').trim();
  return s;
}

int _priorityForPrefix(String prefix) {
  switch (prefix.toLowerCase()) {
    case 'feat':
      return 0;
    case 'fix':
      return 1;
    case 'perf':
      return 2;
    case 'refactor':
      return 3;
    default:
      return 4;
  }
}

bool _isMinorMaintenanceCommit(String prefix, String subject) {
  final pref = prefix.toLowerCase();
  if (pref == 'ci' || pref == 'docs' || pref == 'test' || pref == 'style') {
    return true;
  }
  if (pref == 'chore' && !subject.contains('发布') && !subject.contains('更新')) {
    return true;
  }
  return false;
}

String _buildNotes({required String tag}) {
  final prevTag = _findPreviousTag(tag);
  final revRange = prevTag.isNotEmpty ? '$prevTag..$tag' : tag;

  // Prefer explicit `[release-summary]` bullets on the release tip commit when present.
  final tipBody = _runGit(['log', '-1', '--pretty=format:%b', tag]);
  final summaryIdx = tipBody.indexOf('[release-summary]');
  if (summaryIdx >= 0) {
    final summaryBlock =
        tipBody.substring(summaryIdx + '[release-summary]'.length).trim();
    final lines = <String>[];
    final seen = <String>{};
    for (final rawLine in summaryBlock.split(RegExp(r'\r?\n'))) {
      final t = rawLine.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final item = _polishLine(t);
      if (item.length < 2) continue;
      if (seen.add(item.toLowerCase())) {
        lines.add('- $item');
        if (lines.length >= 8) break;
      }
    }
    if (lines.isNotEmpty) {
      return '${lines.join('\n')}\n';
    }
  }

  final rawLog = _runGit(
    ['log', '--no-merges', '--pretty=format:%s%x1f%b%x1e', revRange],
  );
  final prioritized = <({int prio, String text})>[];
  final fallback = <String>[];
  final seen = <String>{};

  for (final rec in rawLog.split('\x1e')) {
    final trimmed = rec.trim();
    if (trimmed.isEmpty) continue;
    final sepIdx = trimmed.indexOf('\x1f');
    final subject =
        (sepIdx >= 0 ? trimmed.substring(0, sepIdx) : trimmed).trim();
    final body = sepIdx >= 0 ? trimmed.substring(sepIdx + 1).trim() : '';
    if (subject.isEmpty) continue;

    final mPref =
        RegExp(r'^([a-zA-Z]+)(?:\([^)]*\))?:\s*(.+)$').firstMatch(subject);
    final prefix = mPref?.group(1) ?? '';
    final subjectClean = mPref?.group(2) ?? subject;

    final bodyBullets = body
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => RegExp(r'^[-*•]\s+\S+').hasMatch(l))
        .toList();

    final candidates = bodyBullets.isNotEmpty
        ? bodyBullets
        : subjectClean
            .split(RegExp(r'\s*[,;，；、]\s*'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

    final isMinor = _isMinorMaintenanceCommit(prefix, subjectClean);
    final prio = _priorityForPrefix(prefix);

    for (final rawItem in candidates) {
      final item = _polishLine(rawItem);
      if (item.length < 2) continue;
      if (!seen.add(item.toLowerCase())) continue;
      if (isMinor) {
        fallback.add(item);
      } else {
        prioritized.add((prio: prio, text: item));
      }
    }
  }

  prioritized.sort((a, b) => a.prio.compareTo(b.prio));
  final finalItems = prioritized.isNotEmpty
      ? prioritized.map((e) => e.text).take(8).toList()
      : fallback.take(6).toList();

  if (finalItems.isEmpty) {
    return '- 常规体验优化与问题修复\n';
  }
  return '${finalItems.map((e) => '- $e').join('\n')}\n';
}
