import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import '../../models/auto_retry_options.dart';

/// 可重试的 HTTP 状态码。
const Set<int> retryableHttpStatusCodes = {429, 500, 502, 503, 504};

/// 错误文本命中这些关键字时视为临时性故障。
const List<String> retryableErrorKeywords = [
  'rate limit',
  'too many requests',
  'overloaded',
  'temporarily unavailable',
  'try again',
  'timeout',
  '访问量过大',
  '稍后',
  '重试',
  '繁忙',
  '限流',
  '超时',
];

final RegExp _httpStatusPattern = RegExp(r'\bHTTP\s*(\d{3})\b');

/// 从异常文本中解析 HTTP 状态码，无法解析时返回 null。
int? httpStatusFromError(Object error) {
  final match = _httpStatusPattern.firstMatch(error.toString());
  if (match == null) return null;
  final code = int.tryParse(match.group(1)!);
  if (code == null || code < 100 || code > 599) return null;
  return code;
}

/// 用户主动取消不应被当作可重试错误。
bool isCancelledError(Object error) {
  if (error is DioException && error.type == DioExceptionType.cancel) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return text.contains('cancelled') || text.contains('canceled');
}

bool _isNetworkError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException) {
    return true;
  }
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      default:
        return false;
    }
  }
  return false;
}

/// 判断当前错误是否应当重试。
bool shouldRetryError(
  Object error,
  AutoRetryOptions options, {
  bool? retryOnNetworkError,
}) {
  if (!options.enabled) return false;
  if (isCancelledError(error)) return false;

  final status = httpStatusFromError(error);
  if (status != null) {
    return retryableHttpStatusCodes.contains(status);
  }

  if (_isNetworkError(error)) {
    return retryOnNetworkError ?? options.retryOnNetworkError;
  }

  final text = error.toString().toLowerCase();
  return retryableErrorKeywords.any((keyword) => text.contains(keyword));
}

/// 计算第 [attempt] 次重试（从 0 开始）的等待时间：
/// `baseDelay * 2^attempt`，附加 0~30% 抖动，并限制在 [AutoRetryOptions.maxDelay] 内。
Duration retryDelay(
  int attempt,
  AutoRetryOptions options, {
  Random? random,
}) {
  final maxMs = options.maxDelay.inMilliseconds;
  if (maxMs <= 0) return Duration.zero;

  final baseMs = options.baseDelay.inMilliseconds.toDouble();
  if (baseMs <= 0) return Duration.zero;

  final rng = random ?? Random();
  final factor = 1 + rng.nextDouble() * 0.3;
  var delayMs = baseMs * pow(2, attempt) * factor;
  if (!delayMs.isFinite || delayMs > maxMs) {
    delayMs = maxMs.toDouble();
  }
  final clamped = delayMs.clamp(0, maxMs).toInt();
  return Duration(milliseconds: clamped);
}
