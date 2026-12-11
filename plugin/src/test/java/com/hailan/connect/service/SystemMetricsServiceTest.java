package com.hailan.connect.service;

import com.hailan.connect.config.BridgeConfig;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class SystemMetricsServiceTest {

    @Test
    @SuppressWarnings("unchecked")
    void persistsAndReloadsHeatmapCacheAtomicallyAcrossRestarts(@TempDir Path tempDir) throws Exception {
        Path cacheFile = tempDir.resolve("heatmap-cache.json");
        SystemMetricsService service = new SystemMetricsService(cacheFile);
        service.sampleAsyncSystemMetrics();
        service.saveHeatmapCache();

        assertTrue(Files.isRegularFile(cacheFile), "heatmap-cache.json must be written");
        assertFalse(Files.exists(tempDir.resolve("heatmap-cache.json.tmp")), "Temporary file must not remain after atomic move");

        SystemMetricsService reloaded = new SystemMetricsService(cacheFile);
        BridgeConfig cfg = new BridgeConfig(
                "127.0.0.1", 25580, "TestNode", false, "auto",
                "certs/a.p12", "certs/c.pem", "certs/k.pem",
                "token-12345678", List.of(), Set.of(), true, 2, 300, 300
        );
        EconomyService eco = mock(EconomyService.class);
        when(eco.isAvailable()).thenReturn(true);
        when(eco.getProviderName()).thenReturn("MockEco");
        when(eco.getCurrencySingular()).thenReturn("Gold");
        when(eco.getCurrencyPlural()).thenReturn("Gold");

        LuckPermsService lp = mock(LuckPermsService.class);
        when(lp.isAvailable()).thenReturn(true);

        Map<String, Object> overview = reloaded.buildOverview(cfg, eco, lp);
        Map<String, Object> heatmap = (Map<String, Object>) overview.get("heatmap");
        List<Map<String, Object>> weekly = (List<Map<String, Object>>) heatmap.get("weekly");
        assertEquals(84, weekly.size());

        long populated = weekly.stream().filter(c -> ((Number) c.get("samples")).intValue() > 0).count();
        assertTrue(populated >= 1, "At least one weekly bucket must survive reload");
    }

    @Test
    @SuppressWarnings("unchecked")
    void ignoresExpiredWeeklyBucketsOlderThanTtl(@TempDir Path tempDir) throws Exception {
        Path cacheFile = tempDir.resolve("heatmap-cache.json");
        long eightDaysAgo = System.currentTimeMillis() - (8L * 24L * 3600L * 1000L);
        String staleJson = """
                {
                  "version": 1,
                  "savedAt": %d,
                  "weekly": [
                    {"u": %d, "n": 42, "c": 1500.0, "i": 30.0, "p": 18}
                  ]
                }
                """.formatted(eightDaysAgo, eightDaysAgo);
        Files.writeString(cacheFile, staleJson, StandardCharsets.UTF_8);

        SystemMetricsService service = new SystemMetricsService(cacheFile);
        BridgeConfig cfg = new BridgeConfig(
                "127.0.0.1", 25580, "TestNode", false, "auto",
                "certs/a.p12", "certs/c.pem", "certs/k.pem",
                "token-12345678", List.of(), Set.of(), true, 2, 300, 300
        );
        EconomyService eco = mock(EconomyService.class);
        LuckPermsService lp = mock(LuckPermsService.class);

        Map<String, Object> overview = service.buildOverview(cfg, eco, lp);
        Map<String, Object> heatmap = (Map<String, Object>) overview.get("heatmap");
        List<Map<String, Object>> weekly = (List<Map<String, Object>>) heatmap.get("weekly");
        assertEquals(0, ((Number) weekly.get(0).get("samples")).intValue(), "Expired bucket must be discarded");
    }
}
