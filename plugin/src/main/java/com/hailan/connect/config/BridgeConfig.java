package com.hailan.connect.config;

import org.bukkit.configuration.file.FileConfiguration;
import org.bukkit.plugin.java.JavaPlugin;

import java.security.SecureRandom;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

public final class BridgeConfig {

    private static final String TOKEN_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
    private static final SecureRandom RANDOM = new SecureRandom();

    private final String bindHost;
    private final int port;
    private final String displayName;
    private final String publicHost;
    private final String token;
    private final Set<String> ipWhitelist;
    private final boolean auditLog;
    private final int pushIntervalSeconds;
    private final int consoleHistorySize;
    private final int economyTopScanLimit;

    private BridgeConfig(
            String bindHost,
            int port,
            String displayName,
            String publicHost,
            String token,
            Set<String> ipWhitelist,
            boolean auditLog,
            int pushIntervalSeconds,
            int consoleHistorySize,
            int economyTopScanLimit
    ) {
        this.bindHost = bindHost;
        this.port = port;
        this.displayName = displayName;
        this.publicHost = publicHost;
        this.token = token;
        this.ipWhitelist = Collections.unmodifiableSet(ipWhitelist);
        this.auditLog = auditLog;
        this.pushIntervalSeconds = pushIntervalSeconds;
        this.consoleHistorySize = consoleHistorySize;
        this.economyTopScanLimit = economyTopScanLimit;
    }

    public static BridgeConfig load(JavaPlugin plugin) {
        plugin.saveDefaultConfig();
        plugin.reloadConfig();
        FileConfiguration cfg = plugin.getConfig();

        String token = cfg.getString("security.token", "CHANGE_ME");
        if (token == null || token.isBlank() || "CHANGE_ME".equalsIgnoreCase(token.trim())) {
            token = generateSecureToken(32);
            cfg.set("security.token", token);
            plugin.saveConfig();
            plugin.getLogger().warning("已自动生成 32 位安全认证密钥并写入 plugins/HaiLanConnect/config.yml（出于安全策略，密钥不会输出到控制台，请直接打开配置文件查看或修改）。");
        }

        String bindHost = cfg.getString("server.bind-host", "0.0.0.0");
        int port = Math.max(1, Math.min(65535, cfg.getInt("server.port", 25580)));
        String displayName = cfg.getString("server.display-name", "Paper Server");
        String publicHost = cfg.getString("server.public-host", "");

        List<String> whitelistRaw = cfg.getStringList("security.ip-whitelist");
        Set<String> whitelist = new HashSet<>();
        for (String ip : whitelistRaw) {
            if (ip != null && !ip.isBlank()) {
                whitelist.add(ip.trim());
            }
        }

        boolean auditLog = cfg.getBoolean("security.audit-log", true);
        int pushInterval = Math.max(1, Math.min(60, cfg.getInt("metrics.push-interval-seconds", 2)));
        int historySize = Math.max(50, Math.min(2000, cfg.getInt("metrics.console-history-size", 300)));
        int topScanLimit = Math.max(20, Math.min(5000, cfg.getInt("economy.top-scan-limit", 300)));

        return new BridgeConfig(
                bindHost,
                port,
                displayName,
                publicHost == null ? "" : publicHost.trim(),
                token.trim(),
                whitelist,
                auditLog,
                pushInterval,
                historySize,
                topScanLimit
        );
    }

    public static String generateSecureToken(int length) {
        StringBuilder sb = new StringBuilder(length);
        for (int i = 0; i < length; i++) {
            sb.append(TOKEN_CHARS.charAt(RANDOM.nextInt(TOKEN_CHARS.length())));
        }
        return sb.toString();
    }

    public String getBindHost() {
        return bindHost;
    }

    public int getPort() {
        return port;
    }

    public String getDisplayName() {
        return displayName;
    }

    public String getPublicHost() {
        return publicHost;
    }

    public String getToken() {
        return token;
    }

    public Set<String> getIpWhitelist() {
        return ipWhitelist;
    }

    public boolean isIpAllowed(String remoteIp) {
        if (ipWhitelist.isEmpty()) {
            return true;
        }
        return remoteIp != null && ipWhitelist.contains(remoteIp);
    }

    public boolean isAuditLog() {
        return auditLog;
    }

    public int getPushIntervalSeconds() {
        return pushIntervalSeconds;
    }

    public int getConsoleHistorySize() {
        return consoleHistorySize;
    }

    public int getEconomyTopScanLimit() {
        return economyTopScanLimit;
    }
}
