import 'package:flutter/material.dart';

import '../models/system_metrics.dart';
import '../services/bridge_controller.dart';
import '../widgets/fl_card.dart';
import '../widgets/metric_line_chart.dart';

class DashboardPage extends StatelessWidget {
  final BridgeController controller;
  final ValueChanged<int> onSwitchTab;

  const DashboardPage({
    super.key,
    required this.controller,
    required this.onSwitchTab,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = controller.activeProfile;
    final overview = controller.overview;

    return RefreshIndicator(
      onRefresh: () async {
        await controller.refreshOverview();
        await controller.refreshPlayers(silent: true);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          // 1. Active server hero banner (FlClash profile/status style)
          _buildHeroCard(context, profile != null),

          if (profile == null) ...[
            const SizedBox(height: 14),
            FlCard(
              title: '开始使用 LianJie',
              icon: Icons.rocket_launch_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '还没有配置任何 Paper 服务器节点。将 LianJieBridge 插件放入服务端 plugins 目录并启动后，运行 /lianjie uri 获取一键导入链接，然后在“配置”页添加即可。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => onSwitchTab(3),
                    icon: const Icon(Icons.add_link_rounded),
                    label: const Text('前往配置服务器节点'),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),

            // 2. 2-Column Bento Stats Grid (Uptime / VPS Uptime / TPS / Players)
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 600;
                final cols = wide ? 4 : 2;
                final spacing = 12.0;
                final itemWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;

                final tps = overview?.server.tps1m ?? 0.0;
                final tpsColor = tps >= 19.0
                    ? const Color(0xFF10B981)
                    : (tps >= 16.0 ? const Color(0xFFF59E0B) : scheme.error);

                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    SizedBox(
                      width: itemWidth,
                      child: _BentoMetricTile(
                        title: '服务器运行时间',
                        icon: Icons.timer_outlined,
                        value: overview != null
                            ? formatDurationZh(overview.server.uptimeMs)
                            : '--',
                        subtitle: overview != null
                            ? 'Java ${overview.jvm.javaVersion} · ${overview.jvm.threadCount} 线程'
                            : '等待数据...',
                        accent: scheme.primary,
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _BentoMetricTile(
                        title: 'VPS 运行时间',
                        icon: Icons.dns_outlined,
                        value: overview != null
                            ? formatDurationZh(overview.vps.vpsUptimeMs)
                            : '--',
                        subtitle: overview != null
                            ? '${overview.vps.hostname} (${overview.vps.osArch})'
                            : '宿主机状态',
                        accent: scheme.tertiary,
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _BentoMetricTile(
                        title: 'TPS / MSPT',
                        icon: Icons.speed_rounded,
                        value: overview != null
                            ? '${overview.server.tps1m.toStringAsFixed(2)} TPS'
                            : '--',
                        subtitle: overview != null
                            ? 'MSPT ${overview.server.mspt.toStringAsFixed(1)}ms · 5m ${overview.server.tps5m.toStringAsFixed(1)}'
                            : 'Paper Tick',
                        accent: overview != null ? tpsColor : scheme.primary,
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _BentoMetricTile(
                        title: '在线玩家',
                        icon: Icons.groups_2_outlined,
                        value: overview != null
                            ? '${overview.server.onlinePlayers} / ${overview.server.maxPlayers}'
                            : '--',
                        subtitle: overview != null
                            ? '${overview.server.worldsCount} 世界 · ${overview.server.loadedChunks} 区块 · ${overview.server.totalEntities} 实体'
                            : '点击管理玩家',
                        accent: const Color(0xFF2B7FFF),
                        onTap: () => onSwitchTab(1),
                      ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 12),

            // 3. VPS CPU Live Sparkline Card (FlClash Traffic Graph Style)
            FlCard(
              title: 'VPS 处理器负载 (CPU)',
              icon: Icons.memory_rounded,
              trailing: overview != null
                  ? FlStatusPill(
                      label: '${overview.vps.cpuCores} 核',
                      color: scheme.primary,
                    )
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        overview != null
                            ? '${overview.vps.systemCpuPercent.toStringAsFixed(1)}%'
                            : '--%',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (overview != null)
                        Expanded(
                          child: Text(
                            'MC 进程 ${overview.vps.processCpuPercent.toStringAsFixed(1)}% · Load ${overview.vps.loadAvg1m.toStringAsFixed(2)} / ${overview.vps.loadAvg5m.toStringAsFixed(2)} / ${overview.vps.loadAvg15m.toStringAsFixed(2)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  MetricLineChart(
                    minY: 0,
                    maxY: 100,
                    unitSuffix: '%',
                    series: [
                      ChartSeries(
                        label: 'VPS 总 CPU',
                        values: controller.metricHistory.map((e) => e.systemCpu).toList(),
                        color: scheme.primary,
                      ),
                      ChartSeries(
                        label: 'MC 进程 CPU',
                        values: controller.metricHistory.map((e) => e.processCpu).toList(),
                        color: const Color(0xFF10B981),
                        fillArea: false,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 4. VPS RAM + JVM Heap Live Card
            FlCard(
              title: '内存监控 (VPS 物理内存 & JVM 堆)',
              icon: Icons.storage_rounded,
              trailing: overview != null
                  ? FlStatusPill(
                      label: '${overview.vps.memoryUsagePercent.toStringAsFixed(1)}%',
                      color: overview.vps.memoryUsagePercent > 85
                          ? scheme.error
                          : scheme.secondary,
                    )
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (overview != null) ...[
                    _MemoryProgressRow(
                      label: 'VPS 物理内存',
                      usedText: formatBytes(overview.vps.usedMemoryBytes),
                      totalText: formatBytes(overview.vps.totalMemoryBytes),
                      ratio: (overview.vps.memoryUsagePercent / 100.0).clamp(0.0, 1.0),
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 10),
                    _MemoryProgressRow(
                      label: 'JVM 堆内存',
                      usedText: formatBytes(overview.jvm.heapUsedBytes),
                      totalText: formatBytes(overview.jvm.heapMaxBytes),
                      ratio: (overview.jvm.heapUsagePercent / 100.0).clamp(0.0, 1.0),
                      color: const Color(0xFFF59E0B),
                    ),
                    if (overview.vps.swapTotalBytes > 0) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Swap 交换分区: ${formatBytes(overview.vps.swapUsedBytes)} / ${formatBytes(overview.vps.swapTotalBytes)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                  ],
                  MetricLineChart(
                    minY: 0,
                    maxY: 100,
                    unitSuffix: '%',
                    series: [
                      ChartSeries(
                        label: 'VPS 内存',
                        values: controller.metricHistory.map((e) => e.vpsRamPercent).toList(),
                        color: scheme.primary,
                      ),
                      ChartSeries(
                        label: 'JVM 堆',
                        values: controller.metricHistory.map((e) => e.jvmHeapPercent).toList(),
                        color: const Color(0xFFF59E0B),
                        fillArea: false,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 5. Integrations & Quick Actions Card
            FlCard(
              title: '插件联动与快捷操作',
              icon: Icons.extension_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FlStatusPill(
                        label: overview?.integrations.vaultAvailable == true
                            ? 'Vault · ${overview!.integrations.economyProvider}'
                            : 'Vault 经济未接入',
                        icon: Icons.account_balance_wallet_outlined,
                        color: overview?.integrations.vaultAvailable == true
                            ? const Color(0xFF10B981)
                            : scheme.outline,
                      ),
                      FlStatusPill(
                        label: overview?.integrations.luckPermsAvailable == true
                            ? 'LuckPerms 已连接'
                            : 'LuckPerms 未安装',
                        icon: Icons.verified_user_outlined,
                        color: overview?.integrations.luckPermsAvailable == true
                            ? scheme.primary
                            : scheme.outline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => _openBroadcastDialog(context),
                        icon: const Icon(Icons.campaign_outlined, size: 18),
                        label: const Text('全服公告'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => onSwitchTab(2),
                        icon: const Icon(Icons.terminal_rounded, size: 18),
                        label: const Text('实时控制台'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => controller.refreshOverview(),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('刷新指标'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeroCard(BuildContext context, bool hasProfile) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = controller.activeProfile;
    final overview = controller.overview;

    final (statusLabel, statusColor, pulsing) = switch (controller.connectionState) {
      BridgeConnectionState.connected => (
          controller.wsLatencyMs != null ? '已连接 · ${controller.wsLatencyMs}ms' : '已连接',
          const Color(0xFF10B981),
          true,
        ),
      BridgeConnectionState.connecting => ('连接中...', const Color(0xFF2B7FFF), true),
      BridgeConnectionState.reconnecting => ('重连中...', const Color(0xFFF59E0B), true),
      BridgeConnectionState.error => ('连接失败', scheme.error, false),
      BridgeConnectionState.disconnected => ('未连接', scheme.outline, false),
    };

    return FlCard(
      highlighted: controller.isConnected,
      onTap: () => onSwitchTab(3),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              controller.isConnected ? Icons.hub_rounded : Icons.hub_outlined,
              color: statusColor,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        hasProfile
                            ? (overview?.server.name.isNotEmpty == true
                                ? overview!.server.name
                                : profile!.name)
                            : '未选择服务器',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FlStatusPill(
                      label: statusLabel,
                      color: statusColor,
                      pulsingDot: pulsing,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  hasProfile
                      ? (overview != null
                          ? '${profile!.endpointLabel} · ${overview.server.bukkitVersion}'
                          : (controller.lastError ?? profile!.endpointLabel))
                      : '点击配置 Paper 服务器节点',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }

  Future<void> _openBroadcastDialog(BuildContext context) async {
    final api = controller.apiClient;
    if (api == null) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送全服公告'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: '输入要广播给所有在线玩家的消息...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('发送')),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;
    try {
      final msg = await api.playerAction(action: 'broadcast', value: ctrl.text.trim());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }
}

class _BentoMetricTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final String value;
  final String subtitle;
  final Color accent;
  final VoidCallback? onTap;

  const _BentoMetricTile({
    required this.title,
    required this.icon,
    required this.value,
    required this.subtitle,
    required this.accent,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return FlCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryProgressRow extends StatelessWidget {
  final String label;
  final String usedText;
  final String totalText;
  final double ratio;
  final Color color;

  const _MemoryProgressRow({
    required this.label,
    required this.usedText,
    required this.totalText,
    required this.ratio,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(
              '$usedText / $totalText',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 7,
            backgroundColor: scheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
