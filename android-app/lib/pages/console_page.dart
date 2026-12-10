import 'package:flutter/material.dart';

import '../models/console_log.dart';
import '../services/bridge_controller.dart';
import '../theme/flclash_theme.dart';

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
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            duration: const Duration(seconds: 2),
          ),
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
        return const Color(0xFF34D399);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final allLogs = widget.controller.consoleLogs;
    final filtered = _levelFilter == 'ALL'
        ? allLogs
        : allLogs.where((e) => e.level == _levelFilter).toList();

    _scrollToBottomIfNeeded(filtered.length);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        children: [
          // Filter + Action bar
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...['ALL', 'INFO', 'WARN', 'ERROR'].map((lv) {
                  final selected = _levelFilter == lv;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(lv == 'ALL' ? '全部' : lv),
                      selected: selected,
                      onSelected: (_) => setState(() => _levelFilter = lv),
                    ),
                  );
                }),
                FilterChip(
                  avatar: Icon(
                    _autoScroll ? Icons.vertical_align_bottom : Icons.pause,
                    size: 16,
                  ),
                  label: const Text('自动滚屏'),
                  selected: _autoScroll,
                  onSelected: (v) => setState(() => _autoScroll = v),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: '重新拉取历史日志',
                  onPressed: () => widget.controller.reloadConsoleHistory(),
                  icon: const Icon(Icons.history_rounded, size: 19),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: '清空当前视图',
                  onPressed: widget.controller.clearConsoleLocal,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Terminal Output Box (FlClash rounded dark terminal container)
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFF0C0F14),
                borderRadius: BorderRadius.circular(FlClashTheme.cardRadius),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        widget.controller.isConnected
                            ? '已连接控制台，等待实时日志输出...'
                            : '未连接到服务器，请先在仪表盘或配置页连接节点',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    )
                  : SelectionArea(
                      child: ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final ConsoleLogEntry entry = filtered[index];
                          final lvColor = _levelColor(entry.level);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: RichText(
                              text: TextSpan(
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  height: 1.42,
                                  color: Color(0xFFE2E8F0),
                                ),
                                children: [
                                  TextSpan(
                                    text: '[${entry.formattedTime}] ',
                                    style: const TextStyle(color: Color(0xFF64748B)),
                                  ),
                                  TextSpan(
                                    text: '[${entry.level}] ',
                                    style: TextStyle(
                                      color: lvColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '${entry.logger}: ',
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

          const SizedBox(height: 8),

          // Quick commands strip
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _quickCommands.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final cmd = _quickCommands[index];
                return ActionChip(
                  label: Text(
                    '/$cmd',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                  onPressed: () => _sendCommand(cmd),
                );
              },
            ),
          ),

          const SizedBox(height: 8),

          // Command input bar
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cmdCtrl,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendCommand(),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '输入控制台指令（无需 /）...',
                    prefixText: '/ ',
                    suffixIcon: widget.controller.commandHistory.isEmpty
                        ? null
                        : PopupMenuButton<String>(
                            tooltip: '历史指令',
                            icon: const Icon(Icons.history, size: 20),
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
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _sending ? null : () => _sendCommand(),
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
