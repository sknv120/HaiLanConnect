package com.lianjie.bridge.service;

import org.bukkit.Bukkit;
import org.bukkit.plugin.java.JavaPlugin;

import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Classloader-safe wrapper around LuckPerms v5 API.
 */
public final class LuckPermsService {

    private final JavaPlugin plugin;
    private volatile LuckPermsHook hook;

    public LuckPermsService(JavaPlugin plugin) {
        this.plugin = plugin;
        refreshHook();
    }

    public void refreshHook() {
        if (!Bukkit.getPluginManager().isPluginEnabled("LuckPerms")) {
            this.hook = null;
            return;
        }
        try {
            LuckPermsHook candidate = new LuckPermsHook(plugin);
            this.hook = candidate.isHooked() ? candidate : null;
        } catch (Throwable t) {
            this.hook = null;
        }
    }

    private LuckPermsHook ensureHook() {
        LuckPermsHook current = this.hook;
        if (current == null || !current.isHooked()) {
            refreshHook();
            current = this.hook;
        }
        return current;
    }

    public boolean isAvailable() {
        return ensureHook() != null;
    }

    public PlayerMeta getPlayerMetaQuietly(UUID uuid) {
        LuckPermsHook current = ensureHook();
        if (current == null || uuid == null) {
            return PlayerMeta.EMPTY;
        }
        return current.getPlayerMetaQuietly(uuid);
    }

    public List<Map<String, Object>> listGroups() {
        return requireHook().listGroups();
    }

    public Map<String, Object> createGroup(String name, int weight, boolean auditLog) {
        return requireHook().createGroup(name, weight, auditLog);
    }

    public void deleteGroup(String name, boolean auditLog) {
        requireHook().deleteGroup(name, auditLog);
    }

    public Map<String, Object> modifyGroup(
            String groupName,
            String action,
            String node,
            boolean value,
            int priority,
            long durationSeconds,
            boolean auditLog
    ) {
        return requireHook().modifyGroup(groupName, action, node, value, priority, durationSeconds, auditLog);
    }

    public Map<String, Object> getUserDetails(UUID uuid, String fallbackName) {
        return requireHook().getUserDetails(uuid, fallbackName);
    }

    public Map<String, Object> modifyUser(
            UUID uuid,
            String fallbackName,
            String action,
            String target,
            boolean value,
            int priority,
            long durationSeconds,
            boolean auditLog
    ) {
        return requireHook().modifyUser(uuid, fallbackName, action, target, value, priority, durationSeconds, auditLog);
    }

    private LuckPermsHook requireHook() {
        LuckPermsHook current = ensureHook();
        if (current == null) {
            throw new IllegalStateException("未检测到 LuckPerms 插件，请先在服务端安装并启用 LuckPerms");
        }
        return current;
    }

    public record PlayerMeta(String primaryGroup, String prefix, String suffix) {
        public static final PlayerMeta EMPTY = new PlayerMeta("", "", "");
    }
}
