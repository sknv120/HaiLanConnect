package com.lianjie.bridge.web;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.lianjie.bridge.config.BridgeConfig;
import com.lianjie.bridge.service.ConsoleService;
import com.lianjie.bridge.service.EconomyService;
import com.lianjie.bridge.service.LuckPermsService;
import com.lianjie.bridge.service.SystemMetricsService;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.buffer.ByteBuf;
import io.netty.buffer.Unpooled;
import io.netty.channel.Channel;
import io.netty.channel.ChannelFuture;
import io.netty.channel.ChannelFutureListener;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.EventLoopGroup;
import io.netty.channel.SimpleChannelInboundHandler;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import io.netty.handler.codec.http.DefaultFullHttpResponse;
import io.netty.handler.codec.http.FullHttpRequest;
import io.netty.handler.codec.http.FullHttpResponse;
import io.netty.handler.codec.http.HttpHeaderNames;
import io.netty.handler.codec.http.HttpHeaderValues;
import io.netty.handler.codec.http.HttpMethod;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpResponseStatus;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.HttpUtil;
import io.netty.handler.codec.http.HttpVersion;
import io.netty.handler.codec.http.QueryStringDecoder;
import io.netty.handler.codec.http.websocketx.CloseWebSocketFrame;
import io.netty.handler.codec.http.websocketx.PingWebSocketFrame;
import io.netty.handler.codec.http.websocketx.PongWebSocketFrame;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketServerHandshaker;
import io.netty.handler.codec.http.websocketx.WebSocketServerHandshakerFactory;
import io.netty.util.CharsetUtil;
import org.bukkit.plugin.java.JavaPlugin;

import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class EmbeddedBridgeServer {

    private final JavaPlugin plugin;
    private final BridgeConfig config;
    private final BridgeHttpHandler httpHandler;
    private final SystemMetricsService metricsService;
    private final ConsoleService consoleService;
    private final EconomyService economyService;
    private final LuckPermsService luckPermsService;

    private final Set<Channel> wsChannels = ConcurrentHashMap.newKeySet();
    private final ExecutorService workerExecutor = Executors.newVirtualThreadPerTaskExecutor();

    private EventLoopGroup bossGroup;
    private EventLoopGroup workerGroup;
    private Channel serverChannel;

    public EmbeddedBridgeServer(
            JavaPlugin plugin,
            BridgeConfig config,
            BridgeHttpHandler httpHandler,
            SystemMetricsService metricsService,
            ConsoleService consoleService,
            EconomyService economyService,
            LuckPermsService luckPermsService
    ) {
        this.plugin = plugin;
        this.config = config;
        this.httpHandler = httpHandler;
        this.metricsService = metricsService;
        this.consoleService = consoleService;
        this.economyService = economyService;
        this.luckPermsService = luckPermsService;
    }

    public void start() throws InterruptedException {
        bossGroup = new NioEventLoopGroup(1);
        workerGroup = new NioEventLoopGroup(2);

        ServerBootstrap bootstrap = new ServerBootstrap();
        bootstrap.group(bossGroup, workerGroup)
                .channel(NioServerSocketChannel.class)
                .childOption(ChannelOption.SO_KEEPALIVE, true)
                .childOption(ChannelOption.TCP_NODELAY, true)
                .childHandler(new ChannelInitializer<SocketChannel>() {
                    @Override
                    protected void initChannel(SocketChannel ch) {
                        ch.pipeline()
                                .addLast("httpCodec", new HttpServerCodec())
                                .addLast("httpAggregator", new HttpObjectAggregator(2 * 1024 * 1024))
                                .addLast("bridgeRouter", new BridgeChannelHandler());
                    }
                });

        ChannelFuture bindFuture = bootstrap.bind(config.getBindHost(), config.getPort()).sync();
        this.serverChannel = bindFuture.channel();
    }

    public void stop() {
        for (Channel ch : wsChannels) {
            if (ch.isActive()) {
                ch.writeAndFlush(new CloseWebSocketFrame()).addListener(ChannelFutureListener.CLOSE);
            }
        }
        wsChannels.clear();

        if (serverChannel != null) {
            try {
                serverChannel.close().syncUninterruptibly();
            } catch (Throwable ignored) {
            }
            serverChannel = null;
        }
        if (workerGroup != null) {
            workerGroup.shutdownGracefully();
            workerGroup = null;
        }
        if (bossGroup != null) {
            bossGroup.shutdownGracefully();
            bossGroup = null;
        }
        workerExecutor.shutdownNow();
    }

    public int getConnectedClientCount() {
        wsChannels.removeIf(ch -> !ch.isActive());
        return wsChannels.size();
    }

    public void broadcastEvent(String type, Object data) {
        if (wsChannels.isEmpty()) {
            return;
        }
        String json = encodeWsEnvelope(type, data);
        for (Channel ch : wsChannels) {
            if (ch.isActive() && ch.isWritable()) {
                ch.writeAndFlush(new TextWebSocketFrame(json));
            } else if (!ch.isActive()) {
                wsChannels.remove(ch);
            }
        }
    }

    private String encodeWsEnvelope(String type, Object data) {
        Map<String, Object> envelope = new LinkedHashMap<>();
        envelope.put("type", type);
        envelope.put("data", data);
        return httpHandler.getGson().toJson(envelope);
    }

    private boolean isAuthorized(FullHttpRequest req, Map<String, List<String>> query) {
        String expected = config.getToken();
        String provided = extractToken(req, query);
        if (provided == null || expected == null) {
            return false;
        }
        return MessageDigest.isEqual(
                expected.getBytes(StandardCharsets.UTF_8),
                provided.getBytes(StandardCharsets.UTF_8)
        );
    }

    private static String extractToken(FullHttpRequest req, Map<String, List<String>> query) {
        String authHeader = req.headers().get(HttpHeaderNames.AUTHORIZATION);
        if (authHeader != null && authHeader.regionMatches(true, 0, "Bearer ", 0, 7)) {
            return authHeader.substring(7).trim();
        }
        String apiKeyHeader = req.headers().get("X-Api-Key");
        if (apiKeyHeader != null && !apiKeyHeader.isBlank()) {
            return apiKeyHeader.trim();
        }
        if (query != null) {
            List<String> tokens = query.get("token");
            if (tokens != null && !tokens.isEmpty() && tokens.get(0) != null) {
                return tokens.get(0).trim();
            }
        }
        return null;
    }

    private static String extractRemoteIp(ChannelHandlerContext ctx) {
        if (ctx.channel().remoteAddress() instanceof InetSocketAddress isa && isa.getAddress() != null) {
            return isa.getAddress().getHostAddress();
        }
        return "";
    }

    private void sendJsonResponse(ChannelHandlerContext ctx, ApiResponse apiResponse, boolean keepAlive) {
        String json = httpHandler.getGson().toJson(apiResponse);
        ByteBuf buf = Unpooled.copiedBuffer(json, CharsetUtil.UTF_8);
        HttpResponseStatus status = HttpResponseStatus.valueOf(apiResponse.getCode());
        FullHttpResponse response = new DefaultFullHttpResponse(HttpVersion.HTTP_1_1, status, buf);
        response.headers().set(HttpHeaderNames.CONTENT_TYPE, "application/json; charset=UTF-8");
        response.headers().setInt(HttpHeaderNames.CONTENT_LENGTH, buf.readableBytes());
        addCorsHeaders(response);

        if (keepAlive) {
            response.headers().set(HttpHeaderNames.CONNECTION, HttpHeaderValues.KEEP_ALIVE);
            ctx.writeAndFlush(response);
        } else {
            ctx.writeAndFlush(response).addListener(ChannelFutureListener.CLOSE);
        }
    }

    private static void addCorsHeaders(FullHttpResponse response) {
        response.headers().set(HttpHeaderNames.ACCESS_CONTROL_ALLOW_ORIGIN, "*");
        response.headers().set(HttpHeaderNames.ACCESS_CONTROL_ALLOW_METHODS, "GET, POST, OPTIONS");
        response.headers().set(HttpHeaderNames.ACCESS_CONTROL_ALLOW_HEADERS, "Authorization, Content-Type, X-Api-Key");
    }

    private final class BridgeChannelHandler extends SimpleChannelInboundHandler<Object> {

        private WebSocketServerHandshaker handshaker;

        @Override
        protected void channelRead0(ChannelHandlerContext ctx, Object msg) {
            if (msg instanceof FullHttpRequest req) {
                handleHttpRequest(ctx, req);
            } else if (msg instanceof WebSocketFrame frame) {
                handleWebSocketFrame(ctx, frame);
            }
        }

        private void handleHttpRequest(ChannelHandlerContext ctx, FullHttpRequest req) {
            if (!req.decoderResult().isSuccess()) {
                sendJsonResponse(ctx, ApiResponse.error(400, "无效的 HTTP 请求"), false);
                return;
            }

            // CORS preflight
            if (HttpMethod.OPTIONS.equals(req.method())) {
                FullHttpResponse resp = new DefaultFullHttpResponse(HttpVersion.HTTP_1_1, HttpResponseStatus.NO_CONTENT);
                resp.headers().setInt(HttpHeaderNames.CONTENT_LENGTH, 0);
                addCorsHeaders(resp);
                ctx.writeAndFlush(resp).addListener(ChannelFutureListener.CLOSE);
                return;
            }

            // IP whitelist check
            String remoteIp = extractRemoteIp(ctx);
            if (!config.isIpAllowed(remoteIp)) {
                sendJsonResponse(ctx, ApiResponse.error(403, "IP 不在白名单中: " + remoteIp), false);
                return;
            }

            QueryStringDecoder decoder = new QueryStringDecoder(req.uri());
            String path = decoder.path();
            Map<String, List<String>> query = decoder.parameters();

            // WebSocket upgrade on /ws
            String upgrade = req.headers().get(HttpHeaderNames.UPGRADE);
            if ("/ws".equals(path) && upgrade != null && "websocket".equalsIgnoreCase(upgrade.trim())) {
                if (!isAuthorized(req, query)) {
                    sendJsonResponse(ctx, ApiResponse.error(401, "WebSocket 鉴权失败：Token 无效"), false);
                    return;
                }
                String host = req.headers().get(HttpHeaderNames.HOST);
                String wsUrl = "ws://" + (host != null ? host : "localhost") + req.uri();
                WebSocketServerHandshakerFactory wsFactory = new WebSocketServerHandshakerFactory(wsUrl, null, true, 1024 * 1024);
                handshaker = wsFactory.newHandshaker(req);
                if (handshaker == null) {
                    WebSocketServerHandshakerFactory.sendUnsupportedVersionResponse(ctx.channel());
                    return;
                }
                handshaker.handshake(ctx.channel(), req).addListener((ChannelFutureListener) future -> {
                    if (future.isSuccess()) {
                        wsChannels.add(ctx.channel());
                        workerExecutor.execute(() -> {
                            try {
                                Map<String, Object> hello = new LinkedHashMap<>();
                                hello.put("pluginVersion", plugin.getPluginMeta().getVersion());
                                hello.put("overview", metricsService.buildOverview(config, economyService, luckPermsService));
                                hello.put("history", consoleService.getHistory(120));
                                if (ctx.channel().isActive()) {
                                    ctx.channel().writeAndFlush(new TextWebSocketFrame(encodeWsEnvelope("hello", hello)));
                                }
                            } catch (Throwable ignored) {
                            }
                        });
                    }
                });
                return;
            }

            boolean keepAlive = HttpUtil.isKeepAlive(req);

            // Public /api/ping does not require token; all other endpoints require Bearer token
            if (!"/api/ping".equals(path) && !isAuthorized(req, query)) {
                sendJsonResponse(ctx, ApiResponse.error(401, "未授权访问：请检查 Token 是否正确"), false);
                return;
            }

            String method = req.method().name();
            String body = req.content().toString(CharsetUtil.UTF_8);

            // Offload business logic so Netty EventLoop never blocks on Paper main-thread sync calls
            workerExecutor.execute(() -> {
                ApiResponse apiResponse = httpHandler.handle(method, path, query, body);
                ctx.executor().execute(() -> {
                    if (ctx.channel().isActive()) {
                        sendJsonResponse(ctx, apiResponse, keepAlive);
                    }
                });
            });
        }

        private void handleWebSocketFrame(ChannelHandlerContext ctx, WebSocketFrame frame) {
            if (frame instanceof CloseWebSocketFrame closeFrame) {
                wsChannels.remove(ctx.channel());
                if (handshaker != null) {
                    handshaker.close(ctx.channel(), closeFrame.retain());
                } else {
                    ctx.close();
                }
                return;
            }
            if (frame instanceof PingWebSocketFrame pingFrame) {
                ctx.writeAndFlush(new PongWebSocketFrame(pingFrame.content().retain()));
                return;
            }
            if (frame instanceof TextWebSocketFrame textFrame) {
                String payload = textFrame.text();
                workerExecutor.execute(() -> handleIncomingWsMessage(ctx.channel(), payload));
            }
        }

        private void handleIncomingWsMessage(Channel channel, String payload) {
            try {
                JsonElement el = JsonParser.parseString(payload);
                if (el == null || !el.isJsonObject()) {
                    return;
                }
                JsonObject obj = el.getAsJsonObject();
                String type = obj.has("type") ? obj.get("type").getAsString() : "";
                if ("ping".equalsIgnoreCase(type)) {
                    if (channel.isActive()) {
                        channel.writeAndFlush(new TextWebSocketFrame(
                                encodeWsEnvelope("pong", Map.of("ts", System.currentTimeMillis()))
                        ));
                    }
                } else if ("command".equalsIgnoreCase(type) && obj.has("command")) {
                    String cmd = obj.get("command").getAsString();
                    boolean ok = consoleService.dispatchCommand(cmd, config.isAuditLog());
                    if (channel.isActive()) {
                        channel.writeAndFlush(new TextWebSocketFrame(
                                encodeWsEnvelope("command_ack", Map.of("command", cmd, "executed", ok))
                        ));
                    }
                }
            } catch (Throwable ignored) {
                // Ignore malformed client WS messages
            }
        }

        @Override
        public void channelInactive(ChannelHandlerContext ctx) throws Exception {
            wsChannels.remove(ctx.channel());
            super.channelInactive(ctx);
        }

        @Override
        public void exceptionCaught(ChannelHandlerContext ctx, Throwable cause) {
            wsChannels.remove(ctx.channel());
            ctx.close();
        }
    }
}
