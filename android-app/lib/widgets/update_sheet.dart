import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/bridge_controller.dart';
import '../services/update_service.dart';
import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'fl_card.dart';
import 'fl_controls.dart';
import 'fl_toast.dart';

/// Displays the full HaiLanConnect update sheet with App + Paper plugin version
/// comparison, release notes, in-app APK downloader & installer, and browser fallback.
Future<void> showUpdateSheet(
  BuildContext context, {
  required BridgeController controller,
  required UpdateCheckResult result,
}) async {
  await showFlBottomSheet<void>(
    context: context,
    title: result.hasAnyUpdate ? '发现新版本 v${result.release.version}' : '版本已是最新',
    subtitle: result.release.publishedAt != null
        ? '发布于 ${_formatDate(result.release.publishedAt!)}'
        : result.release.tagName,
    builder: (ctx) => _UpdateSheetBody(
      controller: controller,
      result: result,
    ),
  );
}

String _formatDate(DateTime dt) {
  final y = dt.year.toString();
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

class _UpdateSheetBody extends StatefulWidget {
  final BridgeController controller;
  final UpdateCheckResult result;

  const _UpdateSheetBody({
    required this.controller,
    required this.result,
  });

  @override
  State<_UpdateSheetBody> createState() => _UpdateSheetBodyState();
}

class _UpdateSheetBodyState extends State<_UpdateSheetBody> {
  bool _useMirror = false;
  bool _downloading = false;
  bool _awaitingInstallPermission = false;
  DownloadProgress? _progress;
  String? _downloadedApkPath;
  String? _errorText;
  UpdateCancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startInAppDownloadAndInstall() async {
    final apk = widget.result.release.apkAsset;
    if (apk == null || _downloading) return;

    // If already downloaded in this session, trigger install directly
    if (_downloadedApkPath != null) {
      await _launchInstaller(_downloadedApkPath!);
      return;
    }

    final token = UpdateCancelToken();
    setState(() {
      _downloading = true;
      _awaitingInstallPermission = false;
      _errorText = null;
      _progress = DownloadProgress(
        receivedBytes: 0,
        totalBytes: apk.sizeBytes,
        bytesPerSecond: 0,
      );
      _cancelToken = token;
    });

    try {
      final path = await widget.controller.updateService.downloadApk(
        asset: apk,
        version: widget.result.release.version,
        useMirror: _useMirror,
        cancelToken: token,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedApkPath = path;
      });
      await _launchInstaller(path);
    } on UpdateCancelledException {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = null;
      });
      FlToast.info(context, '已取消安装包下载');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorText = e.toString().replaceFirst(RegExp(r'^[A-Za-z]+Exception:\s*'), '');
      });
    } finally {
      _cancelToken = null;
    }
  }

  Future<void> _launchInstaller(String filePath) async {
    try {
      final status = await widget.controller.updateService.platformUpdater.installApk(filePath);
      if (!mounted) return;
      if (status == 'permission_required') {
        setState(() => _awaitingInstallPermission = true);
        FlToast.info(context, '请先开启「允许安装未知应用」权限，返回后点击继续安装');
      } else {
        setState(() => _awaitingInstallPermission = false);
        FlToast.success(context, '已调起系统安装器');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = '无法调起系统安装器: $e';
      });
    }
  }

  Future<void> _openInBrowser(String rawUrl, {bool allowMirror = false}) async {
    final url = allowMirror
        ? UpdateService.buildDownloadUrl(rawUrl, useMirror: _useMirror)
        : rawUrl;
    final ok = await widget.controller.updateService.platformUpdater.openUrl(url);
    if (!mounted) return;
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      FlToast.info(context, '未能拉起浏览器，已将链接复制到剪贴板');
    }
  }

  Future<void> _copyJarLink(ReleaseAssetInfo jar) async {
    final url = UpdateService.buildDownloadUrl(jar.downloadUrl, useMirror: _useMirror);
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    FlToast.success(context, '已复制插件 ${jar.name} 下载链接');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = widget.result;
    final release = r.release;
    final apk = release.apkAsset;
    final jar = release.jarAsset;

    final notesText = release.notes.trim().isEmpty
        ? '本次更新包含功能优化与稳定性改进。'
        : _cleanMarkdownForDisplay(release.notes);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Dual Version Status Comparison (Android App + Connected Paper Plugin)
        FlGroupedCard(
          dividerIndent: 16,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.phone_android_rounded, size: 19, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Android 客户端', style: FlText.subheadline(context, emphasized: true)),
                        const SizedBox(height: 2),
                        Text(
                          '当前 v${r.currentAppVersion}  →  最新 v${release.version}',
                          style: FlText.caption(context),
                        ),
                      ],
                    ),
                  ),
                  FlStatusPill(
                    label: r.hasAppUpdate ? '可更新' : '已是最新',
                    tone: r.hasAppUpdate ? FlPillTone.primary : FlPillTone.ok,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, size: 19, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Paper 服务端插件', style: FlText.subheadline(context, emphasized: true)),
                        const SizedBox(height: 2),
                        Text(
                          r.connectedPluginVersion != null
                              ? '已连接 v${r.connectedPluginVersion}  →  最新 v${release.version}'
                              : '连接服务器后自动比对服务端插件版本',
                          style: FlText.caption(context),
                        ),
                      ],
                    ),
                  ),
                  FlStatusPill(
                    label: r.connectedPluginVersion == null
                        ? '未连接'
                        : (r.hasPluginUpdate ? '建议更新' : '已是最新'),
                    tone: r.connectedPluginVersion == null
                        ? FlPillTone.idle
                        : (r.hasPluginUpdate ? FlPillTone.warn : FlPillTone.ok),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // 2. Scrollable Release Notes
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 190),
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: FlSurfaceLevel.card.colorOf(scheme),
            shape: FlShape.all(FlCorner.md),
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '更新说明',
                  style: FlText.caption(context, emphasized: true, color: scheme.primary),
                ),
                const SizedBox(height: 6),
                Text(
                  notesText,
                  style: FlText.footnote(context).copyWith(height: 1.55),
                ),
              ],
            ),
          ),
        ),

        if (apk != null) ...[
          const SizedBox(height: 12),
          // 3. Optional Mirror Acceleration Toggle
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: ShapeDecoration(
              color: FlSurfaceLevel.card.colorOf(scheme),
              shape: FlShape.all(FlCorner.md),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('国内镜像加速下载', style: FlText.footnote(context, emphasized: true)),
                      const SizedBox(height: 1),
                      Text(
                        'GitHub 直连较慢时开启，下载后自动校验完整性',
                        style: FlText.caption(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FlSwitch(
                  value: _useMirror,
                  onChanged: _downloading ? null : (v) => setState(() => _useMirror = v),
                ),
              ],
            ),
          ),
        ],

        // 4. Download Progress or Error Banner
        if (_downloading && _progress != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.45),
              shape: FlShape.all(FlCorner.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _progress!.totalBytes > 0
                            ? '正在下载 ${UpdateService.formatBytesCompact(_progress!.receivedBytes)} / ${UpdateService.formatBytesCompact(_progress!.totalBytes)}'
                            : '正在下载 ${UpdateService.formatBytesCompact(_progress!.receivedBytes)}',
                        style: FlText.footnote(context, emphasized: true),
                      ),
                    ),
                    if (_progress!.bytesPerSecond > 0)
                      Text(
                        '${UpdateService.formatBytesCompact(_progress!.bytesPerSecond.round())}/s',
                        style: FlText.caption(context, emphasized: true, color: scheme.primary),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: _progress!.fraction,
                    minHeight: 7,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_errorText != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: ShapeDecoration(
              color: scheme.errorContainer,
              shape: FlShape.all(FlCorner.sm),
            ),
            child: Text(
              _errorText!,
              style: FlText.caption(context, color: scheme.onErrorContainer),
            ),
          ),
        ],

        const SizedBox(height: 14),

        // 5. Primary In-App Download & Install Button
        if (apk != null) ...[
          Row(
            children: [
              Expanded(
                child: ElasticPress(
                  onTap: _downloading
                      ? () => _cancelToken?.cancel()
                      : _startInAppDownloadAndInstall,
                  child: Container(
                    height: 46,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: _downloading ? FlSurfaceLevel.block.colorOf(scheme) : scheme.primary,
                      shape: FlShape.full,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _downloading
                              ? Icons.close_rounded
                              : (_downloadedApkPath != null
                                  ? Icons.install_mobile_rounded
                                  : Icons.download_rounded),
                          size: 19,
                          color: _downloading ? scheme.onSurface : scheme.onPrimary,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          _downloading
                              ? '取消下载'
                              : (_awaitingInstallPermission
                                  ? '已开启权限，继续安装'
                                  : (_downloadedApkPath != null
                                      ? '立即安装 APK'
                                      : '应用内下载并安装 (${UpdateService.formatBytesCompact(apk.sizeBytes)})')),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _downloading ? scheme.onSurface : scheme.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        // 6. Secondary Action Row: Browser APK + Copy JAR + Release Page
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (apk != null)
              _SecondaryPillButton(
                icon: Icons.open_in_browser_rounded,
                label: '浏览器下载 APK',
                onTap: () => _openInBrowser(apk.downloadUrl, allowMirror: true),
              ),
            if (jar != null)
              _SecondaryPillButton(
                icon: Icons.copy_rounded,
                label: '复制插件 JAR 链接',
                onTap: () => _copyJarLink(jar),
              ),
            _SecondaryPillButton(
              icon: Icons.launch_rounded,
              label: '打开发布页',
              onTap: () => _openInBrowser(release.htmlUrl),
            ),
          ],
        ),

        if (r.hasAnyUpdate) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () async {
                await widget.controller.ignoreUpdateVersion(release.version);
                if (context.mounted) {
                  Navigator.pop(context);
                  FlToast.info(context, '已忽略 v${release.version} 更新提醒');
                }
              },
              child: Text(
                '忽略此版本提醒',
                style: FlText.caption(context, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ],
    );
  }

  static String _cleanMarkdownForDisplay(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final out = <String>[];
    for (final rawLine in lines) {
      var line = rawLine.trimRight();
      if (line.startsWith('|')) continue;
      if (line.startsWith('**Full Changelog**')) continue;
      line = line.replaceFirst(RegExp(r'^#{1,4}\s*'), '');
      line = line.replaceAll('**', '');
      line = line.replaceAll('`', '');
      if (line.startsWith('- ')) {
        line = '• ${line.substring(2)}';
      }
      out.add(line);
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}

class _SecondaryPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SecondaryPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ElasticPress(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: ShapeDecoration(
          color: FlSurfaceLevel.block.colorOf(scheme),
          shape: FlShape.full,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: scheme.primary),
            const SizedBox(width: 5),
            Text(
              label,
              style: FlText.caption(context, emphasized: true, color: scheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}
