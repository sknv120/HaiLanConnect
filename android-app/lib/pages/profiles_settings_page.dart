import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/server_profile.dart';
import '../services/api_client.dart';
import '../services/bridge_controller.dart';
import '../theme/flclash_theme.dart';
import '../widgets/elastic_motion.dart';
import '../widgets/fl_card.dart';
import '../widgets/fl_controls.dart';
import '../widgets/fl_navigation_dock.dart';

class ProfilesSettingsPage extends StatelessWidget {
  final BridgeController controller;

  const ProfilesSettingsPage({super.key, required this.controller});

  Future<void> _openProfileEditor(BuildContext context, {ServerProfile? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final hostCtrl = TextEditingController(text: existing?.host ?? '');
    final portCtrl = TextEditingController(text: (existing?.port ?? 25580).toString());
    final tokenCtrl = TextEditingController(text: existing?.token ?? '');
    bool useTls = existing?.useTls ?? false;
    bool obscureToken = true;

    final saved = await showModalBottomSheet<ServerProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    existing == null ? '添加 Paper 服务器节点' : '编辑服务器节点',
                    style: FlText.title2(ctx),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '节点名称',
                      hintText: '例如：主生存服 / Paper 1.21',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: hostCtrl,
                          decoration: const InputDecoration(
                            labelText: 'VPS 地址 / 域名',
                            hintText: '如 1.2.3.4 或 mc.example.com',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: portCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '桥接端口',
                            hintText: '25580',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: tokenCtrl,
                    obscureText: obscureToken,
                    decoration: InputDecoration(
                      labelText: '安全令牌 (Token)',
                      hintText: '来自服务端 /hailan token',
                      suffixIcon: IconButton(
                        icon: Icon(obscureToken ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setInner(() => obscureToken = !obscureToken),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '启用 HTTPS / WSS 加密',
                              style: FlText.subheadline(ctx, emphasized: true),
                            ),
                            Text(
                              '若前端挂了 Nginx/Caddy TLS 反代请开启',
                              style: FlText.caption(ctx),
                            ),
                          ],
                        ),
                      ),
                      FlSwitch(
                        value: useTls,
                        onChanged: (v) => setInner(() => useTls = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        final host = hostCtrl.text.trim();
                        final token = tokenCtrl.text.trim();
                        final port = int.tryParse(portCtrl.text.trim()) ?? 25580;
                        if (host.isEmpty || token.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('请填写服务器地址与安全 Token')),
                          );
                          return;
                        }
                        final profile = ServerProfile(
                          id: existing?.id ?? 'srv_${DateTime.now().millisecondsSinceEpoch}',
                          name: nameCtrl.text.trim().isEmpty ? host : nameCtrl.text.trim(),
                          host: host,
                          port: port.clamp(1, 65535),
                          token: token,
                          useTls: useTls,
                        );
                        Navigator.pop(ctx, profile);
                      },
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('保存并连接'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (saved != null) {
      await controller.saveProfile(saved, selectAfterSave: true);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存节点 ${saved.name}')),
        );
      }
    }
  }

  Future<void> _openImportUriDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = clip?.text?.trim() ?? '';
    if (clipText.startsWith('hailan://') || clipText.startsWith('lianjie://')) {
      ctrl.text = clipText;
    }

    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('一键导入连接链接'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '在服务端控制台执行 /hailan uri 获取链接并粘贴到下方：',
              style: FlText.footnote(ctx),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'hailan://connect?host=...&port=25580&token=...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入')),
        ],
      ),
    );

    if (ok != true) return;
    final parsed = ServerProfile.tryParseUri(ctrl.text);
    if (parsed == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('链接格式无效，请确认以 hailan://connect? 开头并包含 host 与 token'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return;
    }

    await controller.saveProfile(parsed, selectAfterSave: true);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入并切换到 ${parsed.name}')),
      );
    }
  }

  Future<void> _testProfile(BuildContext context, ServerProfile profile) async {
    final sw = Stopwatch()..start();
    try {
      final api = BridgeApiClient(profile, timeout: const Duration(seconds: 8));
      final overview = await api.fetchOverview();
      sw.stop();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '连接成功 (${sw.elapsedMilliseconds}ms) · ${overview.server.name} · TPS ${overview.server.tps1m.toStringAsFixed(1)}',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('测试失败: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topPad = FlFloatingHeader.topClearance(context);
    final bottomPad = FlDockInsetScope.of(context);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: EdgeInsets.fromLTRB(16, topPad + 4, 16, bottomPad + 20),
      children: [
        // 1. Server Profiles Section (iOS 27 / FlClash Inset-Grouped Card)
        FlSectionHeader(
          title: '服务器节点',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElasticPress(
                onTap: () => _openImportUriDialog(context),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: ShapeDecoration(
                    color: FlSurfaceLevel.card.colorOf(scheme),
                    shape: FlShape.full,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.link_rounded, size: 16, color: scheme.onSurface),
                      const SizedBox(width: 5),
                      Text(
                        '导入',
                        style: FlText.caption(context, emphasized: true, color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElasticPress(
                onTap: () => _openProfileEditor(context),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: ShapeDecoration(
                    color: scheme.primary,
                    shape: FlShape.full,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: scheme.onPrimary),
                      const SizedBox(width: 4),
                      Text(
                        '添加',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        if (controller.profiles.isEmpty)
          FlDashboardCard(
            radius: FlCorner.listGroup,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  '暂无服务器配置，点击右上角“导入”或“添加”创建节点',
                  style: FlText.footnote(context),
                ),
              ),
            ),
          )
        else
          FlGroupedCard(
            dividerIndent: 68,
            showShadow: true,
            children: controller.profiles.map((p) {
              final isSelected = controller.activeProfile?.id == p.id;
              return FlPressSurface(
                borderRadius: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                onTap: () => controller.selectProfile(p.id),
                child: Row(
                  children: [
                    CookieBadge(
                      active: isSelected,
                      icon: Icons.dns_rounded,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FlText.subheadline(context, emphasized: true),
                                ),
                              ),
                              if (p.useTls) ...[
                                const SizedBox(width: 6),
                                const FlStatusPill(label: 'TLS', tone: FlPillTone.ok),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            p.endpointLabel,
                            style: FlText.caption(context).copyWith(fontFamily: 'monospace'),
                          ),
                        ],
                      ),
                    ),
                    if (isSelected)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(Icons.check_rounded, size: 20, color: scheme.primary),
                      ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
                      onSelected: (action) async {
                        switch (action) {
                          case 'test':
                            await _testProfile(context, p);
                            break;
                          case 'copy':
                            await Clipboard.setData(ClipboardData(text: p.toShareUri()));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制导入链接')),
                              );
                            }
                            break;
                          case 'edit':
                            await _openProfileEditor(context, existing: p);
                            break;
                          case 'delete':
                            await controller.deleteProfile(p.id);
                            break;
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'test', child: Text('测试连通性')),
                        PopupMenuItem(value: 'copy', child: Text('复制分享链接')),
                        PopupMenuItem(value: 'edit', child: Text('编辑配置')),
                        PopupMenuItem(value: 'delete', child: Text('删除节点')),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          ),

        const SizedBox(height: 14),
        FlGroupedCard(
          showShadow: true,
          children: [
            _SettingsSwitchRow(
              icon: Icons.science_outlined,
              title: '本地演示模式 (Demo)',
              subtitle: '无需部署服务端，完整预览实时曲线、经济、权限组与控制台',
              value: controller.isDemoMode,
              onChanged: (enabled) {
                if (enabled) {
                  controller.enterDemoMode();
                } else {
                  controller.exitDemoMode();
                }
              },
              showCookieIcon: controller.isDemoMode,
            ),
          ],
        ),

        const SizedBox(height: 20),

        // 2. Liquid Glass & Visual Appearance Section (FlClash v0.9.5 Theme Controls)
        const FlSectionHeader(title: '液态玻璃与外观'),
        FlGroupedCard(
          dividerIndent: 16,
          showShadow: true,
          children: [
            // Theme Mode Segmented Control
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('深浅色模式', style: FlText.subheadline(context, emphasized: true)),
                  const SizedBox(height: 10),
                  FlSegmentedControl<ThemeMode>(
                    items: const [
                      (ThemeMode.system, '跟随系统'),
                      (ThemeMode.light, '浅色'),
                      (ThemeMode.dark, '深色'),
                    ],
                    selected: controller.themeMode,
                    onChanged: controller.setThemeMode,
                  ),
                ],
              ),
            ),

            // Liquid Glass master toggle
            _SettingsSwitchRow(
              icon: Icons.auto_awesome_rounded,
              title: '液态玻璃效果 (Liquid Glass)',
              subtitle: '浮动导航栏、顶栏按钮与按压水滴折射光效',
              value: controller.liquidGlassEnabled,
              onChanged: controller.setLiquidGlassEnabled,
              showCookieIcon: true,
            ),

            // High-quality GLSL refraction toggle
            if (controller.liquidGlassEnabled)
              _SettingsSwitchRow(
                icon: Icons.blur_on_rounded,
                title: '极致光学折射 (GLSL Shader)',
                subtitle: '开启边缘折射与微弱色散，关闭可切换轻量化高斯模糊',
                value: controller.liquidGlassHighQuality,
                onChanged: controller.setLiquidGlassHighQuality,
              ),

            // Pure black AMOLED toggle
            _SettingsSwitchRow(
              icon: Icons.contrast_rounded,
              title: '纯黑暗色模式 (AMOLED)',
              subtitle: '深色模式下画布使用纯黑，保留清晰卡片阶梯层次',
              value: controller.pureBlack,
              onChanged: controller.setPureBlack,
            ),

            // Dynamic Material You color toggle
            _SettingsSwitchRow(
              icon: Icons.color_lens_outlined,
              title: '系统壁纸动态取色',
              subtitle: 'Android 12+ 自动提取壁纸强调色',
              value: controller.useDynamicColor,
              onChanged: controller.setUseDynamicColor,
            ),

            // Curated FlClash color swatches
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('强调色', style: FlText.subheadline(context, emphasized: true)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: List.generate(FlClashTheme.presets.length, (idx) {
                      final preset = FlClashTheme.presets[idx];
                      final selected =
                          controller.seedColorIndex == idx && !controller.useDynamicColor;
                      return ElasticPress(
                        maxScaleBoost: 0.14,
                        onTap: () async {
                          if (controller.useDynamicColor) {
                            await controller.setUseDynamicColor(false);
                          }
                          await controller.setSeedColorIndex(idx);
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: preset.color,
                                shape: BoxShape.circle,
                                boxShadow: selected
                                    ? [
                                        BoxShadow(
                                          color: preset.color.withValues(alpha: 0.45),
                                          blurRadius: 12,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: selected
                                  ? const Icon(Icons.check_rounded, color: Colors.white, size: 19)
                                  : null,
                            ),
                            const SizedBox(height: 5),
                            Text(preset.name, style: FlText.caption(context)),
                          ],
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 20),

        // 3. About Section
        const FlSectionHeader(title: '关于'),
        FlGroupedCard(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'HaiLanConnect v1.2.0 · Liquid Glass Edition\n配合 Paper 1.21.x 插件 HaiLanConnect 使用，实时监控 VPS CPU / 内存 / 负载热力图 / 运行时长与 TPS，并集成 Vault 经济、LuckPerms 权限组、玩家控制与流式控制台。',
                style: FlText.footnote(context).copyWith(height: 1.55),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showCookieIcon;

  const _SettingsSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.showCookieIcon = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FlPressSurface(
      borderRadius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      onTap: () => onChanged(!value),
      child: Row(
        children: [
          if (showCookieIcon)
            CookieBadge(active: value, icon: icon, size: 38)
          else
            Container(
              width: 38,
              height: 38,
              decoration: ShapeDecoration(
                color: FlSurfaceLevel.block.colorOf(scheme),
                shape: FlShape.all(12),
              ),
              child: Icon(icon, size: 19, color: scheme.onSurfaceVariant),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: FlText.subheadline(context, emphasized: true)),
                const SizedBox(height: 2),
                Text(subtitle, style: FlText.caption(context)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FlSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
