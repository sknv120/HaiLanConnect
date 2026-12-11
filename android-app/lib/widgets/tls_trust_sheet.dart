import 'package:flutter/material.dart';

import '../services/tls_http_client.dart';
import '../theme/flclash_theme.dart';
import 'elastic_motion.dart';
import 'fl_card.dart';

/// Displays an interactive TOFU (Trust-On-First-Use) TLS certificate verification sheet.
/// Returns `true` if the user explicitly confirms trusting & pinning the SHA-256 fingerprint.
Future<bool> showTlsTrustSheet(
  BuildContext context, {
  required UntrustedCertificateException challenge,
}) async {
  final result = await showFlBottomSheet<bool>(
    context: context,
    title: challenge.isMismatch ? 'TLS 证书指纹已变更' : '核对并信任服务器证书',
    subtitle: '${challenge.host}:${challenge.port}',
    builder: (ctx) => _TlsTrustSheetBody(challenge: challenge),
  );
  return result == true;
}

class _TlsTrustSheetBody extends StatelessWidget {
  final UntrustedCertificateException challenge;

  const _TlsTrustSheetBody({required this.challenge});

  String _formatFingerprintTwoLines(String fp) {
    final parts = fp.split(':');
    if (parts.length == 32) {
      return '${parts.take(16).join(':')}\n${parts.skip(16).join(':')}';
    }
    return fp;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mismatch = challenge.isMismatch;
    final accent = mismatch ? scheme.error : scheme.primary;
    final accentBg = mismatch ? scheme.errorContainer : scheme.primaryContainer;
    final accentFg = mismatch ? scheme.onErrorContainer : scheme.onPrimaryContainer;

    final validStr =
        '${challenge.validUntil.year}-${challenge.validUntil.month.toString().padLeft(2, '0')}-${challenge.validUntil.day.toString().padLeft(2, '0')}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Risk / Guidance Banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: accentBg,
            shape: FlShape.all(FlCorner.md),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                mismatch ? Icons.gpp_maybe_rounded : Icons.verified_user_outlined,
                size: 22,
                color: accentFg,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  mismatch
                      ? '警告：此服务器的 TLS 证书与上次固定的指纹不一致！这可能是服务端重新生成了证书，也可能是中间人攻击（MITM）。请在服务端执行 /hailan status 核实无误后再继续。'
                      : '检测到服务端使用了内置自签名 TLS 证书。请在服务端控制台执行 /hailan status，确认下方 SHA-256 指纹完全一致后点击信任并固定。',
                  style: FlText.footnote(context, color: accentFg).copyWith(height: 1.48),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Fingerprint card
        FlGroupedCard(
          dividerIndent: 16,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mismatch ? '新证书 SHA-256 指纹' : '服务器证书 SHA-256 指纹',
                    style: FlText.caption(context, emphasized: true),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _formatFingerprintTwoLines(challenge.sha256Fingerprint),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            if (mismatch && challenge.expectedFingerprint != null)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '原固定 SHA-256 指纹',
                      style: FlText.caption(context, emphasized: true, color: scheme.error),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatFingerprintTwoLines(challenge.expectedFingerprint!),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 1.45,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '主题: ${challenge.subject.isEmpty ? "HaiLanConnect" : challenge.subject}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlText.caption(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('有效期至 $validStr', style: FlText.caption(context)),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        Row(
          children: [
            Expanded(
              child: ElasticPress(
                onTap: () => Navigator.pop(context, false),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: FlSurfaceLevel.block.colorOf(scheme),
                    shape: FlShape.full,
                  ),
                  child: Text(
                    '取消连接',
                    style: FlText.subheadline(context, emphasized: true),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElasticPress(
                maxScaleBoost: 0.04,
                onTap: () => Navigator.pop(context, true),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: accent,
                    shape: FlShape.full,
                  ),
                  child: Text(
                    mismatch ? '确认更换并固定证书' : '信任并固定此证书',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: mismatch ? scheme.onError : scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
