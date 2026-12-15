package com.hailan.connect.web;

import com.hailan.connect.config.BridgeConfig;
import com.hailan.connect.service.ConsoleService;
import com.hailan.connect.service.EconomyService;
import com.hailan.connect.service.LuckPermsService;
import com.hailan.connect.service.PlayerService;
import com.hailan.connect.service.SystemMetricsService;
import org.bukkit.OfflinePlayer;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.WebSocket;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import java.util.logging.Logger;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class EmbeddedBridgeServerAuthTest {

    private static final String ADMIN_TOKEN = "admin-secret-token-12345678";
    private static final String MOD_TOKEN = "moderator-secret-token-12345";
    private static final String VIEWER_TOKEN = "viewer-secret-token-1234567";

    private BridgeConfig buildConfig(boolean tlsEnabled, Set<String> ipWhitelist) {
        return new BridgeConfig(
                "127.0.0.1",
                0,
                "TestPaper",
                tlsEnabled,
                "auto",
                "certs/test-tls.p12",
                "certs/fullchain.pem",
                "certs/privkey.pem",
                ADMIN_TOKEN,
                List.of(
                        new BridgeConfig.TokenEntry("default-admin", ADMIN_TOKEN, BridgeConfig.Role.ADMIN),
                        new BridgeConfig.TokenEntry("mod-phone", MOD_TOKEN, BridgeConfig.Role.MODERATOR),
                        new BridgeConfig.TokenEntry("readonly-tv", VIEWER_TOKEN, BridgeConfig.Role.VIEWER)
                ),
                ipWhitelist,
                false,
                2,
                100,
                100
        );
    }

    private EmbeddedBridgeServer startTestServer(BridgeConfig cfg, TlsContextFactory.TlsBundle tls) throws Exception {
        SystemMetricsService metrics = new SystemMetricsService(null);
        ConsoleService console = mock(ConsoleService.class);
        when(console.getHistory(anyInt())).thenReturn(List.of());
        when(console.dispatchCommand(anyString(), anyBoolean())).thenReturn(true);

        PlayerService playerService = mock(PlayerService.class);
        OfflinePlayer dummyPlayer = mock(OfflinePlayer.class);
        when(playerService.resolvePlayer(anyString())).thenReturn(dummyPlayer);
        when(playerService.executeAction(anyString(), anyString(), anyString(), anyString(), anyLong(), anyBoolean()))
                .thenReturn(Map.of("message", "OK"));

        EconomyService economy = mock(EconomyService.class);
        when(economy.isAvailable()).thenReturn(true);
        when(economy.getProviderName()).thenReturn("MockEco");
        when(economy.getCurrencySingular()).thenReturn("Coin");
        when(economy.getCurrencyPlural()).thenReturn("Coins");
        when(economy.modifyBalance(any(), anyString(), anyDouble(), anyBoolean()))
                .thenReturn(Map.of("newBalance", 100.0));

        LuckPermsService lp = mock(LuckPermsService.class);
        when(lp.isAvailable()).thenReturn(true);

        BridgeHttpHandler handler = new BridgeHttpHandler(
                "2.0.0", cfg, metrics, console, playerService, economy, lp
        );
        EmbeddedBridgeServer server = new EmbeddedBridgeServer(
                "2.0.0", cfg, tls, handler, metrics, console, economy, lp
        );
        server.start(0);
        return server;
    }

    @Test
    void rejectsQueryStringTokenAndEnforcesRbacMatrix() throws Exception {
        BridgeConfig cfg = buildConfig(false, Set.of());
        EmbeddedBridgeServer server = startTestServer(cfg, null);
        HttpClient client = HttpClient.newHttpClient();
        String base = "http://127.0.0.1:" + server.getBoundPort();

        try {
            // 1. /api/ping is public
            HttpResponse<String> ping = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/ping")).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, ping.statusCode());

            // 2. ?token= query parameter MUST be rejected with 401
            HttpResponse<String> queryAuth = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/auth/me?token=" + ADMIN_TOKEN)).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(401, queryAuth.statusCode(), "Query-string ?token= must be rejected");

            // 3. VIEWER: can read /auth/me & /overview, blocked 403 on write/console endpoints
            HttpResponse<String> viewerMe = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/auth/me"))
                            .header("Authorization", "Bearer " + VIEWER_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, viewerMe.statusCode());
            assertTrue(viewerMe.body().contains("\"role\":\"viewer\""));

            HttpResponse<String> viewerAction = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/players/action"))
                            .header("Authorization", "Bearer " + VIEWER_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"target\":\"Steve\",\"action\":\"kick\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, viewerAction.statusCode());

            HttpResponse<String> viewerConsole = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/console/history"))
                            .header("Authorization", "Bearer " + VIEWER_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, viewerConsole.statusCode());

            // 4. MODERATOR: allowed kick, blocked 403 on op, economy modify, and console command
            HttpResponse<String> modKick = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/players/action"))
                            .header("X-Api-Key", MOD_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"target\":\"Steve\",\"action\":\"kick\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, modKick.statusCode());

            HttpResponse<String> modOp = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/players/action"))
                            .header("Authorization", "Bearer " + MOD_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"target\":\"Steve\",\"action\":\"op\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, modOp.statusCode());

            HttpResponse<String> modEco = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/economy/modify"))
                            .header("Authorization", "Bearer " + MOD_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"player\":\"Steve\",\"operation\":\"add\",\"amount\":100}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, modEco.statusCode());

            HttpResponse<String> modCmd = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/console/command"))
                            .header("Authorization", "Bearer " + MOD_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"command\":\"tps\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, modCmd.statusCode());

            // 5. ADMIN: allowed op, economy modify, console history & command
            HttpResponse<String> adminOp = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/players/action"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"target\":\"Steve\",\"action\":\"op\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, adminOp.statusCode());

            HttpResponse<String> adminEco = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/economy/modify"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"player\":\"Steve\",\"operation\":\"add\",\"amount\":100}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, adminEco.statusCode());

            HttpResponse<String> adminCmd = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/console/command"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN)
                            .POST(HttpRequest.BodyPublishers.ofString("{\"command\":\"tps\"}")).build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, adminCmd.statusCode());
        } finally {
            server.stop();
        }
    }

    @Test
    void enforcesIpWhitelistAndRateLimiting() throws Exception {
        // IP whitelist rejection
        BridgeConfig restricted = buildConfig(false, Set.of("10.255.255.1"));
        EmbeddedBridgeServer restrictedServer = startTestServer(restricted, null);
        HttpClient client = HttpClient.newHttpClient();
        try {
            HttpResponse<String> blocked = client.send(
                    HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + restrictedServer.getBoundPort() + "/api/ping"))
                            .GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(403, blocked.statusCode());
        } finally {
            restrictedServer.stop();
        }

        // Brute-force 429 rate limiting after 10 failures
        BridgeConfig open = buildConfig(false, Set.of());
        EmbeddedBridgeServer server = startTestServer(open, null);
        String url = "http://127.0.0.1:" + server.getBoundPort() + "/api/v1/auth/me";
        try {
            for (int i = 0; i < 10; i++) {
                HttpResponse<String> r = client.send(
                        HttpRequest.newBuilder(URI.create(url)).header("Authorization", "Bearer wrong-" + i).GET().build(),
                        HttpResponse.BodyHandlers.ofString()
                );
                assertEquals(401, r.statusCode());
            }
            HttpResponse<String> rateLimited = client.send(
                    HttpRequest.newBuilder(URI.create(url)).header("Authorization", "Bearer " + ADMIN_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(429, rateLimited.statusCode(), "11th attempt within window must be rate-limited with 429");
        } finally {
            server.stop();
        }
    }

    @Test
    void servesBuiltInTlsHttpsWithMatchingSha256Fingerprint(@TempDir Path tempDir) throws Exception {
        BridgeConfig cfg = buildConfig(true, Set.of());
        TlsContextFactory.TlsBundle bundle = TlsContextFactory.loadOrCreate(tempDir, cfg, Logger.getAnonymousLogger());
        EmbeddedBridgeServer server = startTestServer(cfg, bundle);

        AtomicReference<X509Certificate> seenCert = new AtomicReference<>();
        SSLContext sslCtx = SSLContext.getInstance("TLS");
        sslCtx.init(null, new TrustManager[]{new X509TrustManager() {
            @Override
            public void checkClientTrusted(X509Certificate[] chain, String authType) {
            }

            @Override
            public void checkServerTrusted(X509Certificate[] chain, String authType) {
                if (chain != null && chain.length > 0) {
                    seenCert.set(chain[0]);
                }
            }

            @Override
            public X509Certificate[] getAcceptedIssuers() {
                return new X509Certificate[0];
            }
        }}, new SecureRandom());

        HttpClient tlsClient = HttpClient.newBuilder().sslContext(sslCtx).build();
        try {
            HttpResponse<String> resp = tlsClient.send(
                    HttpRequest.newBuilder(URI.create("https://127.0.0.1:" + server.getBoundPort() + "/api/v1/auth/me"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN)
                            .GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, resp.statusCode());
            assertTrue(resp.body().contains("\"role\":\"admin\""));
            assertNotNull(seenCert.get(), "Client must receive server TLS certificate");
            assertEquals(bundle.sha256Fingerprint(), TlsContextFactory.computeSha256Fingerprint(seenCert.get()));
        } finally {
            server.stop();
        }
    }

    @Test
    void enforcesHttpConcurrencyBackpressureAndAuthenticatedRateLimit() throws Exception {
        BridgeConfig cfg = buildConfig(false, Set.of());
        SystemMetricsService metrics = new SystemMetricsService(null);
        ConsoleService console = mock(ConsoleService.class);
        PlayerService playerService = mock(PlayerService.class);
        EconomyService economy = mock(EconomyService.class);
        LuckPermsService lp = mock(LuckPermsService.class);

        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        when(playerService.getWhitelistOverview()).thenAnswer(inv -> {
            entered.countDown();
            release.await(5, TimeUnit.SECONDS);
            return Map.of("enabled", true, "enforced", false, "count", 0, "players", List.of());
        });

        BridgeHttpHandler handler = new BridgeHttpHandler(
                "1.0.2", cfg, metrics, console, playerService, economy, lp
        );
        // Limit concurrency to 1 in-flight request and 3 authenticated requests/min
        EmbeddedBridgeServer server = new EmbeddedBridgeServer(
                "1.0.2", cfg, null, handler, metrics, console, economy, lp, null,
                1, 3, 4, 8, 10
        );
        server.start(0);
        HttpClient client = HttpClient.newHttpClient();
        String base = "http://127.0.0.1:" + server.getBoundPort();

        try {
            // 1. Concurrency backpressure: 1st request holds the sole permit; 2nd immediately gets 503
            CompletableFuture<HttpResponse<String>> slowReq = client.sendAsync(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/whitelist"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertTrue(entered.await(3, TimeUnit.SECONDS), "First request must enter handler");

            HttpResponse<String> rejectedBusy = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/auth/me"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(503, rejectedBusy.statusCode(), "Exceeding global HTTP concurrency must return 503");

            release.countDown();
            assertEquals(200, slowReq.get(5, TimeUnit.SECONDS).statusCode());

            // 2. Authenticated rate limit: 3 requests total allowed in window (req1 + req2 + req3), 4th gets 429
            HttpResponse<String> req3 = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/auth/me"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(200, req3.statusCode());

            HttpResponse<String> req4 = client.send(
                    HttpRequest.newBuilder(URI.create(base + "/api/v1/auth/me"))
                            .header("Authorization", "Bearer " + ADMIN_TOKEN).GET().build(),
                    HttpResponse.BodyHandlers.ofString()
            );
            assertEquals(429, req4.statusCode(), "Exceeding authenticated request budget must return 429");
        } finally {
            release.countDown();
            server.stop();
        }
    }

    @Test
    void preservesStrictFifoOrderForWebSocketCommandsPerConnection() throws Exception {
        BridgeConfig cfg = buildConfig(false, Set.of());
        SystemMetricsService metrics = new SystemMetricsService(null);
        ConsoleService console = mock(ConsoleService.class);
        PlayerService playerService = mock(PlayerService.class);
        EconomyService economy = mock(EconomyService.class);
        LuckPermsService lp = mock(LuckPermsService.class);
        when(console.getHistory(anyInt())).thenReturn(List.of());

        List<String> executedOrder = Collections.synchronizedList(new ArrayList<>());
        when(console.dispatchCommand(anyString(), anyBoolean())).thenAnswer(inv -> {
            String cmd = inv.getArgument(0);
            // Make earlier commands take LONGER so concurrent unordered execution would scramble order
            if ("cmd-1".equals(cmd)) {
                Thread.sleep(140L);
            } else if ("cmd-2".equals(cmd)) {
                Thread.sleep(70L);
            } else {
                Thread.sleep(10L);
            }
            executedOrder.add(cmd);
            return true;
        });

        BridgeHttpHandler handler = new BridgeHttpHandler(
                "1.0.2", cfg, metrics, console, playerService, economy, lp
        );
        EmbeddedBridgeServer server = new EmbeddedBridgeServer(
                "1.0.2", cfg, null, handler, metrics, console, economy, lp, null
        );
        server.start(0);

        List<String> acks = Collections.synchronizedList(new ArrayList<>());
        CountDownLatch ackLatch = new CountDownLatch(3);
        CountDownLatch pongLatch = new CountDownLatch(1);
        StringBuilder frameBuf = new StringBuilder();

        try {
            WebSocket ws = HttpClient.newHttpClient().newWebSocketBuilder()
                    .header("Authorization", "Bearer " + ADMIN_TOKEN)
                    .buildAsync(URI.create("ws://127.0.0.1:" + server.getBoundPort() + "/ws"), new WebSocket.Listener() {
                        @Override
                        public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
                            frameBuf.append(data);
                            if (last) {
                                String msg = frameBuf.toString();
                                frameBuf.setLength(0);
                                if (msg.contains("\"type\":\"command_ack\"")) {
                                    acks.add(msg);
                                    ackLatch.countDown();
                                } else if (msg.contains("\"type\":\"pong\"")) {
                                    pongLatch.countDown();
                                }
                            }
                            webSocket.request(1);
                            return null;
                        }
                    })
                    .get(5, TimeUnit.SECONDS);

            ws.sendText("{\"type\":\"command\",\"command\":\"cmd-1\"}", true).join();
            ws.sendText("{\"type\":\"command\",\"command\":\"cmd-2\"}", true).join();
            ws.sendText("{\"type\":\"command\",\"command\":\"cmd-3\"}", true).join();
            ws.sendText("{\"type\":\"ping\"}", true).join();

            assertTrue(pongLatch.await(3, TimeUnit.SECONDS), "Ping must bypass command queue and reply pong");
            assertTrue(ackLatch.await(5, TimeUnit.SECONDS), "All 3 commands must finish and emit ack");
            assertEquals(List.of("cmd-1", "cmd-2", "cmd-3"), executedOrder, "WS commands must run strictly FIFO");
            assertEquals(3, acks.size());

            ws.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
        } finally {
            server.stop();
        }
    }
}
