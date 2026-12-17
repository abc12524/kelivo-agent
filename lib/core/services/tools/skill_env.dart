import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import '../../../utils/app_directories.dart';

/// 技能运行环境的统一解析。
///
/// nohup_run 的 worker 与 Kelivo 的读端必须指向同一个 `NOHUP_RUN_HOME`，
/// 否则会出现「任务写进 inbox 了但聊天读不到」。这里集中解析并通过
/// `_skill_runner.py` 的 `env` 字段传给 Python 子进程。
class SkillEnv {
  const SkillEnv._();

  static const String nohupRunHomeKey = 'NOHUP_RUN_HOME';

  /// 解析 nohup_run 的数据目录。
  ///
  /// - 已显式设置 `NOHUP_RUN_HOME`：原样使用（与 CLI / 其它 harness 共用）。
  /// - Android：`<AppData>/nohup_run`（嵌入式 Python 的 HOME 与 Dart 不一致）。
  /// - 桌面：`$HOME/.nohup_run`（Windows 用 `USERPROFILE`）。
  static Future<String> resolveNohupRunHome({
    Map<String, String>? environment,
    TargetPlatform? platform,
    Future<String> Function()? androidAppDataPath,
  }) async {
    final env = environment ?? Platform.environment;
    final configured = (env[nohupRunHomeKey] ?? '').trim();
    if (configured.isNotEmpty) return configured;

    final target = platform ?? defaultTargetPlatform;
    if (target == TargetPlatform.android) {
      final appData = androidAppDataPath != null
          ? await androidAppDataPath()
          : (await AppDirectories.getAppDataDirectory()).path;
      return _join(appData, 'nohup_run');
    }

    final home = (env['HOME'] ?? '').trim().isNotEmpty
        ? env['HOME']!.trim()
        : (env['USERPROFILE'] ?? '').trim();
    if (home.isNotEmpty) {
      return _join(home, '.nohup_run');
    }
    return '.nohup_run';
  }

  static String _join(String base, String child) {
    if (base.endsWith('/') || base.endsWith('\\')) {
      return '$base$child';
    }
    // 以 base 自身的风格决定分隔符，避免在 Windows 主机上测试 POSIX 路径时混入反斜杠。
    final sep = base.contains('\\') && !base.contains('/') ? '\\' : '/';
    return '$base$sep$child';
  }
}
