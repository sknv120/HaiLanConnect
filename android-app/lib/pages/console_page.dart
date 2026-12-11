import 'package:flutter/material.dart';

import '../models/console_log.dart';
import '../services/bridge_controller.dart';
import '../theme/flclash_theme.dart';
import '../widgets/elastic_motion.dart';
import '../widgets/fl_card.dart';
import '../widgets/fl_controls.dart';
import '../widgets/fl_navigation_dock.dart';
import '../widgets/fl_toast.dart';
import '../widgets/liquid_glass.dart';

class ConsolePage extends StatefulWidget {
  final BridgeController controller;

  const ConsolePage({super.key, required this.controller});

  @override
  State<ConsolePage> createState() => _ConsolePageState();
}

class _ConsolePageState extends State<ConsolePage> {
  final TextEditingController _cmdCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  String _levelFilter = 'ALL';
  bool _autoScroll = true;
  bool _sending = false;
  int _lastLogCount = 0;

  static const _quickCommands = [
    'list',
    'tps',
    'save-all',
    'gc',
    'lp sync',
    'whitelist list',
  ];

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottomIfNeeded(int currentCount) {
    if (_autoScroll && currentCount != _lastLogCount) {
      _lastLogCount = currentCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Future<void> _sendCommand([String? override]) async {
    final cmd = (override ?? _cmdCtrl.text).trim();
    if (cmd.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final msg = await widget.controller.sendConsoleCommand(cmd);
      if (override == null) {
        _cmdCtrl.clear();
      }
      if (mounted && msg.isNotEmpty) {
        FlToast.success(context, msg);
      }
    } catch (e) {
      if (mounted) {
        FlToast.error(context, e.toString());
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'ERROR':
      case 'FATAL':
        return const Color(0xFFFF6B81);
      case 'WARN':
        return const Color(0xFFFBBF24);
      case 'DEBUG':
      case 'TRACE':
        return const Color(0xFF94A3B8);
      default:
        return const Color(0xFF4ADE80);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topPad = FlFloatingHeader.topClearance(context);
    final bottomPad = FlDockInsetScope.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final effectiveBottom = keyboardInset > 0 ? keyboardInset + 8.0 : bottomPad + 4.0;

    final allLogs = widget.controller.consoleLogs;
    final filtered = _levelFilter == 'ALL'
        ? allLogs
        : allLogs.where((e) => e.level == _levelFilter).toList();

    if (widget.controller.isConnected && !widget.controller.canReadConsole) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, effectiveBottom),
        child: Center(
          child: FlDashboardCard(
            radius: FlCorner.listGroup,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 42, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    '控制台访问受限',
                    style: FlText.title2(context),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前认证密钥角色为「${widget.controller.currentRole.labelZh}」，出于安全策略，仅管理员 (admin) 密钥可查看实时控制台日志并执行服务端指令。',
                    textAlign: TextAlign.center,
                    style: FlText.footnote(context).copyWith(height: 1.55),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    _scrollToBottomIfNeeded(filtered.length);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, topPad + 4, 16, effectiveBottom),
      child: Column(
        children: [
          // Connected morphing filter bar + circular elastic tools
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                FlConnectedButtonBar<String>(
                  items: const [
                    ('ALL', '全部'),
                    ('INFO', 'INFO'),
                    ('WARN', 'WARN'),
                    ('ERROR', 'ERROR'),
                  ],
                  selected: _levelFilter,
                  onChanged: (lv) => setState(() => _levelFilter = lv),
                ),
                const SizedBox(width: 8),
                _MiniCircleToggle(
                  icon: _autoScroll
                      ? Icons.vertical_align_bottom_rounded
                      : Icons.pause_rounded,
                  tooltip: _autoScroll ? '自动滚屏：开' : '自动滚屏：关',
                  active: _autoScroll,
                  onTap: () => setState(() => _autoScroll = !_autoScroll),
                ),
                const SizedBox(width: 6),
                _MiniCircleToggle(
                  icon: Icons.history_rounded,
                  tooltip: '拉取历史日志',
                  active: false,
                  onTap: () => widget.controller.reloadConsoleHistory(),
                ),
                const SizedBox(width: 6),
                _MiniCircleToggle(
                  icon: Icons.cleaning_services_outlined,
                  tooltip: '清空当前视图',
                  active: false,
                  onTap: widget.controller.clearConsoleLocal,
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Elevated borderless 28dp superellipse obsidian terminal with top/bottom mist fade
          Expanded(
            child: FlDashboardCard(
              radius: FlCorner.xxl,
              backgroundColor: scheme.brightness == Brightness.dark
                  ? const Color(0xFF0C0E13)
                  : const Color(0xFF151821),
              padding: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.controller.isConnected
                              ? '已连接控制台，等待实时日志输出...'
                              : '未连接到服务器，请点击顶部状态胶囊连接节点',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontFamily: 'monospace',
                            fontSize: 13,
                          ),
                        ),
                      ),
                    )
                  : ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) {
                        if (bounds.height <= 40) {
                          return const LinearGradient(
                            colors: [Colors.black, Colors.black],
                          ).createShader(bounds);
                        }
                        final topStop = (18.0 / bounds.height).clamp(0.0, 0.2);
                        final botStop = (1.0 - 20.0 / bounds.height).clamp(0.8, 1.0);
                        return LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: const [
                            Colors.transparent,
                            Colors.black,
                            Colors.black,
                            Colors.transparent,
                          ],
                          stops: [0.0, topStop, botStop, 1.0],
                        ).createShader(bounds);
                      },
                      child: SelectionArea(
                        child: ListView.builder(
                          controller: _scrollCtrl,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final ConsoleLogEntry entry = filtered[index];
                            final lvColor = _levelColor(entry.level);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 4.5),
                              child: RichText(
                                text: TextSpan(
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontFamilyFallback: ['Roboto'],
                                    fontSize: 12,
                                    height: 1.44,
                                    color: Color(0xFFE5EAF2),
                                  ),
                                  children: [
                                    TextSpan(
                                      text: '${entry.formattedTime} ',
                                      style: const TextStyle(color: Color(0xFF64748B)),
                                    ),
                                    TextSpan(
                                      text: '${entry.level} ',
                                      style: TextStyle(
                                        color: lvColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    TextSpan(
                                      text: '${entry.logger} ',
                                      style: const TextStyle(color: Color(0xFF93C5FD)),
                                    ),
                                    TextSpan(text: entry.message),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ),

          const SizedBox(height: 10),

          // Borderless elastic quick command pills
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _quickCommands.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cmd = _quickCommands[index];
                return ElasticPress(
                  onTap: () => _sendCommand(cmd),
                  maxScaleBoost: 0.08,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: FlSurfaceLevel.card.colorOf(scheme),
                      shape: FlShape.full,
                    ),
                    child: Text(
                      '/$cmd',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 10),

          // Floating Glass Command Bar + Elastic Circular Send Button
          Row(
            children: [
              Expanded(
                child: LiquidGlassPane(
                  style: LiquidGlassStyle.regular(scheme),
                  borderRadius: FlCorner.full,
                  holdPadding: 8.0,
                  shadows: FlShadows.dock(context),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox(
                    height: 46,
                    child: Row(
                      children: [
                        Text(
                          '/',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _cmdCtrl,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendCommand(),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontFamilyFallback: ['Roboto'],
                              fontSize: 14,
                            ),
                            decoration: const InputDecoration(
                              filled: false,
                              isCollapsed: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: '输入控制台指令...',
                            ),
                          ),
                        ),
                        if (widget.controller.commandHistory.isNotEmpty)
                          PopupMenuButton<String>(
                            tooltip: '历史指令',
                            icon: Icon(
                              Icons.history_rounded,
                              size: 19,
                              color: scheme.onSurfaceVariant,
                            ),
                            onSelected: (value) {
                              _cmdCtrl.text = value;
                              _cmdCtrl.selection = TextSelection.fromPosition(
                                TextPosition(offset: value.length),
                              );
                            },
                            itemBuilder: (ctx) => widget.controller.commandHistory
                                .take(12)
                                .map((h) => PopupMenuItem(value: h, child: Text(h)))
                                .toList(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElasticPress(
                onTap: _sending ? null : () => _sendCommand(),
                maxScaleBoost: 0.14,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: ShapeDecoration(
                    color: scheme.primary,
                    shape: FlShape.full,
                    shadows: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.32),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Center(
                    child: _sending
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Icon(Icons.arrow_upward_rounded, size: 22, color: scheme.onPrimary),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniCircleToggle extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _MiniCircleToggle({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: ElasticPress(
        onTap: onTap,
        maxScaleBoost: 0.12,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 36,
          height: 36,
          decoration: ShapeDecoration(
            color: active ? scheme.primary : FlSurfaceLevel.card.colorOf(scheme),
            shape: FlShape.full,
          ),
          child: Icon(
            icon,
            size: 18,
            color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
