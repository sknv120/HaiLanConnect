import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/server_profile.dart';
import '../services/api_client.dart';
import '../services/bridge_controller.dart';
import '../theme/flclash_theme.dart';
import '../widgets/fl_card.dart';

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
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    existing == null ? '添加 Paper 服务器节点' : '编辑服务器节点',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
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
                      hintText: '来自服务端 /lianjie token',
                      suffixIcon: IconButton(
                        icon: Icon(obscureToken ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setInner(() => obscureToken = !obscureToken),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用 HTTPS / WSS 加密'),
                    subtitle: const Text('若前端挂了 Nginx/Caddy TLS 反向代理请开启'),
                    value: useTls,
                    onChanged: (v) => setInner(() => useTls = v),
                  ),
                  const SizedBox(height: 14),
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
    if (clip?.text != null && clip!.text!.trim().startsWith('lianjie://')) {
      ctrl.text = clip.text!.trim();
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
            const Text(
              '在游戏内或控制台执行 /lianjie uri 获取链接并粘贴到下方：',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'lianjie://connect?host=...&port=25580&token=...',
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
            content: const Text('链接格式无效，请确认以 lianjie://connect? 开头并包含 host 与 token'),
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
      children: [
        // Profiles Section Header
        Row(
          children: [
            Text(
              '服务器节点',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () => _openImportUriDialog(context),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('导入链接'),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: () => _openProfileEditor(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('添加'),
            ),
          ],
        ),
        const SizedBox(height: 10),

        if (controller.profiles.isEmpty)
          FlCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  '暂无服务器配置，点击上方“添加”或“导入链接”创建节点',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          )
        else
          ...controller.profiles.map((p) {
            final isSelected = controller.activeProfile?.id == p.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FlCard(
                highlighted: isSelected,
                padding: const EdgeInsets.all(14),
                onTap: () => controller.selectProfile(p.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isSelected ? Icons.check_circle_rounded : Icons.dns_outlined,
                          color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                          size: 21,
                        ),
                        const SizedBox(width: 10),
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
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (p.useTls) ...[
                                    const SizedBox(width: 6),
                                    const FlStatusPill(label: 'TLS', color: Color(0xFF10B981)),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                p.endpointLabel,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: scheme.onSurfaceVariant,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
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
                  ],
                ),
              ),
            );
          }),

        const SizedBox(height: 16),

        // Appearance Section (FlClash Material You Settings)
        FlCard(
          title: '外观与主题 (FlClash 风格)',
          icon: Icons.palette_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('深浅色模式', style: theme.textTheme.labelMedium),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
                    ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                  ],
                  selected: {controller.themeMode},
                  onSelectionChanged: (set) => controller.setThemeMode(set.first),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('纯黑暗色模式 (AMOLED)'),
                subtitle: const Text('深色主题下使用纯黑画布，贴合 OLED 屏幕'),
                value: controller.pureBlack,
                onChanged: controller.setPureBlack,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('动态取色 (Material You)'),
                subtitle: const Text('Android 12+ 自动提取系统壁纸主题色'),
                value: controller.useDynamicColor,
                onChanged: controller.setUseDynamicColor,
              ),
              const SizedBox(height: 10),
              Text('预设强调色', style: theme.textTheme.labelMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: List.generate(FlClashTheme.presets.length, (idx) {
                  final preset = FlClashTheme.presets[idx];
                  final selected = controller.seedColorIndex == idx && !controller.useDynamicColor;
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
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
                          duration: const Duration(milliseconds: 200),
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: preset.color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected ? scheme.onSurface : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                          child: selected
                              ? const Icon(Icons.check, color: Colors.white, size: 18)
                              : null,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          preset.name,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // About card
        FlCard(
          title: '关于 LianJie',
          icon: Icons.info_outline_rounded,
          child: Text(
            'LianJie v1.0.0\n配合 Paper 1.21.x 服务端插件 LianJieBridge 使用，提供 VPS 宿主机 CPU/内存/运行时长监控、Vault 经济管理、LuckPerms 权限组管理、玩家控制与实时控制台终端。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
  }
}
