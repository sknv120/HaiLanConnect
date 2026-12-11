package com.hailan.connect;

import com.hailan.connect.config.BridgeConfig;
import com.hailan.connect.service.ConsoleService;
import com.hailan.connect.service.EconomyService;
import com.hailan.connect.service.LuckPermsService;
import com.hailan.connect.service.PlayerService;
import com.hailan.connect.service.SystemMetricsService;
import com.hailan.connect.web.BridgeHttpHandler;
import com.hailan.connect.web.EmbeddedBridgeServer;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Bukkit;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.command.PluginCommand;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.event.player.PlayerQuitEvent;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.scheduler.BukkitTask;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

public final class HaiLanConnectPlugin extends JavaPlugin implements Listener {

    private BridgeConfig bridgeConfig;
    private SystemMetricsService metricsService;
    private ConsoleService consoleService;
    private EconomyService economyService;
    private LuckPermsService luckPermsService;
    private PlayerService playerService;
    private EmbeddedBridgeServer webServer;

    private BukkitTask mainThreadSamplerTask;
    private BukkitTask metricsPushTask;

    @Override
    public void onEnable() {
        getServer().getPluginManager().registerEvents(this, this);
        PluginCommand cmd = getCommand("hailan");
        if (cmd != null) {
            cmd.setExecutor(this);
            cmd.setTabCompleter(this);
        }

        startBridge();
    }

    @Override
    public void onDisable() {
        stopBridge();
    }

    private void startBridge() {
        this.bridgeConfig = BridgeConfig.load(this);
        this.metricsService = new SystemMetricsService(
                getDataFolder().toPath().resolve("heatmap-cache.json")
        );
        this.economyService = new EconomyService(this);
        this.luckPermsService = new LuckPermsService(this);
        this.playerService = new PlayerService(this, economyService, luckPermsService);
        this.consoleService = new ConsoleService(
                this,
                bridgeConfig.getConsoleHistorySize(),
                bridgeConfig.getToken()
        );

        BridgeHttpHandler httpHandler = new BridgeHttpHandler(
                getPluginMeta().getVersion(),
                bridgeConfig,
                metricsService,
                consoleService,
                playerService,
                economyService,
                luckPermsService
        );

        this.webServer = new EmbeddedBridgeServer(
                this,
                bridgeConfig,
                httpHandler,
                metricsService,
                consoleService,
                economyService,
                luckPermsService
        );

        this.consoleService.setLiveListener(entry -> {
            if (webServer != null) {
                webServer.broadcastEvent("console_log", entry.toMap());
            }
        });
        this.consoleService.start();

        try {
            this.webServer.start();
            getLogger().info("HaiLanConnect HTTP/WS 服务已启动于 "
                    + bridgeConfig.getBindHost() + ":" + bridgeConfig.getPort());
        } catch (Exception e) {
            getLogger().severe("无法启动 HaiLanConnect 服务（端口 " + bridgeConfig.getPort() + "）: " + e.getMessage());
            return;
        }

        // Initial main-thread sample & periodic sampling every 2 seconds
        metricsService.sampleMainThread();
        long intervalTicks = Math.max(20L, bridgeConfig.getPushIntervalSeconds() * 20L);
        this.mainThreadSamplerTask = Bukkit.getScheduler().runTaskTimer(
                this,
                metricsService::sampleMainThread,
                20L,
                intervalTicks
        );

        // Async periodic sampler & push to connected WebSocket clients
        this.metricsPushTask = Bukkit.getScheduler().runTaskTimerAsynchronously(
                this,
                () -> {
                    metricsService.sampleAsyncSystemMetrics();
                    if (webServer != null && webServer.getConnectedClientCount() > 0) {
                        Map<String, Object> overview = metricsService.buildOverview(
                                bridgeConfig, economyService, luckPermsService
                        );
                        webServer.broadcastEvent("metrics", overview);
                    }
                },
                30L,
                intervalTicks
        );

        // Refresh Vault & LuckPerms hooks 1 tick after full server startup in case softdepends register late
        Bukkit.getScheduler().runTaskLater(this, () -> {
            economyService.refreshHook();
            luckPermsService.refreshHook();
            getLogger().info("联动状态 -> Vault 经济: "
                    + (economyService.isAvailable() ? economyService.getProviderName() : "未检测到")
                    + " | LuckPerms: "
                    + (luckPermsService.isAvailable() ? "已连接" : "未检测到"));
        }, 1L);
    }

    private void stopBridge() {
        if (mainThreadSamplerTask != null) {
            mainThreadSamplerTask.cancel();
            mainThreadSamplerTask = null;
        }
        if (metricsPushTask != null) {
            metricsPushTask.cancel();
            metricsPushTask = null;
        }
        if (metricsService != null) {
            metricsService.saveHeatmapCache();
            metricsService = null;
        }
        if (consoleService != null) {
            consoleService.stop();
            consoleService = null;
        }
        if (webServer != null) {
            webServer.stop();
            webServer = null;
        }
    }

    @EventHandler(priority = EventPriority.MONITOR)
    public void onPlayerJoin(PlayerJoinEvent event) {
        broadcastPlayerDelta("join", event.getPlayer().getName(), Bukkit.getOnlinePlayers().size());
    }

    @EventHandler(priority = EventPriority.MONITOR)
    public void onPlayerQuit(PlayerQuitEvent event) {
        int remaining = Math.max(0, Bukkit.getOnlinePlayers().size() - 1);
        broadcastPlayerDelta("quit", event.getPlayer().getName(), remaining);
    }

    private void broadcastPlayerDelta(String eventType, String playerName, int onlineCount) {
        EmbeddedBridgeServer server = this.webServer;
        if (server == null || server.getConnectedClientCount() == 0) {
            return;
        }
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("event", eventType);
        payload.put("player", playerName);
        payload.put("onlineCount", onlineCount);
        payload.put("timestampMs", System.currentTimeMillis());
        server.broadcastEvent("players_changed", payload);
    }

    @Override
    public boolean onCommand(CommandSender sender, Command command, String label, String[] args) {
        if (!sender.hasPermission("hailanconnect.admin")) {
            sender.sendMessage(Component.text("你没有权限执行此指令。", NamedTextColor.RED));
            return true;
        }

        String sub = args.length > 0 ? args[0].toLowerCase(Locale.ROOT) : "status";
        switch (sub) {
            case "status" -> {
                sender.sendMessage(Component.text("==== HaiLanConnect 状态 ====", NamedTextColor.AQUA));
                sender.sendMessage(Component.text("监听地址: " + bridgeConfig.getBindHost() + ":" + bridgeConfig.getPort(), NamedTextColor.GRAY));
                sender.sendMessage(Component.text("已连接 App 数: " + (webServer != null ? webServer.getConnectedClientCount() : 0), NamedTextColor.GRAY));
                sender.sendMessage(Component.text("Vault 经济: " + (economyService.isAvailable() ? economyService.getProviderName() : "未连接"), NamedTextColor.GRAY));
                sender.sendMessage(Component.text("LuckPerms: " + (luckPermsService.isAvailable() ? "已连接" : "未连接"), NamedTextColor.GRAY));
            }
            case "reload" -> {
                stopBridge();
                startBridge();
                sender.sendMessage(Component.text("[HaiLanConnect] 配置与桥接服务已重新加载。", NamedTextColor.GREEN));
            }
            case "token", "uri" -> {
                sender.sendMessage(Component.text(
                        "[HaiLanConnect] 出于安全策略，认证密钥绝不会输出到控制台或聊天栏，请直接打开服务端 plugins/HaiLanConnect/config.yml 查看或修改 security.token。",
                        NamedTextColor.RED
                ));
            }
            default -> sender.sendMessage(Component.text("用法: /hailan <status|reload>", NamedTextColor.YELLOW));
        }
        return true;
    }

    @Override
    public List<String> onTabComplete(CommandSender sender, Command command, String alias, String[] args) {
        if (args.length == 1) {
            String prefix = args[0].toLowerCase(Locale.ROOT);
            return List.of("status", "reload").stream()
                    .filter(s -> s.startsWith(prefix))
                    .toList();
        }
        return List.of();
    }
}
