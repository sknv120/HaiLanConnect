package com.hailan.connect.service;

import org.apache.logging.log4j.LogManager;
import org.apache.logging.log4j.core.LogEvent;
import org.apache.logging.log4j.core.Logger;
import org.apache.logging.log4j.core.appender.AbstractAppender;
import org.apache.logging.log4j.core.config.Property;
import org.bukkit.Bukkit;
import org.bukkit.plugin.java.JavaPlugin;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;
import java.util.regex.Pattern;

public final class ConsoleService {

    private static final String APPENDER_NAME = "HaiLanConnectConsoleAppender";
    private static final Pattern ANSI_PATTERN = Pattern.compile("\u001B\\[[;\\d]*[ -/]*[@-~]");
    private static final Pattern MC_COLOR_PATTERN = Pattern.compile("§[0-9a-fk-orxA-FK-ORX]");

    private final JavaPlugin plugin;
    private final int maxHistory;
    private final String secretToken;
    private final Deque<ConsoleEntry> history = new ArrayDeque<>();
    private final AtomicLong sequence = new AtomicLong(0L);
    private volatile Consumer<ConsoleEntry> liveListener;
    private AbstractAppender appender;

    public ConsoleService(JavaPlugin plugin, int maxHistory, String secretToken) {
        this.plugin = plugin;
        this.maxHistory = Math.max(50, maxHistory);
        this.secretToken = (secretToken != null && secretToken.length() >= 4) ? secretToken : null;
    }

    public void setLiveListener(Consumer<ConsoleEntry> liveListener) {
        this.liveListener = liveListener;
    }

    public void start() {
        if (!(LogManager.getRootLogger() instanceof Logger rootLogger)) {
            plugin.getLogger().warning("无法挂接 Log4j2 根日志器，控制台实时流将不可用。");
            return;
        }
        // Clean up any stale appender with the same name (e.g. after plugin reload)
        if (rootLogger.getAppenders().containsKey(APPENDER_NAME)) {
            rootLogger.removeAppender(rootLogger.getAppenders().get(APPENDER_NAME));
        }

        this.appender = new AbstractAppender(APPENDER_NAME, null, null, true, Property.EMPTY_ARRAY) {
            @Override
            public void append(LogEvent event) {
                if (event == null || event.getMessage() == null) {
                    return;
                }
                String rawMsg = event.getMessage().getFormattedMessage();
                if (rawMsg == null) {
                    return;
                }
                String cleaned = redactSecrets(stripFormatting(rawMsg));
                String loggerName = event.getLoggerName();
                if (loggerName == null || loggerName.isBlank()) {
                    loggerName = "Server";
                } else {
                    int lastDot = loggerName.lastIndexOf('.');
                    if (lastDot >= 0 && lastDot < loggerName.length() - 1) {
                        loggerName = loggerName.substring(lastDot + 1);
                    }
                }

                ConsoleEntry entry = new ConsoleEntry(
                        sequence.incrementAndGet(),
                        event.getTimeMillis(),
                        event.getLevel() != null ? event.getLevel().name() : "INFO",
                        loggerName,
                        event.getThreadName() != null ? event.getThreadName() : "main",
                        cleaned
                );

                synchronized (history) {
                    history.addLast(entry);
                    while (history.size() > maxHistory) {
                        history.removeFirst();
                    }
                }

                Consumer<ConsoleEntry> listener = liveListener;
                if (listener != null) {
                    try {
                        listener.accept(entry);
                    } catch (Throwable ignored) {
                        // Never recursively log from inside a Log4j2 appender!
                    }
                }
            }
        };

        this.appender.start();
        rootLogger.addAppender(this.appender);
    }

    public void stop() {
        if (this.appender != null) {
            try {
                if (LogManager.getRootLogger() instanceof Logger rootLogger) {
                    rootLogger.removeAppender(this.appender);
                }
                this.appender.stop();
            } catch (Throwable ignored) {
                // Ignore shutdown cleanup exceptions
            } finally {
                this.appender = null;
            }
        }
    }

    public List<Map<String, Object>> getHistory(int limit) {
        int clamped = Math.max(1, Math.min(limit, maxHistory));
        List<ConsoleEntry> snapshot;
        synchronized (history) {
            snapshot = new ArrayList<>(history);
        }
        int start = Math.max(0, snapshot.size() - clamped);
        List<Map<String, Object>> result = new ArrayList<>(snapshot.size() - start);
        for (int i = start; i < snapshot.size(); i++) {
            result.add(snapshot.get(i).toMap());
        }
        return result;
    }

    public boolean dispatchCommand(String rawCommand, boolean auditLog) throws Exception {
        if (rawCommand == null || rawCommand.isBlank()) {
            throw new IllegalArgumentException("指令不能为空");
        }
        String command = rawCommand.trim();
        if (command.startsWith("/")) {
            command = command.substring(1).trim();
        }
        if (command.isEmpty()) {
            throw new IllegalArgumentException("指令不能为空");
        }

        final String finalCommand = command;
        Boolean dispatched = Bukkit.getScheduler().callSyncMethod(plugin, () -> {
            if (auditLog) {
                plugin.getLogger().info("[App Console] 执行指令: /" + redactSecrets(finalCommand));
            }
            return Bukkit.dispatchCommand(Bukkit.getConsoleSender(), finalCommand);
        }).get(10, TimeUnit.SECONDS);

        return Boolean.TRUE.equals(dispatched);
    }

    private static String stripFormatting(String input) {
        String noAnsi = ANSI_PATTERN.matcher(input).replaceAll("");
        return MC_COLOR_PATTERN.matcher(noAnsi).replaceAll("");
    }

    private String redactSecrets(String input) {
        if (input == null || secretToken == null) {
            return input;
        }
        return input.contains(secretToken) ? input.replace(secretToken, "***[REDACTED]***") : input;
    }

    public record ConsoleEntry(
            long id,
            long timestampMs,
            String level,
            String logger,
            String thread,
            String message
    ) {
        public Map<String, Object> toMap() {
            Map<String, Object> map = new LinkedHashMap<>();
            map.put("id", id);
            map.put("timestampMs", timestampMs);
            map.put("level", level);
            map.put("logger", logger);
            map.put("thread", thread);
            map.put("message", message);
            return map;
        }
    }
}
