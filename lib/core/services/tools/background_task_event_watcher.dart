import 'dart:async';

import 'background_inbox.dart';

/// 监听 nohup_run inbox 的新事件，用于 App 空闲/后台时发提醒。
///
/// watcher 只读不消费：事件留给下一轮 `prepareTurnInjection` / 工具轮边界
/// 注入给模型，确保「通知用户」和「告知模型」互不干扰。
class BackgroundTaskEventWatcher {
  BackgroundTaskEventWatcher({
    BackgroundInbox? inbox,
    required this.onNewEvents,
    this.interval = const Duration(seconds: 2),
  }) : _inbox = inbox ?? BackgroundInbox.instance;

  final BackgroundInbox _inbox;
  final Future<void> Function(List<BackgroundTaskEvent> events) onNewEvents;
  final Duration interval;

  final Set<String> _seen = <String>{};
  Timer? _timer;
  bool _started = false;
  bool _polling = false;

  /// 启动轮询。启动时把已存在的事件标为已读，避免重启后重复提醒旧任务。
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final existing = await _inbox.allPendingEvents();
      for (final event in existing) {
        _seen.add(event.key);
      }
    } catch (_) {}
    _timer = Timer.periodic(interval, (_) {
      unawaited(pollNow());
    });
  }

  Future<void> pollNow() async {
    if (_polling) return;
    _polling = true;
    try {
      final events = await _inbox.allPendingEvents();
      final fresh = <BackgroundTaskEvent>[];
      for (final event in events) {
        if (_seen.add(event.key)) fresh.add(event);
      }
      if (fresh.isNotEmpty) {
        await onNewEvents(fresh);
      }
    } catch (_) {
      // 提醒是尽力而为，失败不影响主流程。
    } finally {
      _polling = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
