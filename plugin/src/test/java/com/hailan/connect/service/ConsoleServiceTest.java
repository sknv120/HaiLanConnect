package com.hailan.connect.service;

import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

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
}
