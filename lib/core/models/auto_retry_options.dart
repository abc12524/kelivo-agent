/// 自动重试配置：请求在未产生任何内容前失败时，按指数退避重试。
class AutoRetryOptions {
  const AutoRetryOptions({
    this.enabled = false,
    this.maxRetries = 3,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 30),
    this.retryOnNetworkError = true,
  });

  static const AutoRetryOptions defaults = AutoRetryOptions();

  static const int maxMaxRetries = 10;

  /// 是否启用自动重试。关闭时首次请求失败立即抛出。
  final bool enabled;

  /// 首次请求之后的额外重试次数。3 表示最多请求 4 次。
  final int maxRetries;

  /// 首次重试的等待时间，之后每轮翻倍。
  final Duration baseDelay;

  /// 单次重试等待时间的上限。
  final Duration maxDelay;

  /// 是否重试超时、socket 断开等网络错误。
  final bool retryOnNetworkError;

  AutoRetryOptions copyWith({
    bool? enabled,
    int? maxRetries,
    Duration? baseDelay,
    Duration? maxDelay,
    bool? retryOnNetworkError,
  }) {
    return AutoRetryOptions(
      enabled: enabled ?? this.enabled,
      maxRetries: maxRetries ?? this.maxRetries,
      baseDelay: baseDelay ?? this.baseDelay,
      maxDelay: maxDelay ?? this.maxDelay,
      retryOnNetworkError: retryOnNetworkError ?? this.retryOnNetworkError,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'maxRetries': maxRetries,
    'baseDelayMs': baseDelay.inMilliseconds,
    'maxDelayMs': maxDelay.inMilliseconds,
    'retryOnNetworkError': retryOnNetworkError,
  };

  factory AutoRetryOptions.fromJson(Map<String, dynamic> json) {
    return AutoRetryOptions(
      enabled: _readBool(json['enabled'], defaults.enabled),
      maxRetries: _readInt(
        json['maxRetries'],
        defaults.maxRetries,
      ).clamp(0, maxMaxRetries).toInt(),
      baseDelay: Duration(
        milliseconds: _readInt(
          json['baseDelayMs'],
          defaults.baseDelay.inMilliseconds,
        ).clamp(0, 3600000).toInt(),
      ),
      maxDelay: Duration(
        milliseconds: _readInt(
          json['maxDelayMs'],
          defaults.maxDelay.inMilliseconds,
        ).clamp(0, 3600000).toInt(),
      ),
      retryOnNetworkError: _readBool(
        json['retryOnNetworkError'],
        defaults.retryOnNetworkError,
      ),
    );
  }

  static bool _readBool(Object? raw, bool fallback) {
    if (raw is bool) return raw;
    return fallback;
  }

  static int _readInt(Object? raw, int fallback) {
    if (raw is num && raw.isFinite) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }
}

/// 全局运行时配置，由 SettingsProvider 初始化时写入。
class AutoRetryConfig {
  AutoRetryConfig._();

  static AutoRetryOptions current = AutoRetryOptions.defaults;
}
