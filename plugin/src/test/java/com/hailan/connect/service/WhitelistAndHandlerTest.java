package com.hailan.connect.service;

import com.hailan.connect.config.BridgeConfig;
import com.hailan.connect.web.ApiResponse;
import com.hailan.connect.web.BridgeHttpHandler;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class WhitelistAndHandlerTest {

    @Test
    void sanitizesWhitelistTokensAndRejectsInjection() {
        assertEquals("Steve_CN", PlayerService.sanitizeWhitelistToken("  Steve_CN  "));
        assertEquals(".BedrockPlayer", PlayerService.sanitizeWhitelistToken(".BedrockPlayer"));
        assertEquals(
                "7f2e91a0-4c1b-4b68-9f11-8a2c3d4e5001",
                PlayerService.sanitizeWhitelistToken("7f2e91a0-4c1b-4b68-9f11-8a2c3d4e5001")
        );

        assertThrows(IllegalArgumentException.class, () -> PlayerService.sanitizeWhitelistToken(""));
        assertThrows(IllegalArgumentException.class, () -> PlayerService.sanitizeWhitelistToken("Steve; op hacker"));
        assertThrows(IllegalArgumentException.class, () -> PlayerService.sanitizeWhitelistToken("bad name"));
    }

    @Test
    void enforcesRbacOnWhitelistEndpoints() throws Exception {
        BridgeConfig cfg = new BridgeConfig(
                "127.0.0.1", 25580, "TestNode", false, "auto",
                "certs/a.p12", "certs/c.pem", "certs/k.pem",
                "admin-secret-12345678", List.of(), Set.of(), false, 2, 300, 300
        );
        SystemMetricsService metrics = mock(SystemMetricsService.class);
        ConsoleService console = mock(ConsoleService.class);
        PlayerService playerService = mock(PlayerService.class);
        EconomyService economy = mock(EconomyService.class);
        LuckPermsService lp = mock(LuckPermsService.class);

        when(playerService.getWhitelistOverview()).thenReturn(Map.of(
                "enabled", true,
                "enforced", false,
                "count", 1,
                "players", List.of(Map.of("uuid", "u1", "name", "Steve", "online", true))
        ));
        when(playerService.addWhitelistPlayer("Alex", false)).thenReturn(Map.of(
                "enabled", true,
                "enforced", false,
                "count", 2,
                "added", "Alex",
                "players", List.of()
        ));

        BridgeHttpHandler handler = new BridgeHttpHandler(
                "1.0.1", cfg, metrics, console, playerService, economy, lp
        );

        BridgeConfig.TokenEntry viewer = new BridgeConfig.TokenEntry("v1", "viewer-token", BridgeConfig.Role.VIEWER);
        BridgeConfig.TokenEntry mod = new BridgeConfig.TokenEntry("m1", "mod-token", BridgeConfig.Role.MODERATOR);

        // Viewer can read whitelist, but cannot toggle/add/remove
        assertEquals(200, handler.handle("GET", "/api/v1/whitelist", Map.of(), "", viewer).getCode());
        assertEquals(403, handler.handle("POST", "/api/v1/whitelist/toggle", Map.of(), "{\"enabled\":true}", viewer).getCode());
        assertEquals(403, handler.handle("POST", "/api/v1/whitelist/add", Map.of(), "{\"player\":\"Alex\"}", viewer).getCode());
        assertEquals(403, handler.handle("POST", "/api/v1/whitelist/remove", Map.of(), "{\"player\":\"Alex\"}", viewer).getCode());

        // Moderator can add/toggle whitelist
        ApiResponse addResp = handler.handle("POST", "/api/v1/whitelist/add", Map.of(), "{\"player\":\"Alex\"}", mod);
        assertEquals(200, addResp.getCode());
        verify(playerService).addWhitelistPlayer("Alex", false);

        // Missing toggle params returns 400
        assertEquals(400, handler.handle("POST", "/api/v1/whitelist/toggle", Map.of(), "{}", mod).getCode());
    }

    @Test
    void redactsInternalExceptionDetailsOn500AndMapsTimeoutTo504() throws Exception {
        BridgeConfig cfg = new BridgeConfig(
                "127.0.0.1", 25580, "TestNode", false, "auto",
                "certs/a.p12", "certs/c.pem", "certs/k.pem",
                "admin-secret-12345678", List.of(), Set.of(), false, 2, 300, 300
        );
        SystemMetricsService metrics = mock(SystemMetricsService.class);
        ConsoleService console = mock(ConsoleService.class);
        PlayerService playerService = mock(PlayerService.class);
        EconomyService economy = mock(EconomyService.class);
        LuckPermsService lp = mock(LuckPermsService.class);

        when(console.redactSecrets(anyString())).thenAnswer(inv -> inv.getArgument(0));
        when(playerService.getWhitelistOverview()).thenThrow(
                new RuntimeException("SQLite error at /var/lib/mc/secret.db table users")
        );
        when(console.dispatchCommand("tps", false)).thenThrow(
                new ConsoleService.CommandTimeoutException(false, "服务端主线程繁忙，指令排队超过 10 秒已自动取消（未执行）")
        );

        BridgeHttpHandler handler = new BridgeHttpHandler(
                "1.0.2", cfg, metrics, console, playerService, economy, lp
        );
        BridgeConfig.TokenEntry admin = new BridgeConfig.TokenEntry("a1", "admin-secret-12345678", BridgeConfig.Role.ADMIN);

        ApiResponse err500 = handler.handle("GET", "/api/v1/whitelist", Map.of(), "", admin);
        assertEquals(500, err500.getCode());
        assertFalse(err500.getMessage().contains("secret.db"), "Internal file paths must never leak to HTTP client");
        assertFalse(err500.getMessage().contains("SQLite"), "Internal exception details must never leak to HTTP client");
        assertTrue(err500.getMessage().contains("错误编号:"));

        ApiResponse err504 = handler.handle("POST", "/api/v1/console/command", Map.of(), "{\"command\":\"tps\"}", admin);
        assertEquals(504, err504.getCode());
        assertTrue(err504.getMessage().contains("已自动取消"));
    }
}
