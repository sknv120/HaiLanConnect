package com.hailan.connect.service;

import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.*;

class ConsoleServiceTest {

    @Test
    void stripsAnsiAndMinecraftFormattingCodes() {
        String raw = "\u001B[32;1m[Server]\u001B[0m §6Hello §lWorld§r!";
        assertEquals("[Server] Hello World!", ConsoleService.stripFormatting(raw));
    }

    @Test
    void redactsAllConfiguredTokensIncludingOverlappingSecrets() {
        String shortSecret = "secret1234";
        String longSecret = "secret1234-extended-admin-key";
        String modSecret = "moderator-secret-xyz987";

        ConsoleService service = new ConsoleService(null, 100, List.of(shortSecret, longSecret, modSecret));

        String line = "Leaked: " + longSecret + " and " + modSecret + " and " + shortSecret;
        String redacted = service.redactSecrets(line);

        assertFalse(redacted.contains(longSecret));
        assertFalse(redacted.contains(modSecret));
        assertFalse(redacted.contains(shortSecret));
        assertEquals("Leaked: ***[REDACTED]*** and ***[REDACTED]*** and ***[REDACTED]***", redacted);
    }

    @Test
    void ringBufferClampsHistoryToMaxSize() {
        ConsoleService service = new ConsoleService(null, 50, List.of("admin-secret-token"));
        for (int i = 1; i <= 75; i++) {
            service.recordEntry(1000L + i, "INFO", "Server", "main", "line-" + i);
        }

        List<Map<String, Object>> history = service.getHistory(100);
        assertEquals(50, history.size());
        assertEquals("line-26", history.get(0).get("message"));
        assertEquals("line-75", history.get(49).get("message"));

        List<Map<String, Object>> recent5 = service.getHistory(5);
        assertEquals(5, recent5.size());
        assertEquals("line-71", recent5.get(0).get("message"));
    }

    @Test
    void queuedCommandTimeoutCancelsExecutionSoItNeverRunsLate() throws Exception {
        AtomicInteger executedCount = new AtomicInteger(0);
        AtomicReference<Callable<Boolean>> queuedTask = new AtomicReference<>();

        ConsoleService service = new ConsoleService(
                null,
                50,
                List.of(),
                task -> {
                    queuedTask.set(task);
                    return new CompletableFuture<>();
                },
                cmd -> {
                    executedCount.incrementAndGet();
                    return true;
                },
                120L
        );

        ConsoleService.CommandTimeoutException ex = assertThrows(
                ConsoleService.CommandTimeoutException.class,
                () -> service.dispatchCommand("whitelist on", false)
        );
        assertFalse(ex.hasStartedExecution(), "Queued timeout must report startedExecution=false");
        assertTrue(ex.getMessage().contains("已自动取消"));

        // Even if Bukkit Scheduler invokes the queued task later after lag clears, it MUST NOT execute!
        assertNotNull(queuedTask.get());
        assertEquals(Boolean.FALSE, queuedTask.get().call());
        assertEquals(0, executedCount.get(), "Cancelled command must never execute late");
    }

    @Test
    void runningCommandTimeoutDistinguishesUnknownOutcome() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        ExecutorService mainThreadSim = Executors.newSingleThreadExecutor();
        try {
            ConsoleService service = new ConsoleService(
                    null,
                    50,
                    List.of(),
                    mainThreadSim::submit,
                    cmd -> {
                        entered.countDown();
                        try {
                            release.await(5, TimeUnit.SECONDS);
                        } catch (InterruptedException ignored) {
                            Thread.currentThread().interrupt();
                        }
                        return true;
                    },
                    120L
            );

            ConsoleService.CommandTimeoutException ex = assertThrows(
                    ConsoleService.CommandTimeoutException.class,
                    () -> service.dispatchCommand("save-all", false)
            );
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            assertTrue(ex.hasStartedExecution(), "In-flight timeout must report startedExecution=true");
            assertTrue(ex.getMessage().contains("结果未知"));
        } finally {
            release.countDown();
            mainThreadSim.shutdownNow();
        }
    }
}
