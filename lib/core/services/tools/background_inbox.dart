import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'skill_env.dart';

/// 后台任务事件收件箱（对齐 shell-tool `core/notify.py`）。
///
/// 写端：nohup_run worker 追加 `<NOHUP_RUN_HOME>/inbox/<session>.jsonl`。
/// 读端：轮次开始 / 工具轮边界调用 [takeBlock]，消费后移入 `inbox/consumed/`。
/// 每次最多取 [maxEvents] 条，读取上限 [maxBytes]，避免异常大文件拖垮上下文。
class BackgroundInbox {
  BackgroundInbox({String? home}) : _home = home;

  static final BackgroundInbox instance = BackgroundInbox();

  static const int maxEvents = 20;
  static const int maxBytes = 256 * 1024;
  static const String inboxDirName = 'inbox';
  static const String consumedDirName = 'consumed';
  static const String _tag = 'background_task';

  final String? _home;

  Future<String> _resolveHome() async =>
      _home ?? SkillEnv.resolveNohupRunHome();

  Future<Directory> _inboxDir() async {
    final home = await _resolveHome();
    return Directory(p.join(home, inboxDirName));
  }

  /// session → 文件名；转写规则必须与 nohup_run/_worker.py 逐字节一致。
  static String sanitizeSessionId(String? sessionId) {
    final raw = (sessionId ?? '').trim();
    if (raw.isEmpty) return '_default';
    final safe = raw.replaceAll(RegExp(r'[^0-9A-Za-z_.-]'), '_');
    return safe.length > 100 ? safe.substring(0, 100) : safe;
  }

  static String formatDuration(Object? value) {
    num? parsed;
    if (value is num) {
      parsed = value;
    } else if (value != null) {
      parsed = num.tryParse(value.toString());
    }
    if (parsed == null) return '?';
    final sec = math.max(0.0, parsed.toDouble());
    if (sec < 60) return '${sec.toStringAsFixed(1)}s';
    final totalSeconds = sec.round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    if (minutes < 60) {
      return '${minutes}m${seconds.toString().padLeft(2, '0')}s';
    }
    final hours = minutes ~/ 60;
    final remainMinutes = minutes % 60;
    return '${hours}h${remainMinutes.toString().padLeft(2, '0')}m';
  }

  /// 把一批事件渲染成 `<background_task>...</background_task>` 块。
  ///
  /// 外层 `<system-reminder>` 由 [Recall.buildTurnContext] 统一包裹，保证与
  /// skill 名单、OV 召回、user_tips 合并成同一条注入消息。
  static String formatBlock(List<Map<String, dynamic>> events) {
    final multi = events.length > 1;
    final head = multi ? '后台任务状态变化（${events.length} 条）：' : '后台任务状态变化：';
    final lines = <String>[head];
    for (final ev in events) {
      final bits = <String>[(ev['id'] ?? '').toString()];
      final name = (ev['name'] ?? '').toString();
      if (name.isNotEmpty) bits.add('「$name」');
      final state = (ev['state'] ?? '').toString();
      bits.add(state.isEmpty ? '?' : state);
      final ec = ev['exit_code'];
      if (ec != null) bits.add('exit=$ec');
      if (ev['elapsed'] != null) bits.add(formatDuration(ev['elapsed']));
      if (ev['timed_out'] == true) bits.add('超时');
      final err = (ev['error'] ?? '').toString();
      if (err.isNotEmpty) {
        final oneLine = err.replaceAll(RegExp(r'[\r\n]+'), ' ');
        bits.add(oneLine.length > 160 ? oneLine.substring(0, 160) : oneLine);
      }
      lines.add('- ${bits.join(' ')}');

      final msg = (ev['message'] ?? '').toString();
      if (msg.isNotEmpty) {
        for (final ln in const LineSplitter().convert(msg)) {
          lines.add(ln.trim().isEmpty ? '' : '    $ln');
        }
      } else {
        final log = (ev['log'] ?? '').toString();
        if (log.isNotEmpty) lines.add('  log: $log');
      }
    }
    lines.add(
      '需要日志全文就调 skill(nohup_run, {"action":"log","id":"<id>"})；'
      '已经处理过的不必再查。',
    );
    final body = lines.join('\n');
    return '<$_tag>\n$body\n</$_tag>';
  }

  Future<File> _fileFor(String sessionId) async {
    final dir = await _inboxDir();
    return File(p.join(dir.path, '${sanitizeSessionId(sessionId)}.jsonl'));
  }

  /// 读取 inbox 文件中的有效事件；不消费。
  Future<List<Map<String, dynamic>>> _readEvents(File file) async {
    if (!await file.exists()) return const <Map<String, dynamic>>[];
    List<int> bytes;
    try {
      final raf = await file.open();
      try {
        final len = await raf.length();
        bytes = await raf.read(math.min(len, maxBytes));
      } finally {
        await raf.close();
      }
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final events = <Map<String, dynamic>>[];
    for (final line in const LineSplitter().convert(text)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map &&
            decoded['id'] != null &&
            decoded['id'].toString().trim().isNotEmpty) {
          events.add(decoded.cast<String, dynamic>());
        }
      } catch (_) {}
    }
    return events;
  }

  Future<void> _consume(
    File path,
    List<Map<String, dynamic>> taken,
    List<Map<String, dynamic>> rest,
  ) async {
    final consumedDir = Directory(p.join(path.parent.path, consumedDirName));
    try {
      if (!await consumedDir.exists()) {
        await consumedDir.create(recursive: true);
      }
    } catch (_) {}

    final now = DateTime.now();
    final stamp = now.toUtc().toIso8601String().replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    var dest = File(
      p.join(
        consumedDir.path,
        '${p.basename(path.path)}.${now.microsecondsSinceEpoch}.$stamp',
      ),
    );
    if (await dest.exists()) {
      dest = File('${dest.path}.${now.microsecondsSinceEpoch % 100000}');
    }

    String encodeLines(List<Map<String, dynamic>> items) {
      if (items.isEmpty) return '';
      return '${items.map(jsonEncode).join('\n')}\n';
    }

    if (rest.isEmpty) {
      try {
        await path.rename(dest.path);
        return;
      } catch (_) {}
    }

    try {
      if (!await dest.exists()) {
        await dest.writeAsString(encodeLines(taken), flush: true);
      }
      final tmp = File('${path.path}.tmp');
      await tmp.writeAsString(encodeLines(rest), flush: true);
      await tmp.rename(path.path);
    } catch (_) {
      // 宁可在极端情况下重复一轮，也不丢事件；原文件保持不动。
    }
  }

  /// 取出该会话待注入的后台事件，返回 `<background_task>` 块；无事件返回 null。
  ///
  /// 消费语义与 notify.py 一致：全取走时整文件移入 `consumed/`；超过
  /// [maxEvents] 条时只取前 20 条，剩余事件重写回原文件留待下一轮。
  Future<String?> takeBlock(String sessionId) async {
    final file = await _fileFor(sessionId);
    if (!await file.exists()) return null;
    final events = await _readEvents(file);
    if (events.isEmpty) {
      try {
        await file.delete();
      } catch (_) {}
      return null;
    }
    final batch = events.take(maxEvents).toList(growable: false);
    final rest = events.skip(maxEvents).toList(growable: false);
    await _consume(file, batch, rest);
    return formatBlock(batch);
  }
}
