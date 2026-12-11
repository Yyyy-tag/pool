import 'dart:io';

/// Generates concise, categorized Chinese GitHub Release notes by comparing the
/// target release tag against the immediately preceding `v*` release tag.
///
/// Usage:
///   dart run .github/scripts/generate_release_notes.dart \
///     --tag v2.1.23 --repo Yyyy-tag/pool --apk dist/shuichi-v2.1.23.apk --out dist/RELEASE_NOTES.md
void main(List<String> args) {
  final opts = _parseArgs(args);
  final tag = opts['tag'] ?? '';
  if (tag.isEmpty) {
    stderr.writeln('Missing required --tag argument');
    exitCode = 2;
    return;
  }
  final repo = opts['repo'] ??
      Platform.environment['GITHUB_REPOSITORY'] ??
      'Yyyy-tag/pool';
  final apkPath = opts['apk'] ?? '';
  final outPath = opts['out'] ?? '';
  final shaPath = opts['sha'] ?? '';

  final notes = _buildNotes(
    tag: tag,
    repo: repo,
    apkFile: apkPath.isNotEmpty ? File(apkPath) : null,
    shaFile: shaPath.isNotEmpty ? File(shaPath) : null,
  );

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
  final res = Process.runSync('git', args);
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

String _classifyItem(String text, {String commitPrefix = ''}) {
  final low = text.toLowerCase();
  final pref = commitPrefix.toLowerCase();
  const fixKeys = [
    'fix',
    'bug',
    'race',
    'crash',
    'conflict',
    'dedup',
    'flash',
    '修复',
    '解决',
    '竞态',
    '闪',
    '冲突',
    '遮挡',
    '异常',
    '去重',
    '防重',
  ];
  const perfKeys = [
    'perf',
    'speed',
    'fast',
    'cold start',
    'jank',
    'size',
    'shrink',
    'compress',
    'cache',
    'smooth',
    '优化',
    '提速',
    '加速',
    '冷启动',
    '掉帧',
    '体积',
    '压缩',
    '缓存',
    '流畅',
  ];
  const featKeys = [
    'feat',
    'add',
    'support',
    'updater',
    'haptic',
    'toast',
    'red dot',
    'slider',
    'heatmap',
    'changelog',
    '新增',
    '支持',
    '添加',
    '上线',
    '震动',
    '红点',
    '应用内',
    '安装器',
    '热力图',
    '滑动条',
    '悬浮',
    '总结',
    '自动',
  ];
  if (pref == 'fix' || fixKeys.any(low.contains)) return 'fix';
  if (pref == 'perf' || perfKeys.any(low.contains)) return 'perf';
  if (pref == 'feat' || featKeys.any(low.contains)) return 'feat';
  return 'other';
}

final List<(RegExp, String)> _phraseMap = [
  (RegExp(r'\bin-app APK updater\b', caseSensitive: false), '应用内直下更新与原生系统安装器'),
  (RegExp(r'\bhub unread dot\b', caseSensitive: false), '右上角「池」未读红点提醒（打开即消）'),
  (RegExp(r'\bfloating toast\b', caseSensitive: false), '轻量化顶部悬浮 Toast 提示'),
  (RegExp(r'\bempty-room race fix\b', caseSensitive: false), '修复空教室快切日期/时段竞态问题'),
  (RegExp(r'\bempty-room\b', caseSensitive: false), '空教室查询与切换体验'),
  (RegExp(r'\bdashboard device dedup\b', caseSensitive: false), '后台看板用户总量统计与设备去重'),
  (RegExp(r'\bhaptic week slider\b', caseSensitive: false), '课表与空教室微震滑动条切周'),
  (RegExp(r'\bavatar haptic\b', caseSensitive: false), '点击切换头像震动反馈'),
  (RegExp(r'\bcold start\b', caseSensitive: false), '冷启动流畅度优化'),
  (RegExp(r'\bAPK size\b', caseSensitive: false), '安装包体积压缩优化'),
  (RegExp(r'\bauto release notes\b', caseSensitive: false), 'Release 自动对比总结更新日志'),
];

String _polishClause(String raw) {
  var s = raw.trim().replaceFirst(RegExp(r'^[-*•·\s]+'), '');
  s = s.replaceFirst(
    RegExp(r'^(feat|fix|perf|refactor|chore|docs|ci|style|test)(\([^)]*\))?:\s*',
        caseSensitive: false),
    '',
  );
  for (final (pat, zh) in _phraseMap) {
    s = s.replaceAll(pat, zh);
  }
  s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  return s;
}

List<String> _inferModules(List<String> changedFiles) {
  final rules = <(String, bool Function(String))>[
    ('空教室', (p) => p.contains('empty_room') || p.contains('room_detail')),
    ('课表', (p) => p.contains('timetable') || p.contains('week_slider')),
    ('应用内更新', (p) => p.contains('app_update') || p.contains('MainActivity.kt')),
    ('水池中心与反馈', (p) => p.contains('shuichi_hub') || p.contains('hub_cloud') || p.contains('shuichi_toast')),
    ('个人中心与头像', (p) => p.contains('profile_screen') || p.contains('avatar') || p.contains('haptics')),
    ('冷启动与性能', (p) => p == 'lib/main.dart' || p == 'lib/ui/screens/main_shell.dart' || p.contains('local_cache') || p.contains('secure_vault')),
    ('教务客户端', (p) => p.contains('jwxt_client') || p.contains('jwxt_parser')),
    ('学业与四六级', (p) => p.contains('grades') || p.contains('exam') || p.contains('cet')),
    ('中青二课', (p) => p.contains('zq2ke') || p.contains('second_class')),
    ('云端看板与接口', (p) => p.startsWith('worker/')),
    ('包体与发版流程', (p) => p.contains('build.gradle') || p.contains('gradle.properties') || p.startsWith('.github/')),
  ];
  return [
    for (final (label, pred) in rules)
      if (changedFiles.any(pred)) label,
  ];
}

String _readSha256(File? shaFile) {
  if (shaFile == null || !shaFile.existsSync()) return '';
  final text = shaFile.readAsStringSync().trim();
  if (text.isEmpty) return '';
  return text.split(RegExp(r'\s+')).first;
}

String _buildNotes({
  required String tag,
  required String repo,
  File? apkFile,
  File? shaFile,
}) {
  final prevTag = _findPreviousTag(tag);
  final revRange = prevTag.isNotEmpty ? '$prevTag..$tag' : tag;

  final rawLog = _runGit(
    ['log', '--no-merges', '--pretty=format:%s%x1f%b%x1e', revRange],
  );
  final changedRaw =
      prevTag.isNotEmpty ? _runGit(['diff', '--name-only', prevTag, tag]) : '';
  final changedFiles = changedRaw
      .split(RegExp(r'\r?\n'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  final buckets = <String, List<String>>{
    'feat': [],
    'perf': [],
    'fix': [],
    'other': [],
  };
  final seen = <String>{};

  // If the tip commit on the release tag provides an explicit `[release-summary]`
  // block, prefer it as the authoritative summary for this release tag (avoids
  // repeating superseded intermediate commit bullets when re-tagging).
  final tipBody = _runGit(['log', '-1', '--pretty=format:%b', tag]);
  final summaryIdx = tipBody.indexOf('[release-summary]');
  final List<String> records = summaryIdx >= 0
      ? ['release($tag):\x1f${tipBody.substring(summaryIdx + '[release-summary]'.length).trim()}']
      : rawLog.split('\x1e');

  for (final rec in records) {
    final trimmed = rec.trim();
    if (trimmed.isEmpty) continue;
    final sepIdx = trimmed.indexOf('\x1f');
    final subject =
        (sepIdx >= 0 ? trimmed.substring(0, sepIdx) : trimmed).trim();
    final body = sepIdx >= 0 ? trimmed.substring(sepIdx + 1).trim() : '';
    if (subject.isEmpty) continue;

    final mPref =
        RegExp(r'^([a-zA-Z]+)(?:\([^)]*\))?:\s*(.+)$').firstMatch(subject);
    final commitPref = mPref?.group(1) ?? '';
    final subjectClean = mPref?.group(2) ?? subject;

    final bodyBullets = body
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => RegExp(r'^[-*•]\s+\S+').hasMatch(l))
        .toList();

    final candidates = bodyBullets.isNotEmpty
        ? bodyBullets
        : subjectClean
            .split(RegExp(r'\s*[,;，；&]\s+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

    for (final rawItem in candidates) {
      final item = _polishClause(rawItem);
      if (item.length < 2) continue;
      final norm = item.toLowerCase();
      if (!seen.add(norm)) continue;
      final cat = _classifyItem(
        item,
        commitPrefix: candidates.length == 1 ? commitPref : '',
      );
      buckets[cat]!.add(item);
    }
  }

  final out = StringBuffer();
  if (prevTag.isNotEmpty) {
    out.writeln('对比上一版本 `$prevTag`，本次 `$tag` 主要更新内容如下：');
  } else {
    out.writeln('本次 `$tag` 主要更新内容如下：');
  }
  final modules = _inferModules(changedFiles);
  if (modules.isNotEmpty) {
    out.writeln('> 涉及模块：${modules.join(' · ')}');
  }
  out.writeln();

  const sections = [
    ('feat', '### ✨ 新增与改进'),
    ('perf', '### ⚡ 性能与体验优化'),
    ('fix', '### 🐛 问题修复'),
    ('other', '### 🔧 其他调整'),
  ];
  bool hasAny = false;
  for (final (key, title) in sections) {
    final items = buckets[key]!;
    if (items.isEmpty) continue;
    hasAny = true;
    out.writeln(title);
    for (final item in items.take(12)) {
      out.writeln('- $item');
    }
    out.writeln();
  }
  if (!hasAny) {
    out.writeln('- 常规体验优化与问题修复。');
    out.writeln();
  }

  out.writeln('### 📦 安装包信息');
  if (apkFile != null && apkFile.existsSync()) {
    final sizeMb = (apkFile.lengthSync() / (1024 * 1024)).toStringAsFixed(2);
    final fileName = apkFile.uri.pathSegments.last;
    out.writeln('- **文件名**：`$fileName`（arm64-v8a，约 **$sizeMb MB**）');
  }
  final sha = _readSha256(shaFile);
  if (sha.isNotEmpty) {
    out.writeln('- **SHA-256**：`$sha`');
  }
  if (repo.isNotEmpty) {
    final dlUrl = 'https://github.com/$repo/releases/download/$tag/shuichi-$tag.apk';
    out.writeln('- **国内镜像加速直链**：https://ghfast.top/$dlUrl');
    if (prevTag.isNotEmpty) {
      out.writeln('- **完整变更对比**：https://github.com/$repo/compare/$prevTag...$tag');
    }
  }
  return out.toString();
}
