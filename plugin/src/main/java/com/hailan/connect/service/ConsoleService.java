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
import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;
import java.util.regex.Pattern;

public final class ConsoleService {

    private static final String APPENDER_NAME = "HaiLanConnectConsoleAppender";
    private static final long DEFAULT_COMMAND_TIMEOUT_MS = 10_000L;
    private static final int CMD_STATE_QUEUED = 0;
    private static final int CMD_STATE_RUNNING = 1;
    private static final int CMD_STATE_CANCELLED = 2;
    private static final Pattern ANSI_PATTERN = Pattern.compile("\u001B\\[[;\\d]*[ -/]*[@-~]");
    private static final Pattern MC_COLOR_PATTERN = Pattern.compile("§[0-9a-fk-orxA-FK-ORX]");

    @FunctionalInterface
    interface SyncScheduler {
        Future<Boolean> callSync(Callable<Boolean> task);
    }

    @FunctionalInterface
    interface CommandExecutor {
        boolean execute(String command);
    }

    public static final class CommandTimeoutException extends Exception {
        private final boolean startedExecution;

        public CommandTimeoutException(boolean startedExecution, String message) {
            super(message);
            this.startedExecution = startedExecution;
        }

        public boolean hasStartedExecution() {
            return startedExecution;
        }
    }

    private final JavaPlugin plugin;
    private final int maxHistory;
    private final List<String> secretTokens;
    private final SyncScheduler syncScheduler;
    private final CommandExecutor commandExecutor;
    private final long commandTimeoutMs;
    private final Deque<ConsoleEntry> history = new ArrayDeque<>();
    private final AtomicLong sequence = new AtomicLong(0L);
    private volatile Consumer<ConsoleEntry> liveListener;
    private AbstractAppender appender;

    public ConsoleService(JavaPlugin plugin, int maxHistory, String secretToken) {
        this(plugin, maxHistory, secretToken == null ? List.of() : List.of(secretToken));
    }

    public ConsoleService(JavaPlugin plugin, int maxHistory, Collection<String> secretTokens) {
        this(
                plugin,
                maxHistory,
                secretTokens,
                task -> Bukkit.getScheduler().callSyncMethod(plugin, task),
                cmd -> Bukkit.dispatchCommand(Bukkit.getConsoleSender(), cmd),
                DEFAULT_COMMAND_TIMEOUT_MS
        );
    }

    ConsoleService(
            JavaPlugin plugin,
            int maxHistory,
            Collection<String> secretTokens,
            SyncScheduler syncScheduler,
            CommandExecutor commandExecutor,
            long commandTimeoutMs
    ) {
        this.plugin = plugin;
        this.maxHistory = Math.max(50, maxHistory);
        this.syncScheduler = syncScheduler;
        this.commandExecutor = commandExecutor;
        this.commandTimeoutMs = Math.max(50L, commandTimeoutMs);
        List<String> normalized = new ArrayList<>();
        if (secretTokens != null) {
            for (String s : secretTokens) {
                if (s != null && s.length() >= 4 && !normalized.contains(s)) {
                    normalized.add(s);
                }
            }
        }
        normalized.sort(Comparator.comparingInt(String::length).reversed());
        this.secretTokens = Collections.unmodifiableList(normalized);
    }

    public void setLiveListener(Consumer<ConsoleEntry> liveListener) {
        this.liveListener = liveListener;
    }

    public void start() {
        if (!(LogManager.getRootLogger() instanceof Logger rootLogger)) {
            if (plugin != null) {
                plugin.getLogger().warning("无法挂接 Log4j2 根日志器，控制台实时流将不可用。");
            }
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

                recordEntry(
                        event.getTimeMillis(),
                        event.getLevel() != null ? event.getLevel().name() : "INFO",
                        loggerName,
                        event.getThreadName() != null ? event.getThreadName() : "main",
                        cleaned
                );
            }
        };

        this.appender.start();
        rootLogger.addAppender(this.appender);
    }

    void recordEntry(long timestampMs, String level, String loggerName, String threadName, String cleanedMessage) {
        ConsoleEntry entry = new ConsoleEntry(
                sequence.incrementAndGet(),
                timestampMs,
                level,
                loggerName,
                threadName,
                cleanedMessage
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
        AtomicInteger state = new AtomicInteger(CMD_STATE_QUEUED);
        Future<Boolean> future = syncScheduler.callSync(() -> {
            if (!state.compareAndSet(CMD_STATE_QUEUED, CMD_STATE_RUNNING)) {
                // Task timed out while queued before reaching the main thread; abort safely
                return Boolean.FALSE;
            }
            if (auditLog && plugin != null) {
                plugin.getLogger().info("[App Console] 执行指令: /" + redactSecrets(finalCommand));
            }
            return commandExecutor.execute(finalCommand);
        });

        try {
            Boolean dispatched = future.get(commandTimeoutMs, TimeUnit.MILLISECONDS);
            return Boolean.TRUE.equals(dispatched);
        } catch (TimeoutException te) {
            boolean cancelledBeforeRun = state.compareAndSet(CMD_STATE_QUEUED, CMD_STATE_CANCELLED);
            future.cancel(false);
            long sec = Math.max(1L, Math.round(commandTimeoutMs / 1000.0));
            if (cancelledBeforeRun) {
                throw new CommandTimeoutException(
                        false,
                        "服务端主线程繁忙，指令排队超过 " + sec + " 秒已自动取消（未执行）"
                );
            }
            throw new CommandTimeoutException(
                    true,
                    "指令已进入主线程执行但超过 " + sec + " 秒未返回，最终结果未知，请查看控制台日志确认后再决定是否重试"
            );
        } catch (InterruptedException ie) {
            state.compareAndSet(CMD_STATE_QUEUED, CMD_STATE_CANCELLED);
            future.cancel(false);
            Thread.currentThread().interrupt();
            throw ie;
        } catch (ExecutionException ee) {
            if (ee.getCause() instanceof Exception ex) {
                throw ex;
            }
            throw ee;
        }
    }

    public static String stripFormatting(String input) {
        if (input == null) {
            return null;
        }
        String noAnsi = ANSI_PATTERN.matcher(input).replaceAll("");
        return MC_COLOR_PATTERN.matcher(noAnsi).replaceAll("");
    }

    public String redactSecrets(String input) {
        if (input == null || secretTokens.isEmpty()) {
            return input;
        }
        String out = input;
        for (String secret : secretTokens) {
            if (out.contains(secret)) {
                out = out.replace(secret, "***[REDACTED]***");
            }
        }
        return out;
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
