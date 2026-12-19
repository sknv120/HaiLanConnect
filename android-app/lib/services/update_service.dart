import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

/// Native Android bridge for version info, browser launch, and FileProvider APK installation.
class PlatformUpdater {
  static const MethodChannel _channel = MethodChannel('com.hailan.connect/updater');

  const PlatformUpdater();

  Future<({String versionName, int versionCode})?> getAppVersion() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (raw == null) return null;
      final name = (raw['versionName'] ?? '').toString().trim();
      final code = raw['versionCode'] is num ? (raw['versionCode'] as num).toInt() : 0;
      if (name.isEmpty) return null;
      return (versionName: name, versionCode: code);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<String?> getUpdateCacheDir() async {
    try {
      final path = await _channel.invokeMethod<String>('getUpdateCacheDir');
      return (path != null && path.trim().isNotEmpty) ? path.trim() : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> openUrl(String url) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Returns `'launched'`, `'permission_required'`, or throws on invalid/corrupted APK.
  Future<String> installApk(String filePath) async {
    final res = await _channel.invokeMethod<String>('installApk', {'filePath': filePath});
    return res ?? 'launched';
  }
}

class ReleaseAssetInfo {
  final String name;
  final String downloadUrl;
  final int sizeBytes;

  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });
}

class ReleaseUpdateInfo {
  final String tagName;
  final String version;
  final String title;
  final String notes;
  final String htmlUrl;
  final DateTime? publishedAt;
  final bool prerelease;
  final ReleaseAssetInfo? apkAsset;
  final ReleaseAssetInfo? jarAsset;

  const ReleaseUpdateInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    this.publishedAt,
    this.prerelease = false,
    this.apkAsset,
    this.jarAsset,
  });

  factory ReleaseUpdateInfo.fromGitHubJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    final version = normalizeVersionString(tag);
    final name = (json['name'] ?? '').toString().trim();
    final body = (json['body'] ?? '').toString().trim();
    final htmlUrl = (json['html_url'] ?? UpdateService.releasesPageUrl).toString().trim();
    final publishedRaw = (json['published_at'] ?? '').toString().trim();
    final publishedAt = publishedRaw.isEmpty ? null : DateTime.tryParse(publishedRaw)?.toLocal();
    final prerelease = json['prerelease'] == true;

    ReleaseAssetInfo? apk;
    ReleaseAssetInfo? jar;
    final assetsRaw = json['assets'];
    if (assetsRaw is List) {
      for (final item in assetsRaw) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final assetName = (map['name'] ?? '').toString().trim();
        final url = (map['browser_download_url'] ?? '').toString().trim();
        final size = map['size'] is num ? (map['size'] as num).toInt() : 0;
        if (assetName.isEmpty || url.isEmpty) continue;
        final lower = assetName.toLowerCase();
        if (lower.endsWith('.apk') && apk == null) {
          apk = ReleaseAssetInfo(name: assetName, downloadUrl: url, sizeBytes: size);
        } else if (lower.endsWith('.jar') && jar == null) {
          jar = ReleaseAssetInfo(name: assetName, downloadUrl: url, sizeBytes: size);
        }
      }
    }

    return ReleaseUpdateInfo(
      tagName: tag,
      version: version,
      title: name.isNotEmpty ? name : 'HaiLanConnect v$version',
      notes: body,
      htmlUrl: htmlUrl.isNotEmpty ? htmlUrl : UpdateService.releasesPageUrl,
      publishedAt: publishedAt,
      prerelease: prerelease,
      apkAsset: apk,
      jarAsset: jar,
    );
  }
}

class UpdateCheckResult {
  final ReleaseUpdateInfo release;
  final String currentAppVersion;
  final String? connectedPluginVersion;
  final bool hasAppUpdate;
  final bool hasPluginUpdate;
  final DateTime checkedAt;

  const UpdateCheckResult({
    required this.release,
    required this.currentAppVersion,
    this.connectedPluginVersion,
    required this.hasAppUpdate,
    required this.hasPluginUpdate,
    required this.checkedAt,
  });

  bool get hasAnyUpdate => hasAppUpdate || hasPluginUpdate;

  UpdateCheckResult withPluginVersion(String? pluginVersion) {
    final hasPlugin = pluginVersion != null &&
        pluginVersion.trim().isNotEmpty &&
        compareSemVer(release.version, pluginVersion) > 0;
    return UpdateCheckResult(
      release: release,
      currentAppVersion: currentAppVersion,
      connectedPluginVersion: pluginVersion,
      hasAppUpdate: hasAppUpdate,
      hasPluginUpdate: hasPlugin,
      checkedAt: checkedAt,
    );
  }
}

class DownloadProgress {
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond;

  const DownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.bytesPerSecond,
  });

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
}

class UpdateCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void attach(void Function() callback) {
    _onCancel = callback;
    if (_cancelled) {
      callback();
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();

  @override
  String toString() => '已取消下载';
}

/// Strips leading `v`/`V` and build metadata (`+...`) for clean display & comparison.
String normalizeVersionString(String raw) {
  var v = raw.trim();
  if (v.startsWith('v') || v.startsWith('V')) {
    v = v.substring(1).trim();
  }
  final plusIdx = v.indexOf('+');
  if (plusIdx > 0) {
    v = v.substring(0, plusIdx).trim();
  }
  return v;
}

/// Compares semantic version strings (e.g. `v1.0.4`, `1.0.3+6`, `1.0.4-beta.1`).
/// Returns > 0 if [a] > [b], < 0 if [a] < [b], 0 if equal.
int compareSemVer(String a, String b) {
  final pa = _ParsedSemVer.parse(a);
  final pb = _ParsedSemVer.parse(b);

  final maxLen = pa.core.length > pb.core.length ? pa.core.length : pb.core.length;
  for (int i = 0; i < maxLen; i++) {
    final va = i < pa.core.length ? pa.core[i] : 0;
    final vb = i < pb.core.length ? pb.core[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }

  // Stable release > pre-release for the same core version
  if (pa.pre.isEmpty && pb.pre.isEmpty) return 0;
  if (pa.pre.isEmpty) return 1;
  if (pb.pre.isEmpty) return -1;

  final preMax = pa.pre.length > pb.pre.length ? pa.pre.length : pb.pre.length;
  for (int i = 0; i < preMax; i++) {
    if (i >= pa.pre.length) return -1;
    if (i >= pb.pre.length) return 1;
    final sa = pa.pre[i];
    final sb = pb.pre[i];
    final na = int.tryParse(sa);
    final nb = int.tryParse(sb);
    if (na != null && nb != null) {
      if (na != nb) return na.compareTo(nb);
    } else if (na != null) {
      return -1;
    } else if (nb != null) {
      return 1;
    } else {
      final cmp = sa.compareTo(sb);
      if (cmp != 0) return cmp;
    }
  }
  return 0;
}

class _ParsedSemVer {
  final List<int> core;
  final List<String> pre;

  const _ParsedSemVer(this.core, this.pre);

  factory _ParsedSemVer.parse(String raw) {
    final clean = normalizeVersionString(raw);
    if (clean.isEmpty) return const _ParsedSemVer([0, 0, 0], []);
    final dashIdx = clean.indexOf('-');
    final coreStr = dashIdx >= 0 ? clean.substring(0, dashIdx) : clean;
    final preStr = dashIdx >= 0 ? clean.substring(dashIdx + 1) : '';
    final core = coreStr
        .split('.')
        .map((seg) => int.tryParse(seg.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final pre = preStr.isEmpty
        ? const <String>[]
        : preStr.split('.').where((s) => s.isNotEmpty).toList();
    return _ParsedSemVer(core.isEmpty ? const [0, 0, 0] : core, pre);
  }
}

class UpdateService {
  static const String repoOwner = 'sknv120';
  static const String repoName = 'HaiLanConnect';
  static const String fallbackAppVersion = '1.0.6';
  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String defaultMirrorPrefix = 'https://gh-proxy.com/';

  final PlatformUpdater platformUpdater;
  final Future<String> Function(Uri uri)? _fetchTextOverride;
  final Duration timeout;

  const UpdateService({
    this.platformUpdater = const PlatformUpdater(),
    Future<String> Function(Uri uri)? fetchTextOverride,
    this.timeout = const Duration(seconds: 10),
  }) : _fetchTextOverride = fetchTextOverride;

  static String buildDownloadUrl(String rawUrl, {bool useMirror = false}) {
    final trimmed = rawUrl.trim();
    if (!useMirror || !trimmed.startsWith('https://github.com/')) {
      return trimmed;
    }
    return '$defaultMirrorPrefix$trimmed';
  }

  Future<UpdateCheckResult> checkLatest({
    required String currentAppVersion,
    String? connectedPluginVersion,
  }) async {
    final body = await _fetchReleaseJson(Uri.parse(latestReleaseApiUrl));
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('更新接口返回数据格式异常');
    }
    final release = ReleaseUpdateInfo.fromGitHubJson(
      Map<String, dynamic>.from(decoded),
    );
    if (release.version.isEmpty) {
      throw const FormatException('未能解析最新版本号');
    }

    final normApp = normalizeVersionString(currentAppVersion);
    final hasApp = compareSemVer(release.version, normApp) > 0;
    final hasPlugin = connectedPluginVersion != null &&
        connectedPluginVersion.trim().isNotEmpty &&
        compareSemVer(release.version, connectedPluginVersion) > 0;

    return UpdateCheckResult(
      release: release,
      currentAppVersion: normApp,
      connectedPluginVersion: connectedPluginVersion?.trim().isEmpty == true
          ? null
          : connectedPluginVersion?.trim(),
      hasAppUpdate: hasApp,
      hasPluginUpdate: hasPlugin,
      checkedAt: DateTime.now(),
    );
  }

  Future<String> _fetchReleaseJson(Uri uri) async {
    if (_fetchTextOverride != null) {
      return _fetchTextOverride(uri);
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'HaiLanConnect-Android');
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decodeStream(resp).timeout(timeout);
      if (resp.statusCode == 403 && text.toLowerCase().contains('rate limit')) {
        throw const HttpException('GitHub API 请求频率受限，请稍后再试或直接前往发布页查看');
      }
      if (resp.statusCode != 200) {
        throw HttpException('检查更新失败 (HTTP ${resp.statusCode})');
      }
      return text;
    } on TimeoutException {
      throw const HttpException('连接更新服务器超时，请检查网络或代理设置');
    } finally {
      client.close(force: true);
    }
  }

  /// Streams the release APK into the app's private cache directory (`updates/`),
  /// verifies ZIP/APK magic bytes and expected file length, and returns the local path.
  Future<String> downloadApk({
    required ReleaseAssetInfo asset,
    required String version,
    bool useMirror = false,
    required void Function(DownloadProgress progress) onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    final cacheDirPath = await platformUpdater.getUpdateCacheDir();
    if (cacheDirPath == null || cacheDirPath.isEmpty) {
      throw const FileSystemException('当前平台不支持应用内下载安装，请改用浏览器下载');
    }

    final downloadUrl = buildDownloadUrl(asset.downloadUrl, useMirror: useMirror);
    final uri = Uri.parse(downloadUrl);
    if (!uri.isScheme('https')) {
      throw const HttpException('出于安全策略，仅允许通过 HTTPS 下载安装包');
    }

    final safeVer = version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final cacheDir = Directory(cacheDirPath);
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    final finalFile = File('${cacheDir.path}${Platform.pathSeparator}HaiLanConnect-$safeVer.apk');
    final partFile = File('${finalFile.path}.part');

    // Reuse an already-downloaded valid APK of the exact same version if present
    if (await finalFile.exists()) {
      final existingLen = await finalFile.length();
      final matchesExpected = asset.sizeBytes <= 0 || existingLen == asset.sizeBytes;
      if (matchesExpected && await _hasApkZipMagic(finalFile)) {
        onProgress(
          DownloadProgress(
            receivedBytes: existingLen,
            totalBytes: existingLen,
            bytesPerSecond: 0,
          ),
        );
        return finalFile.path;
      }
      try {
        await finalFile.delete();
      } catch (_) {}
    }

    if (await partFile.exists()) {
      try {
        await partFile.delete();
      } catch (_) {}
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    cancelToken?.attach(() => client.close(force: true));
    IOSink? sink;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set(HttpHeaders.userAgentHeader, 'HaiLanConnect-Android');
      req.followRedirects = true;
      req.maxRedirects = 6;
      final resp = await req.close().timeout(const Duration(seconds: 25));

      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      if (resp.statusCode != 200) {
        throw HttpException('下载失败 (HTTP ${resp.statusCode})');
      }

      final totalBytes = resp.contentLength > 0 ? resp.contentLength : asset.sizeBytes;
      sink = partFile.openWrite();
      int received = 0;
      final sw = Stopwatch()..start();
      int lastEmitMs = 0;
      int lastEmitBytes = 0;
      double smoothedSpeed = 0.0;

      await for (final chunk in resp) {
        if (cancelToken?.isCancelled == true) {
          throw const UpdateCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        final elapsedMs = sw.elapsedMilliseconds;
        if (elapsedMs - lastEmitMs >= 140 || (totalBytes > 0 && received >= totalBytes)) {
          final dtSec = (elapsedMs - lastEmitMs) / 1000.0;
          if (dtSec > 0) {
            final instSpeed = (received - lastEmitBytes) / dtSec;
            smoothedSpeed = smoothedSpeed <= 0
                ? instSpeed
                : (smoothedSpeed * 0.65 + instSpeed * 0.35);
          }
          lastEmitMs = elapsedMs;
          lastEmitBytes = received;
          onProgress(
            DownloadProgress(
              receivedBytes: received,
              totalBytes: totalBytes,
              bytesPerSecond: smoothedSpeed,
            ),
          );
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      if (received <= 0) {
        throw const HttpException('下载的安装包为空');
      }
      if (asset.sizeBytes > 0 && received != asset.sizeBytes) {
        throw HttpException('安装包大小校验不匹配（预期 ${formatBytesCompact(asset.sizeBytes)}，实际 ${formatBytesCompact(received)}）');
      }
      if (!await _hasApkZipMagic(partFile)) {
        throw const HttpException('下载内容不是有效的 APK 文件（镜像可能返回了错误页面，请切换直连重试）');
      }

      await partFile.rename(finalFile.path);
      await _cleanupOldCachedApks(cacheDir, keepPath: finalFile.path);
      return finalFile.path;
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> _hasApkZipMagic(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open();
      final header = await raf.read(4);
      return header.length == 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          header[2] == 0x03 &&
          header[3] == 0x04;
    } catch (_) {
      return false;
    } finally {
      await raf?.close();
    }
  }

  static Future<void> _cleanupOldCachedApks(Directory dir, {required String keepPath}) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path != keepPath) {
          final lower = entity.path.toLowerCase();
          if (lower.endsWith('.apk') || lower.endsWith('.part')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  static String formatBytesCompact(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    double v = bytes.toDouble();
    int u = 0;
    while (v >= 1024 && u < units.length - 1) {
      v /= 1024;
      u++;
    }
    return '${v.toStringAsFixed(u <= 1 ? 0 : 1)} ${units[u]}';
  }
}
