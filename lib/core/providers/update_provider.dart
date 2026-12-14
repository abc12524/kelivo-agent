import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class UpdateInfo {
  final String app;
  final String version;
  final int? build;
  final DateTime? releasedAt;
  final String? notes;
  final bool mandatory;
  final Map<String, String> downloads;

  const UpdateInfo({
    required this.app,
    required this.version,
    this.build,
    this.releasedAt,
    this.notes,
    this.mandatory = false,
    this.downloads = const {},
  });

  String? bestDownloadUrl() {
    if (Platform.isIOS) {
      return downloads['ios'] ??
          downloads['iosAppStore'] ??
          downloads['universal'];
    }
    if (Platform.isAndroid) {
      return downloads['android'];
    }
    if (Platform.isMacOS) {
      return downloads['macos'] ??
          downloads['mac'] ??
          downloads['darwin'] ??
          downloads['universal'];
    }
    if (Platform.isWindows) {
      return downloads['windows'];
    }
    if (Platform.isLinux) {
      return downloads['linux'];
    }
    return downloads['universal'] ?? downloads['android'] ?? downloads['ios'];
  }
}

/// 更新源：本仓库 GitHub Releases。
///
/// 所有平台的产物发布在同一个 Release 上，tag 统一为 `v<安卓版本号>`
/// （形如 v1.1.123：版本号 = Android versionName，构建号 = Android versionCode）。
/// 因此不再按 1.1/1.2/1.3 之类的平台通道筛选，而是取最新一条正式发布，
/// 再按安装包后缀挑出本平台可用的下载地址：
/// - Android: .apk
/// - Windows: .exe / .msi
/// - Linux:   .deb
class UpdateProvider extends ChangeNotifier {
  static const String owner = 'abc12524';
  static const String repo = 'kelivo-agent';
  static const String _releasesUrl =
      'https://api.github.com/repos/$owner/$repo/releases?per_page=100';

  UpdateInfo? _available;
  UpdateInfo? get available => _available;
  bool _checking = false;
  bool get checking => _checking;
  String? _error;
  String? get error => _error;

  Future<void> checkForUpdates() async {
    if (_checking) return;
    _checking = true;
    _error = null;
    notifyListeners();
    try {
      final resp = await http.get(
        Uri.parse(_releasesUrl),
        headers: const {
          'Accept': 'application/vnd.github+json',
          // GitHub API 要求带 User-Agent，否则返回 403。
          'User-Agent': 'Kelivo',
        },
      );
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final json = jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>;
      final pkg = await PackageInfo.fromPlatform();
      final release = _pickRelease(json, pkg.version);
      if (release == null) {
        _available = null;
        return;
      }
      final info = _parseRelease(release);

      final hasNew = _isRemoteNewer(
        remoteVersion: info.version,
        currentVersion: pkg.version,
        remoteBuild: info.build,
        currentBuild: int.tryParse(pkg.buildNumber),
      );
      _available = hasNew ? info : null;
    } catch (e) {
      _error = e.toString();
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  String? get _requiredAssetKey {
    if (Platform.isAndroid) return 'android';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return null;
  }

  /// 取主次版本号（major.minor），用于限定只跟同一条版本线比较。
  /// 旧的分平台通道（1.2.x / 1.3.x）还留在 Releases 里，不限定会出现
  /// Windows/Linux 客户端把 1.3.7 误判成比当前 1.1.x 更新。
  String? _majorMinor(String version) {
    final parts = version.split('-').first.split('.');
    if (parts.length < 2) return null;
    return '${parts[0]}.${parts[1]}';
  }

  /// 取最新的一条正式发布，且必须带本平台可用的安装包、并与当前安装版本同一版本线。
  /// Releases 列表本身按创建时间倒序，直接取第一条命中的即可。
  Map<String, dynamic>? _pickRelease(List<dynamic> releases, String currentVersion) {
    final requiredAsset = _requiredAssetKey;
    final line = _majorMinor(currentVersion);
    for (final item in releases) {
      if (item is! Map) continue;
      if (item['draft'] == true || item['prerelease'] == true) continue;
      final tag = (item['tag_name'] ?? '').toString().trim();
      final version = (tag.startsWith('v') || tag.startsWith('V'))
          ? tag.substring(1)
          : tag;
      if (line != null && _majorMinor(version) != line) continue;
      if (requiredAsset != null && !_hasAsset(item, requiredAsset)) continue;
      return Map<String, dynamic>.from(item);
    }
    return null;
  }

  bool _hasAsset(Map release, String key) {
    final assets = (release['assets'] as List?) ?? const [];
    for (final asset in assets) {
      if (asset is! Map) continue;
      final name = (asset['name'] ?? '').toString();
      if (_platformKey(name) == key) return true;
    }
    return false;
  }

  UpdateInfo _parseRelease(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    final rawVersion = (tag.startsWith('v') || tag.startsWith('V'))
        ? tag.substring(1)
        : tag;
    // 兼容 v1.1.73（构建号=修订号）与 v1.1.17-build.51 两种 tag。
    final version = rawVersion.split('-').first;

    final body = (json['body'] ?? '').toString();
    final build = _buildFromBody(body) ?? _buildFromVersion(rawVersion);

    final downloads = <String, String>{};
    final assets = (json['assets'] as List?) ?? const [];
    for (final asset in assets) {
      if (asset is! Map) continue;
      final url = (asset['browser_download_url'] ?? '').toString();
      if (url.isEmpty) continue;
      final name = (asset['name'] ?? '').toString();
      final key = _platformKey(name);
      if (key == null) continue;
      downloads.putIfAbsent(key, () => url);
    }

    DateTime? released;
    final raw = (json['published_at'] ?? json['created_at'])?.toString();
    if (raw != null && raw.isNotEmpty) {
      try {
        released = DateTime.parse(raw);
      } catch (_) {}
    }

    final notes = body.trim();
    return UpdateInfo(
      app: (json['name'] ?? 'Kelivo').toString(),
      version: version,
      build: build,
      releasedAt: released,
      notes: notes.isEmpty ? null : notes,
      mandatory: false,
      downloads: downloads,
    );
  }

  int? _buildFromBody(String body) {
    final m = RegExp(r'构建号[：:]\s*(\d+)').firstMatch(body);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  int? _buildFromVersion(String version) {
    final buildTag = RegExp(
      r'build[.\-](\d+)',
      caseSensitive: false,
    ).firstMatch(version);
    if (buildTag != null) return int.tryParse(buildTag.group(1)!);
    final parts = version.split('.');
    if (parts.length >= 3) return int.tryParse(parts[2]);
    return null;
  }

  /// 只认平台对应的安装包扩展名，避免把 zip / tar.gz 当成安装包下发。
  String? _platformKey(String assetName) {
    final n = assetName.toLowerCase();
    if (n.endsWith('.apk')) return 'android';
    if (n.endsWith('.ipa')) return 'ios';
    if (n.endsWith('.dmg') || n.endsWith('.pkg')) return 'macos';
    if (n.endsWith('.exe') || n.endsWith('.msi')) return 'windows';
    if (n.endsWith('.deb')) return 'linux';
    return null;
  }

  bool _isRemoteNewer({
    required String remoteVersion,
    required String currentVersion,
    int? remoteBuild,
    int? currentBuild,
  }) {
    List<int> parseVer(String v) {
      final core = v.split('-').first;
      final parts = core.split('.');
      final nums = <int>[];
      for (int i = 0; i < 3; i++) {
        nums.add(i < parts.length ? int.tryParse(parts[i]) ?? 0 : 0);
      }
      return nums;
    }

    final a = parseVer(remoteVersion);
    final b = parseVer(currentVersion);
    for (int i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    // 版本号相同则比较编译号（CI run_number）。
    if (remoteBuild != null && currentBuild != null) {
      return remoteBuild > currentBuild;
    }
    return false;
  }
}
