import 'dart:convert';
import 'dart:io';

import 'package:Kelivo/core/services/tools/background_inbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Map<String, dynamic> _event({
  required String id,
  String? name,
  String state = 'finished',
  int? exitCode = 0,
  double elapsed = 2.0,
  bool timedOut = false,
  String? log,
  String? error,
  String? message,
}) {
  return {
    'v': 1,
    'id': id,
    'name': name,
    'state': state,
    'exit_code': exitCode,
    'elapsed': elapsed,
    'timed_out': timedOut,
    'log': log,
    if (error != null) 'error': error,
    if (message != null) 'message': message,
  };
}

Future<Directory> _tempHome() async {
  final dir = await Directory.systemTemp.createTemp('kelivo_bg_inbox_');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

Future<File> _writeInbox(
  Directory home,
  String sessionId,
  List<Map<String, dynamic>> events, {
  List<String> extraLines = const [],
}) async {
  final inbox = Directory(p.join(home.path, BackgroundInbox.inboxDirName));
  await inbox.create(recursive: true);
  final file = File(
    p.join(inbox.path, '${BackgroundInbox.sanitizeSessionId(sessionId)}.jsonl'),
  );
  final lines = [for (final e in events) jsonEncode(e), ...extraLines];
  await file.writeAsString('${lines.join('\n')}\n', flush: true);
  return file;
}

void main() {
  group('BackgroundInbox sanitizeSessionId', () {
    test('对齐 nohup_run/_worker.py 的转写规则', () {
      expect(BackgroundInbox.sanitizeSessionId(null), '_default');
      expect(BackgroundInbox.sanitizeSessionId('   '), '_default');
      expect(
        BackgroundInbox.sanitizeSessionId('abc/def:ghi 中文'),
        'abc_def_ghi___',
      );
      final long = 'x' * 120;
      expect(BackgroundInbox.sanitizeSessionId(long).length, 100);
    });
  });

  group('BackgroundInbox formatting', () {
    test('duration 与 notify.py 同款', () {
      expect(BackgroundInbox.formatDuration(1.26), '1.3s');
      expect(BackgroundInbox.formatDuration(65), '1m05s');
      expect(BackgroundInbox.formatDuration(3661), '1h01m');
      expect(BackgroundInbox.formatDuration(null), '?');
    });

    test('单条事件带 message 时缩进正文并保留日志提示', () {
      final block = BackgroundInbox.formatBlock([
        _event(
          id: 'n1',
          name: 'build',
          state: 'failed',
          exitCode: 2,
          elapsed: 65,
          error: 'boom\nline2',
          message: 'failed（exit=2，耗时 1m05s）\n日志尾部：\nline A\n\nline B',
        ),
      ]);

      expect(block, startsWith('<background_task>\n后台任务状态变化：\n'));
      expect(block, contains('- n1 「build」 failed exit=2 1m05s boom line2'));
      expect(block, contains('    failed（exit=2，耗时 1m05s）'));
      expect(block, contains('    日志尾部：'));
      expect(block, contains('    line A'));
      expect(block, contains('    line B'));
      expect(
        block,
        contains('需要日志全文就调 skill(nohup_run, {"action":"log","id":"<id>"})'),
      );
      expect(block, endsWith('</background_task>'));
    });

    test('多条事件标数量，无 message 时回退 log 路径并显示超时', () {
      final block = BackgroundInbox.formatBlock([
        _event(id: 'n1', name: 'a', timedOut: true, message: 'first'),
        _event(
          id: 'n2',
          state: 'killed',
          exitCode: null,
          log: r'C:\jobs\n2\output.log',
        ),
      ]);

      expect(block, contains('后台任务状态变化（2 条）：'));
      expect(block, contains('- n1 「a」 finished exit=0 2.0s 超时'));
      expect(block, contains(r'  log: C:\jobs\n2\output.log'));
    });
  });

  group('BackgroundInbox takeBlock', () {
    test('全取走：移入 consumed，第二次取返回 null', () async {
      final home = await _tempHome();
      final inbox = BackgroundInbox(home: home.path);
      final file = await _writeInbox(
        home,
        'conv-1',
        [_event(id: 'n1', name: 'build'), _event(id: 'n2', name: 'test')],
        extraLines: ['not-json', ''],
      );

      final block = await inbox.takeBlock('conv-1');

      expect(block, contains('- n1 「build」 finished'));
      expect(block, contains('- n2 「test」 finished'));
      expect(await file.exists(), isFalse);
      final consumed = Directory(
        p.join(
          home.path,
          BackgroundInbox.inboxDirName,
          BackgroundInbox.consumedDirName,
        ),
      );
      final moved = await consumed.list().where((e) => e is File).toList();
      expect(moved, hasLength(1));
      // 全取走与 notify.py 一致：整文件 move（坏行也随原文件一起归档）。
      final lines = await File(moved.single.path).readAsLines();
      expect(
        lines.where(
          (line) => line.contains('"id":"n1"') || line.contains('"id":"n2"'),
        ),
        hasLength(2),
      );
      expect(await inbox.takeBlock('conv-1'), isNull);
    });

    test('超过 20 条只消费前 20 条，剩余留给下一轮', () async {
      final home = await _tempHome();
      final inbox = BackgroundInbox(home: home.path);
      final file = await _writeInbox(home, 'conv-many', [
        for (var i = 0; i < 25; i++) _event(id: 'n$i'),
      ]);

      final first = await inbox.takeBlock('conv-many');
      expect(first, contains('后台任务状态变化（20 条）：'));
      expect(first, contains('- n19 '));
      expect(first, isNot(contains('- n20 ')));

      expect(await file.exists(), isTrue);
      final pending = await inbox.allPendingEvents();
      expect(pending.map((e) => e.id).toList(), [
        'n20',
        'n21',
        'n22',
        'n23',
        'n24',
      ]);

      final second = await inbox.takeBlock('conv-many');
      expect(second, contains('- n24 '));
      expect(await inbox.allPendingEvents(), isEmpty);
      expect(await file.exists(), isFalse);
    });

    test('只有坏行时清理文件并返回 null', () async {
      final home = await _tempHome();
      final inbox = BackgroundInbox(home: home.path);
      final file = await _writeInbox(
        home,
        'conv-bad',
        [],
        extraLines: ['{bad'],
      );

      expect(await inbox.takeBlock('conv-bad'), isNull);
      expect(await file.exists(), isFalse);
    });
  });

  group('BackgroundInbox allPendingEvents', () {
    test('扫描所有会话但不消费，忽略 consumed 目录', () async {
      final home = await _tempHome();
      final inbox = BackgroundInbox(home: home.path);
      await _writeInbox(home, 'conv-a', [_event(id: 'a1', name: 'alpha')]);
      await _writeInbox(home, 'conv-b', [_event(id: 'b1', name: 'beta')]);
      final consumedDir = Directory(
        p.join(
          home.path,
          BackgroundInbox.inboxDirName,
          BackgroundInbox.consumedDirName,
        ),
      );
      await consumedDir.create(recursive: true);
      await File(
        p.join(consumedDir.path, 'conv-c.jsonl'),
      ).writeAsString('${jsonEncode(_event(id: 'c1'))}\n');

      final pending = await inbox.allPendingEvents();

      expect(pending.map((e) => e.key).toSet(), {'conv-a:a1', 'conv-b:b1'});
      expect(
        pending.firstWhere((e) => e.id == 'a1').summaryLine,
        contains('alpha'),
      );
      expect(await inbox.takeBlock('conv-a'), isNotNull);
    });
  });
}
