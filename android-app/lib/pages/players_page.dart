import 'package:flutter/material.dart';

import '../models/economy_models.dart';
import '../models/luckperms_models.dart';
import '../models/player_models.dart';
import '../services/bridge_controller.dart';
import '../widgets/fl_card.dart';
import '../widgets/group_detail_sheet.dart';
import '../widgets/player_detail_sheet.dart';

class PlayersPage extends StatefulWidget {
  final BridgeController controller;

  const PlayersPage({super.key, required this.controller});

  @override
  State<PlayersPage> createState() => _PlayersPageState();
}

class _PlayersPageState extends State<PlayersPage> {
  int _section = 0; // 0: Players, 1: Economy, 2: LuckPerms, 3: Bans
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshCurrentSection(silent: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshCurrentSection({bool silent = false}) async {
    switch (_section) {
      case 0:
      case 3:
        await widget.controller.refreshPlayers(silent: silent);
        break;
      case 1:
        await widget.controller.refreshEconomy(silent: silent);
        break;
      case 2:
        await widget.controller.refreshLuckPermsGroups(silent: silent);
        break;
    }
  }

  Future<void> _lookupOfflinePlayerDialog() async {
    final api = widget.controller.apiClient;
    if (api == null) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('查询任意玩家（支持离线）'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '玩家名称或 UUID',
            hintText: '输入曾登录过服务器的玩家名',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('查询')),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;

    try {
      final player = await api.lookupPlayer(ctrl.text.trim());
      if (!mounted) return;
      await PlayerDetailSheet.show(
        context,
        controller: widget.controller,
        player: player,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _createGroupDialog() async {
    final api = widget.controller.apiClient;
    if (api == null) return;
    final nameCtrl = TextEditingController();
    final weightCtrl = TextEditingController(text: '10');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建 LuckPerms 权限组'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '权限组名称',
                hintText: '如 vip / mvp / helper',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: weightCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '权重 (数字越大优先级越高)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('创建')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;

    try {
      await api.createLuckPermsGroup(
        name: nameCtrl.text.trim(),
        weight: int.tryParse(weightCtrl.text.trim()) ?? 0,
      );
      await widget.controller.refreshLuckPermsGroups(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已创建权限组 ${nameCtrl.text.trim()}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _unbanPlayer(BannedPlayerInfo banned) async {
    final api = widget.controller.apiClient;
    if (api == null) return;
    try {
      final msg = await api.playerAction(
        action: 'unban',
        target: banned.uuid.isNotEmpty ? banned.uuid : banned.name,
      );
      await widget.controller.refreshPlayers(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        // Segmented Navigation (FlClash pill tab switcher)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('玩家')),
                ButtonSegment(value: 1, label: Text('经济')),
                ButtonSegment(value: 2, label: Text('权限组')),
                ButtonSegment(value: 3, label: Text('封禁')),
              ],
              selected: {_section},
              onSelectionChanged: (set) {
                setState(() => _section = set.first);
                _refreshCurrentSection(silent: false);
              },
            ),
          ),
        ),

        // Toolbar row for players/groups
        if (_section == 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: '搜索在线玩家 / 权限组...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _lookupOfflinePlayerDialog,
                  icon: const Icon(Icons.person_search_rounded, size: 18),
                  label: const Text('离线查'),
                ),
              ],
            ),
          )
        else if (_section == 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '共 ${widget.controller.luckPermsGroups.length} 个 LuckPerms 权限组',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _createGroupDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建权限组'),
                ),
              ],
            ),
          ),

        // Main content
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _refreshCurrentSection(silent: false),
            child: switch (_section) {
              0 => _buildOnlinePlayersList(context),
              1 => _buildEconomyTab(context),
              2 => _buildGroupsTab(context),
              _ => _buildBannedTab(context),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOnlinePlayersList(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    if (ctrl.activeProfile == null) {
      return _emptyState('请先配置并连接服务器');
    }
    if (ctrl.loadingPlayers && ctrl.playersOverview == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (ctrl.playersError != null && ctrl.playersOverview == null) {
      return _emptyState(ctrl.playersError!, isError: true);
    }

    final all = ctrl.playersOverview?.online ?? const <PlayerInfo>[];
    final filtered = _searchQuery.isEmpty
        ? all
        : all.where((p) {
            return p.name.toLowerCase().contains(_searchQuery) ||
                p.primaryGroup.toLowerCase().contains(_searchQuery) ||
                p.world.toLowerCase().contains(_searchQuery);
          }).toList();

    if (filtered.isEmpty) {
      return _emptyState(
        all.isEmpty ? '当前没有在线玩家\n可点击右上角“离线查”管理离线玩家' : '未找到匹配的在线玩家',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final p = filtered[index];
        final pingColor = p.ping < 80
            ? const Color(0xFF10B981)
            : (p.ping < 180 ? const Color(0xFFF59E0B) : scheme.error);

        return FlCard(
          padding: const EdgeInsets.all(14),
          onTap: () => PlayerDetailSheet.show(
            context,
            controller: widget.controller,
            player: p,
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: scheme.primaryContainer,
                child: Text(
                  p.name.isNotEmpty ? p.name[0].toUpperCase() : '?',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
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
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (p.primaryGroup.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          FlStatusPill(label: p.primaryGroup, color: scheme.primary),
                        ],
                        if (p.op) ...[
                          const SizedBox(width: 6),
                          const FlStatusPill(label: 'OP', color: Color(0xFFF59E0B)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          '${p.world} · ${p.gameMode}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        Text(
                          'HP ${p.health.toStringAsFixed(0)}/${p.maxHealth.toStringAsFixed(0)}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        if (p.balance != null)
                          Text(
                            p.balanceFormatted.isNotEmpty
                                ? p.balanceFormatted
                                : p.balance!.toStringAsFixed(2),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FlStatusPill(label: '${p.ping}ms', color: pingColor),
                  const SizedBox(height: 6),
                  Icon(Icons.tune_rounded, size: 18, color: scheme.onSurfaceVariant),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEconomyTab(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    if (ctrl.loadingEconomy && ctrl.economyTop == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (ctrl.economyError != null && ctrl.economyTop == null) {
      return _emptyState(ctrl.economyError!, isError: true);
    }

    final top = ctrl.economyTop;
    if (top == null || !top.status.available) {
      return _emptyState('服务端未检测到 Vault 经济插件\n（支持 EssentialsX / XConomy / CMI 等）');
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        FlCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Vault 经济引擎: ${top.status.provider}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '点击任意玩家行可直接管理余额与权限组',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '查询/修改任意玩家余额',
                onPressed: _lookupOfflinePlayerDialog,
                icon: const Icon(Icons.person_search_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (top.entries.isEmpty)
          FlCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  '暂无玩家经济记录',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          )
        else
          ...top.entries.map((entry) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildEconomyEntryCard(context, entry),
              )),
      ],
    );
  }

  Widget _buildEconomyEntryCard(BuildContext context, EconomyRankEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final rankColor = switch (entry.rank) {
      1 => const Color(0xFFF59E0B),
      2 => const Color(0xFF94A3B8),
      3 => const Color(0xFFCD7F32),
      _ => scheme.primary,
    };

    return FlCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => PlayerDetailSheet.show(
        context,
        controller: widget.controller,
        player: PlayerInfo(
          uuid: entry.uuid,
          name: entry.name,
          displayName: entry.name,
          online: entry.online,
          balance: entry.balance,
          balanceFormatted: entry.formatted,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: rankColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '#${entry.rank}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: rankColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      entry.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    if (entry.online) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFF10B981),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  entry.online ? '在线' : '离线',
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            entry.formatted.isNotEmpty ? entry.formatted : entry.balance.toStringAsFixed(2),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupsTab(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    if (ctrl.loadingGroups && ctrl.luckPermsGroups.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (ctrl.groupsError != null && ctrl.luckPermsGroups.isEmpty) {
      return _emptyState(ctrl.groupsError!, isError: true);
    }
    if (ctrl.luckPermsGroups.isEmpty) {
      return _emptyState('暂无 LuckPerms 权限组数据');
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: ctrl.luckPermsGroups.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final LpGroupInfo g = ctrl.luckPermsGroups[index];
        return FlCard(
          padding: const EdgeInsets.all(14),
          onTap: () => GroupDetailSheet.show(
            context,
            controller: widget.controller,
            group: g,
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          g.name,
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        FlStatusPill(label: '权重 ${g.weight}', color: scheme.primary),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${g.permissionCount} 个权限节点'
                      '${g.prefix.isNotEmpty ? ' · 前缀: ${g.prefix}' : ''}'
                      '${g.parents.isNotEmpty ? ' · 继承: ${g.parents.join(", ")}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBannedTab(BuildContext context) {
    final banned = widget.controller.playersOverview?.banned ?? const <BannedPlayerInfo>[];
    final scheme = Theme.of(context).colorScheme;

    if (banned.isEmpty) {
      return _emptyState('当前没有被封禁的玩家');
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: banned.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final b = banned[index];
        return FlCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.block_rounded, color: scheme.error),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          b.name,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                        const SizedBox(width: 8),
                        FlStatusPill(
                          label: b.isPermanent ? '永久' : '限时',
                          color: scheme.error,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '原因: ${b.reason.isEmpty ? "无" : b.reason} · 来源: ${b.source}',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: () => _unbanPlayer(b),
                child: const Text('解封'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _emptyState(String text, {bool isError = false}) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 80),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                Icon(
                  isError ? Icons.error_outline_rounded : Icons.inbox_outlined,
                  size: 44,
                  color: isError ? scheme.error : scheme.outline,
                ),
                const SizedBox(height: 12),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isError ? scheme.error : scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
