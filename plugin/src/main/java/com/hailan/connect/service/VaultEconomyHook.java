package com.hailan.connect.service;

import net.milkbowl.vault.economy.Economy;
import net.milkbowl.vault.economy.EconomyResponse;
import org.bukkit.Bukkit;
import org.bukkit.OfflinePlayer;
import org.bukkit.entity.Player;
import org.bukkit.plugin.RegisteredServiceProvider;
import org.bukkit.plugin.java.JavaPlugin;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.TimeUnit;

final class VaultEconomyHook {

    @FunctionalInterface
    interface SyncExecutor {
        <T> T callSync(Callable<T> task, long timeoutSeconds) throws Exception;
    }

    private static final long TOP_CACHE_TTL_MS = 10_000L;

    private final JavaPlugin plugin;
    private final Economy economy;
    private final SyncExecutor syncExecutor;
    private volatile TopCache topCache;

    VaultEconomyHook(JavaPlugin plugin) {
        this.plugin = plugin;
        RegisteredServiceProvider<Economy> rsp = Bukkit.getServicesManager().getRegistration(Economy.class);
        this.economy = rsp != null ? rsp.getProvider() : null;
        this.syncExecutor = new SyncExecutor() {
            @Override
            public <T> T callSync(Callable<T> task, long timeoutSeconds) throws Exception {
                return Bukkit.getScheduler().callSyncMethod(plugin, task).get(timeoutSeconds, TimeUnit.SECONDS);
            }
        };
    }

    VaultEconomyHook(JavaPlugin plugin, Economy economy, SyncExecutor syncExecutor) {
        this.plugin = plugin;
        this.economy = economy;
        this.syncExecutor = syncExecutor;
    }

    boolean isHooked() {
        return economy != null && economy.isEnabled();
    }

    String getProviderName() {
        return economy != null ? safeString(economy.getName()) : "";
    }

    String getCurrencySingular() {
        return economy != null ? safeString(economy.currencyNameSingular()) : "";
    }

    String getCurrencyPlural() {
        return economy != null ? safeString(economy.currencyNamePlural()) : "";
    }

    double getBalanceSafe(OfflinePlayer player) {
        try {
            return economy.getBalance(player);
        } catch (Throwable t) {
            return 0.0;
        }
    }

    String formatSafe(double amount) {
        try {
            return economy.format(amount);
        } catch (Throwable t) {
            return String.format(Locale.US, "%.2f", amount);
        }
    }

    Map<String, Object> getPlayerBalance(OfflinePlayer player) throws Exception {
        return syncExecutor.callSync(() -> {
            double balance = economy.getBalance(player);
            Map<String, Object> map = new LinkedHashMap<>();
            map.put("uuid", player.getUniqueId().toString());
            map.put("name", player.getName() != null ? player.getName() : player.getUniqueId().toString());
            map.put("online", player.isOnline());
            map.put("balance", round2(balance));
            map.put("formatted", formatSafe(balance));
            map.put("provider", getProviderName());
            return map;
        }, 10);
    }

    Map<String, Object> modifyBalance(OfflinePlayer player, String operation, double amount, boolean auditLog) throws Exception {
        if (operation == null || operation.isBlank()) {
            throw new IllegalArgumentException("operation 不能为空（支持 add / remove / set）");
        }
        if (Double.isNaN(amount) || Double.isInfinite(amount) || amount < 0) {
            throw new IllegalArgumentException("金额必须为非负有效数字");
        }

        String op = operation.trim().toLowerCase(Locale.ROOT);
        return syncExecutor.callSync(() -> {
            if (!economy.hasAccount(player)) {
                economy.createPlayerAccount(player);
            }
            double oldBalance = economy.getBalance(player);
            EconomyResponse response;

            switch (op) {
                case "add", "give", "deposit" -> {
                    response = economy.depositPlayer(player, amount);
                }
                case "remove", "take", "withdraw" -> {
                    double toWithdraw = Math.min(amount, Math.max(0.0, oldBalance));
                    response = economy.withdrawPlayer(player, toWithdraw);
                }
                case "set" -> {
                    double delta = amount - oldBalance;
                    if (Math.abs(delta) < 0.0001) {
                        response = new EconomyResponse(0, oldBalance, EconomyResponse.ResponseType.SUCCESS, "");
                    } else if (delta > 0) {
                        response = economy.depositPlayer(player, delta);
                    } else {
                        response = economy.withdrawPlayer(player, -delta);
                    }
                }
                default -> throw new IllegalArgumentException("不支持的经济操作: " + operation + "（支持 add / remove / set）");
            }

            if (response != null && !response.transactionSuccess()) {
                throw new IllegalStateException("Vault 经济操作失败: " + safeString(response.errorMessage));
            }

            double newBalance = economy.getBalance(player);
            topCache = null; // Invalidate top balances cache immediately after balance edits
            if (auditLog) {
                plugin.getLogger().info("[App Economy] " + op + " " + amount + " -> "
                        + (player.getName() != null ? player.getName() : player.getUniqueId())
                        + " (" + formatSafe(oldBalance) + " -> " + formatSafe(newBalance) + ")");
            }

            Map<String, Object> result = new LinkedHashMap<>();
            result.put("uuid", player.getUniqueId().toString());
            result.put("name", player.getName() != null ? player.getName() : player.getUniqueId().toString());
            result.put("operation", op);
            result.put("oldBalance", round2(oldBalance));
            result.put("newBalance", round2(newBalance));
            result.put("formatted", formatSafe(newBalance));
            return result;
        }, 10);
    }

    List<Map<String, Object>> getTopBalances(int limit, int scanLimit) throws Exception {
        int clampedLimit = Math.max(1, Math.min(100, limit));
        int clampedScan = Math.max(clampedLimit, Math.min(5000, scanLimit));

        long now = System.currentTimeMillis();
        TopCache cached = this.topCache;
        if (cached != null
                && (now - cached.cachedAtMs) < TOP_CACHE_TTL_MS
                && cached.scanLimit == clampedScan
                && cached.limit >= clampedLimit) {
            return cached.entries.size() <= clampedLimit
                    ? cached.entries
                    : new ArrayList<>(cached.entries.subList(0, clampedLimit));
        }

        List<Map<String, Object>> computed = syncExecutor.callSync(() -> {
            Set<UUID> seen = new LinkedHashSet<>();
            List<OfflinePlayer> candidates = new ArrayList<>();

            // Always include all online players first
            for (Player online : Bukkit.getOnlinePlayers()) {
                if (seen.add(online.getUniqueId())) {
                    candidates.add(online);
                }
            }

            // Fill remaining scan quota with most recently active offline players
            OfflinePlayer[] allOffline = Bukkit.getOfflinePlayers();
            Arrays.sort(allOffline, Comparator.comparingLong(OfflinePlayer::getLastSeen).reversed());
            for (OfflinePlayer offline : allOffline) {
                if (candidates.size() >= clampedScan) {
                    break;
                }
                if (offline.getName() == null || offline.getName().isBlank()) {
                    continue;
                }
                if (seen.add(offline.getUniqueId())) {
                    candidates.add(offline);
                }
            }

            List<BalanceEntry> entries = new ArrayList<>(candidates.size());
            for (OfflinePlayer p : candidates) {
                double bal = getBalanceSafe(p);
                entries.add(new BalanceEntry(
                        p.getUniqueId().toString(),
                        p.getName() != null ? p.getName() : p.getUniqueId().toString(),
                        p.isOnline(),
                        bal
                ));
            }

            entries.sort(Comparator.comparingDouble(BalanceEntry::balance).reversed());

            List<Map<String, Object>> top = new ArrayList<>(Math.min(clampedLimit, entries.size()));
            int rank = 1;
            for (BalanceEntry entry : entries) {
                if (rank > clampedLimit) {
                    break;
                }
                Map<String, Object> item = new LinkedHashMap<>();
                item.put("rank", rank++);
                item.put("uuid", entry.uuid);
                item.put("name", entry.name);
                item.put("online", entry.online);
                item.put("balance", round2(entry.balance));
                item.put("formatted", formatSafe(entry.balance));
                top.add(item);
            }
            return top;
        }, 15);

        this.topCache = new TopCache(System.currentTimeMillis(), clampedLimit, clampedScan, computed);
        return computed;
    }

    private record TopCache(long cachedAtMs, int limit, int scanLimit, List<Map<String, Object>> entries) {
    }

    private static double round2(double val) {
        return Math.round(val * 100.0) / 100.0;
    }

    private static String safeString(String s) {
        return s == null ? "" : s;
    }

    private record BalanceEntry(String uuid, String name, boolean online, double balance) {
    }
}
