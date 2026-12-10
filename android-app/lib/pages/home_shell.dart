import 'package:flutter/material.dart';

import '../services/bridge_controller.dart';
import 'console_page.dart';
import 'dashboard_page.dart';
import 'players_page.dart';
import 'profiles_settings_page.dart';

class HomeShell extends StatefulWidget {
  final BridgeController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  static const _titles = ['仪表盘', '玩家与权限经济', '实时控制台', '配置与外观'];

  void _switchTab(int index) {
    setState(() => _tabIndex = index);
    if (index == 1) {
      widget.controller.refreshPlayers(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ctrl = widget.controller;

    final pages = [
      DashboardPage(controller: ctrl, onSwitchTab: _switchTab),
      PlayersPage(controller: ctrl),
      ConsolePage(controller: ctrl),
      ProfilesSettingsPage(controller: ctrl),
    ];

    final isWide = MediaQuery.of(context).size.width >= 720;

    // Signature FlClash Dashboard floating action button (Connect / Disconnect toggle)
    final Widget? fab = _tabIndex == 0 && ctrl.activeProfile != null
        ? FloatingActionButton.extended(
            onPressed: () => ctrl.toggleConnection(),
            backgroundColor: ctrl.isActive ? scheme.errorContainer : scheme.primaryContainer,
            foregroundColor: ctrl.isActive ? scheme.onErrorContainer : scheme.onPrimaryContainer,
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Icon(
                ctrl.isActive ? Icons.stop_rounded : Icons.play_arrow_rounded,
                key: ValueKey<bool>(ctrl.isActive),
              ),
            ),
            label: Text(
              ctrl.isConnected
                  ? '断开连接'
                  : (ctrl.isActive ? '取消连接' : '连接服务器'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          )
        : null;

    if (isWide) {
      return Scaffold(
        floatingActionButton: fab,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _tabIndex,
                onDestinationSelected: _switchTab,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.view_in_ar_rounded, color: scheme.primary),
                  ),
                ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.space_dashboard_outlined),
                    selectedIcon: Icon(Icons.space_dashboard_rounded),
                    label: Text('仪表盘'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.groups_outlined),
                    selectedIcon: Icon(Icons.groups_rounded),
                    label: Text('管理'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.terminal_outlined),
                    selectedIcon: Icon(Icons.terminal_rounded),
                    label: Text('控制台'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.tune_outlined),
                    selectedIcon: Icon(Icons.tune_rounded),
                    label: Text('配置'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    AppBar(
                      title: Text(_titles[_tabIndex]),
                      actions: _buildAppBarActions(context),
                    ),
                    Expanded(
                      child: IndexedStack(index: _tabIndex, children: pages),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.view_in_ar_rounded, size: 18, color: scheme.primary),
            ),
            const SizedBox(width: 10),
            Text(_titles[_tabIndex]),
          ],
        ),
        actions: _buildAppBarActions(context),
      ),
      body: IndexedStack(index: _tabIndex, children: pages),
      floatingActionButton: fab,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _switchTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard_rounded),
            label: '仪表盘',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups_rounded),
            label: '管理',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal_rounded),
            label: '控制台',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: '配置',
          ),
        ],
      ),
    );
  }

  List<Widget> _buildAppBarActions(BuildContext context) {
    final ctrl = widget.controller;
    return [
      if (_tabIndex != 0 && ctrl.activeProfile != null)
        IconButton(
          tooltip: ctrl.isActive ? '断开连接' : '连接服务器',
          onPressed: () => ctrl.toggleConnection(),
          icon: Icon(
            ctrl.isConnected
                ? Icons.cloud_done_rounded
                : (ctrl.isActive ? Icons.sync_rounded : Icons.cloud_off_rounded),
            color: ctrl.isConnected
                ? const Color(0xFF10B981)
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      const SizedBox(width: 4),
    ];
  }
}
