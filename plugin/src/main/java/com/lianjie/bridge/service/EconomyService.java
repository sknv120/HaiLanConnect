package com.lianjie.bridge.service;

import org.bukkit.Bukkit;
import org.bukkit.OfflinePlayer;
import org.bukkit.plugin.java.JavaPlugin;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure Vault Economy bridge (does NOT register any built-in economy provider).
 * Automatically delegates to whatever Vault-compatible economy plugin is installed
 * (e.g., EssentialsX, XConomy, CMI, GemsEconomy).
 */
public final class EconomyService {

    private final JavaPlugin plugin;
    private volatile VaultEconomyHook hook;

    public EconomyService(JavaPlugin plugin) {
        this.plugin = plugin;
        refreshHook();
    }

    public void refreshHook() {
        if (!Bukkit.getPluginManager().isPluginEnabled("Vault")) {
            this.hook = null;
            return;
        }
        try {
            VaultEconomyHook candidate = new VaultEconomyHook(plugin);
            this.hook = candidate.isHooked() ? candidate : null;
        } catch (Throwable t) {
            this.hook = null;
        }
    }

    private VaultEconomyHook ensureHook() {
        VaultEconomyHook current = this.hook;
        if (current == null || !current.isHooked()) {
            refreshHook();
            current = this.hook;
        }
        return current;
    }

    public boolean isAvailable() {
        return ensureHook() != null;
    }

    public String getProviderName() {
        VaultEconomyHook current = ensureHook();
        return current != null ? current.getProviderName() : "";
    }

    public String getCurrencySingular() {
        VaultEconomyHook current = ensureHook();
        return current != null ? current.getCurrencySingular() : "";
    }

    public String getCurrencyPlural() {
        VaultEconomyHook current = ensureHook();
        return current != null ? current.getCurrencyPlural() : "";
    }

    public Map<String, Object> getStatus() {
        VaultEconomyHook current = ensureHook();
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("available", current != null);
        map.put("provider", current != null ? current.getProviderName() : "");
        map.put("currencySingular", current != null ? current.getCurrencySingular() : "");
        map.put("currencyPlural", current != null ? current.getCurrencyPlural() : "");
        return map;
    }

    public Double getBalanceOrNull(OfflinePlayer player) {
        VaultEconomyHook current = ensureHook();
        if (current == null || player == null) {
            return null;
        }
        return current.getBalanceSafe(player);
    }

    public String formatSafe(double amount) {
        VaultEconomyHook current = ensureHook();
        if (current == null) {
            return String.format("%.2f", amount);
        }
        return current.formatSafe(amount);
    }

    public Map<String, Object> getPlayerBalance(OfflinePlayer player) throws Exception {
        VaultEconomyHook current = requireHook();
        return current.getPlayerBalance(player);
    }

    public Map<String, Object> modifyBalance(OfflinePlayer player, String operation, double amount, boolean auditLog) throws Exception {
        VaultEconomyHook current = requireHook();
        return current.modifyBalance(player, operation, amount, auditLog);
    }

    public List<Map<String, Object>> getTopBalances(int limit, int scanLimit) throws Exception {
        VaultEconomyHook current = requireHook();
        return current.getTopBalances(limit, scanLimit);
    }

    private VaultEconomyHook requireHook() {
        VaultEconomyHook current = ensureHook();
        if (current == null) {
            throw new IllegalStateException("未检测到可用的 Vault 经济插件（请安装 Vault 及 EssentialsX / XConomy / CMI 等经济插件）");
        }
        return current;
    }
}
