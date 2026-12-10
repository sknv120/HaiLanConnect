package com.lianjie.bridge.service;

import com.lianjie.bridge.config.BridgeConfig;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.Bukkit;
import org.bukkit.World;

import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.lang.management.MemoryUsage;
import java.lang.management.OperatingSystemMXBean;
import java.lang.management.RuntimeMXBean;
import java.net.InetAddress;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class SystemMetricsService {

    private static final Path PROC_STAT = Path.of("/proc/stat");
    private static final Path PROC_MEMINFO = Path.of("/proc/meminfo");
    private static final Path PROC_UPTIME = Path.of("/proc/uptime");
    private static final Path PROC_LOADAVG = Path.of("/proc/loadavg");

    private final Object cpuLock = new Object();
    private long prevTotalCpuTicks = -1L;
    private long prevIdleCpuTicks = -1L;
    private volatile double lastSystemCpuPercent = 0.0;

    private final String hostname;
    private final long startedAtEpochMs;

    private volatile ServerSnapshot serverSnapshot = new ServerSnapshot(
            "Paper", "", "", 25565, 0, 20, 20.0, 20.0, 20.0, 0.0, 0, 0, 0
    );

    public SystemMetricsService() {
        this.hostname = resolveHostname();
        this.startedAtEpochMs = ManagementFactory.getRuntimeMXBean().getStartTime();
        // Prime /proc/stat delta so the first real poll has a valid baseline
        sampleSystemCpuPercent();
    }

    /**
     * Must be invoked periodically on the Paper main thread.
     */
    public void sampleMainThread() {
        double[] tps = Bukkit.getTPS();
        double tps1m = tps.length > 0 ? round2(Math.min(20.0, tps[0])) : 20.0;
        double tps5m = tps.length > 1 ? round2(Math.min(20.0, tps[1])) : 20.0;
        double tps15m = tps.length > 2 ? round2(Math.min(20.0, tps[2])) : 20.0;

        long[] tickTimes = Bukkit.getTickTimes();
        double mspt = 0.0;
        if (tickTimes != null && tickTimes.length > 0) {
            long sum = 0L;
            for (long t : tickTimes) {
                sum += t;
            }
            mspt = round2(((double) sum / tickTimes.length) / 1_000_000.0);
        }

        List<World> worlds = Bukkit.getWorlds();
        int loadedChunks = 0;
        int totalEntities = 0;
        for (World world : worlds) {
            loadedChunks += world.getLoadedChunks().length;
            totalEntities += world.getEntityCount();
        }

        String motd = "";
        try {
            motd = PlainTextComponentSerializer.plainText().serialize(Bukkit.motd());
        } catch (Throwable ignored) {
            motd = "";
        }

        this.serverSnapshot = new ServerSnapshot(
                Bukkit.getVersion(),
                Bukkit.getBukkitVersion(),
                motd,
                Bukkit.getPort(),
                Bukkit.getOnlinePlayers().size(),
                Bukkit.getMaxPlayers(),
                tps1m,
                tps5m,
                tps15m,
                mspt,
                worlds.size(),
                loadedChunks,
                totalEntities
        );
    }

    public Map<String, Object> buildOverview(
            BridgeConfig config,
            EconomyService economyService,
            LuckPermsService luckPermsService
    ) {
        ServerSnapshot snap = this.serverSnapshot;
        RuntimeMXBean runtimeBean = ManagementFactory.getRuntimeMXBean();

        Map<String, Object> serverMap = new LinkedHashMap<>();
        serverMap.put("name", config.getDisplayName());
        serverMap.put("version", snap.version);
        serverMap.put("bukkitVersion", snap.bukkitVersion);
        serverMap.put("motd", snap.motd);
        serverMap.put("port", snap.port);
        serverMap.put("onlinePlayers", snap.onlinePlayers);
        serverMap.put("maxPlayers", snap.maxPlayers);
        serverMap.put("tps1m", snap.tps1m);
        serverMap.put("tps5m", snap.tps5m);
        serverMap.put("tps15m", snap.tps15m);
        serverMap.put("mspt", snap.mspt);
        serverMap.put("uptimeMs", runtimeBean.getUptime());
        serverMap.put("startedAtEpochMs", startedAtEpochMs);
        serverMap.put("worldsCount", snap.worldsCount);
        serverMap.put("loadedChunks", snap.loadedChunks);
        serverMap.put("totalEntities", snap.totalEntities);

        Map<String, Object> vpsMap = buildVpsMetrics();
        Map<String, Object> jvmMap = buildJvmMetrics();

        Map<String, Object> integrations = new LinkedHashMap<>();
        integrations.put("vaultAvailable", economyService.isAvailable());
        integrations.put("economyProvider", economyService.getProviderName());
        integrations.put("currencySingular", economyService.getCurrencySingular());
        integrations.put("currencyPlural", economyService.getCurrencyPlural());
        integrations.put("luckPermsAvailable", luckPermsService.isAvailable());

        Map<String, Object> root = new LinkedHashMap<>();
        root.put("timestampMs", System.currentTimeMillis());
        root.put("server", serverMap);
        root.put("vps", vpsMap);
        root.put("jvm", jvmMap);
        root.put("integrations", integrations);
        return root;
    }

    private Map<String, Object> buildVpsMetrics() {
        OperatingSystemMXBean osBean = ManagementFactory.getOperatingSystemMXBean();
        int cores = Runtime.getRuntime().availableProcessors();
        double systemCpu = sampleSystemCpuPercent();
        double processCpu = sampleProcessCpuPercent(osBean);
        double[] loadAvg = readLoadAverage(osBean);
        MemInfo mem = readMemoryInfo(osBean);
        long vpsUptimeMs = readVpsUptimeMs();

        Map<String, Object> vps = new LinkedHashMap<>();
        vps.put("osName", System.getProperty("os.name", "Unknown") + " " + System.getProperty("os.version", ""));
        vps.put("osArch", System.getProperty("os.arch", "Unknown"));
        vps.put("hostname", hostname);
        vps.put("cpuCores", cores);
        vps.put("systemCpuPercent", round2(systemCpu));
        vps.put("processCpuPercent", round2(processCpu));
        vps.put("loadAvg1m", round2(loadAvg[0]));
        vps.put("loadAvg5m", round2(loadAvg[1]));
        vps.put("loadAvg15m", round2(loadAvg[2]));
        vps.put("totalMemoryBytes", mem.totalBytes);
        vps.put("usedMemoryBytes", mem.usedBytes);
        vps.put("availableMemoryBytes", mem.availableBytes);
        vps.put("memoryUsagePercent", mem.totalBytes > 0
                ? round2((double) mem.usedBytes * 100.0 / (double) mem.totalBytes)
                : 0.0);
        vps.put("swapTotalBytes", mem.swapTotalBytes);
        vps.put("swapUsedBytes", mem.swapUsedBytes);
        vps.put("vpsUptimeMs", vpsUptimeMs);
        return vps;
    }

    private Map<String, Object> buildJvmMetrics() {
        MemoryUsage heap = ManagementFactory.getMemoryMXBean().getHeapMemoryUsage();
        long used = Math.max(0L, heap.getUsed());
        long committed = Math.max(0L, heap.getCommitted());
        long max = heap.getMax() > 0 ? heap.getMax() : Runtime.getRuntime().maxMemory();
        double usagePct = max > 0 ? round2((double) used * 100.0 / (double) max) : 0.0;

        Map<String, Object> jvm = new LinkedHashMap<>();
        jvm.put("heapUsedBytes", used);
        jvm.put("heapCommittedBytes", committed);
        jvm.put("heapMaxBytes", max);
        jvm.put("heapUsagePercent", usagePct);
        jvm.put("javaVersion", System.getProperty("java.version", "21"));
        jvm.put("threadCount", ManagementFactory.getThreadMXBean().getThreadCount());
        return jvm;
    }

    private double sampleSystemCpuPercent() {
        synchronized (cpuLock) {
            if (Files.isReadable(PROC_STAT)) {
                try {
                    List<String> lines = Files.readAllLines(PROC_STAT);
                    if (!lines.isEmpty() && lines.get(0).startsWith("cpu ")) {
                        String[] parts = lines.get(0).trim().split("\\s+");
                        if (parts.length >= 5) {
                            long user = parseLongSafe(parts[1]);
                            long nice = parseLongSafe(parts[2]);
                            long system = parseLongSafe(parts[3]);
                            long idle = parseLongSafe(parts[4]);
                            long iowait = parts.length > 5 ? parseLongSafe(parts[5]) : 0L;
                            long irq = parts.length > 6 ? parseLongSafe(parts[6]) : 0L;
                            long softirq = parts.length > 7 ? parseLongSafe(parts[7]) : 0L;
                            long steal = parts.length > 8 ? parseLongSafe(parts[8]) : 0L;

                            long idleAll = idle + iowait;
                            long nonIdle = user + nice + system + irq + softirq + steal;
                            long total = idleAll + nonIdle;

                            if (prevTotalCpuTicks > 0) {
                                long totalDelta = total - prevTotalCpuTicks;
                                long idleDelta = idleAll - prevIdleCpuTicks;
                                if (totalDelta > 0) {
                                    double pct = ((double) (totalDelta - idleDelta) / (double) totalDelta) * 100.0;
                                    lastSystemCpuPercent = clampPercent(pct);
                                }
                            }
                            prevTotalCpuTicks = total;
                            prevIdleCpuTicks = idleAll;
                            return lastSystemCpuPercent;
                        }
                    }
                } catch (IOException ignored) {
                    // Fallback to MXBean below
                }
            }

            OperatingSystemMXBean osBean = ManagementFactory.getOperatingSystemMXBean();
            if (osBean instanceof com.sun.management.OperatingSystemMXBean sunBean) {
                double load = sunBean.getCpuLoad();
                if (load >= 0.0) {
                    lastSystemCpuPercent = clampPercent(load * 100.0);
                    return lastSystemCpuPercent;
                }
            }
            return lastSystemCpuPercent;
        }
    }

    private double sampleProcessCpuPercent(OperatingSystemMXBean osBean) {
        if (osBean instanceof com.sun.management.OperatingSystemMXBean sunBean) {
            double load = sunBean.getProcessCpuLoad();
            if (load >= 0.0) {
                return clampPercent(load * 100.0);
            }
        }
        return 0.0;
    }

    private double[] readLoadAverage(OperatingSystemMXBean osBean) {
        if (Files.isReadable(PROC_LOADAVG)) {
            try {
                String content = Files.readString(PROC_LOADAVG).trim();
                String[] parts = content.split("\\s+");
                if (parts.length >= 3) {
                    return new double[]{
                            parseDoubleSafe(parts[0]),
                            parseDoubleSafe(parts[1]),
                            parseDoubleSafe(parts[2])
                    };
                }
            } catch (IOException ignored) {
                // Fallback below
            }
        }
        double load1 = Math.max(0.0, osBean.getSystemLoadAverage());
        return new double[]{load1, 0.0, 0.0};
    }

    private MemInfo readMemoryInfo(OperatingSystemMXBean osBean) {
        if (Files.isReadable(PROC_MEMINFO)) {
            try {
                long memTotalKb = -1L;
                long memAvailableKb = -1L;
                long memFreeKb = 0L;
                long buffersKb = 0L;
                long cachedKb = 0L;
                long swapTotalKb = 0L;
                long swapFreeKb = 0L;

                for (String line : Files.readAllLines(PROC_MEMINFO)) {
                    if (line.startsWith("MemTotal:")) {
                        memTotalKb = parseProcKb(line);
                    } else if (line.startsWith("MemAvailable:")) {
                        memAvailableKb = parseProcKb(line);
                    } else if (line.startsWith("MemFree:")) {
                        memFreeKb = parseProcKb(line);
                    } else if (line.startsWith("Buffers:")) {
                        buffersKb = parseProcKb(line);
                    } else if (line.startsWith("Cached:")) {
                        cachedKb = parseProcKb(line);
                    } else if (line.startsWith("SwapTotal:")) {
                        swapTotalKb = parseProcKb(line);
                    } else if (line.startsWith("SwapFree:")) {
                        swapFreeKb = parseProcKb(line);
                    }
                }

                if (memTotalKb > 0) {
                    long availKb = memAvailableKb >= 0 ? memAvailableKb : (memFreeKb + buffersKb + cachedKb);
                    long totalBytes = memTotalKb * 1024L;
                    long availBytes = Math.min(totalBytes, Math.max(0L, availKb * 1024L));
                    long usedBytes = Math.max(0L, totalBytes - availBytes);
                    long swapTotalBytes = Math.max(0L, swapTotalKb * 1024L);
                    long swapUsedBytes = Math.max(0L, (swapTotalKb - swapFreeKb) * 1024L);
                    return new MemInfo(totalBytes, usedBytes, availBytes, swapTotalBytes, swapUsedBytes);
                }
            } catch (IOException ignored) {
                // Fallback below
            }
        }

        if (osBean instanceof com.sun.management.OperatingSystemMXBean sunBean) {
            long total = Math.max(0L, sunBean.getTotalMemorySize());
            long free = Math.max(0L, sunBean.getFreeMemorySize());
            long used = Math.max(0L, total - free);
            long swapTotal = Math.max(0L, sunBean.getTotalSwapSpaceSize());
            long swapFree = Math.max(0L, sunBean.getFreeSwapSpaceSize());
            return new MemInfo(total, used, free, swapTotal, Math.max(0L, swapTotal - swapFree));
        }

        return new MemInfo(0L, 0L, 0L, 0L, 0L);
    }

    private long readVpsUptimeMs() {
        if (Files.isReadable(PROC_UPTIME)) {
            try {
                String content = Files.readString(PROC_UPTIME).trim();
                String[] parts = content.split("\\s+");
                if (parts.length >= 1) {
                    double seconds = parseDoubleSafe(parts[0]);
                    if (seconds > 0) {
                        return (long) (seconds * 1000.0);
                    }
                }
            } catch (IOException ignored) {
                // Fallback below
            }
        }
        return -1L;
    }

    private static long parseProcKb(String line) {
        String[] parts = line.trim().split("\\s+");
        if (parts.length >= 2) {
            return parseLongSafe(parts[1]);
        }
        return 0L;
    }

    private static long parseLongSafe(String s) {
        try {
            return Long.parseLong(s);
        } catch (NumberFormatException e) {
            return 0L;
        }
    }

    private static double parseDoubleSafe(String s) {
        try {
            return Double.parseDouble(s);
        } catch (NumberFormatException e) {
            return 0.0;
        }
    }

    private static double clampPercent(double val) {
        if (Double.isNaN(val) || Double.isInfinite(val)) {
            return 0.0;
        }
        return Math.max(0.0, Math.min(100.0, val));
    }

    private static double round2(double value) {
        return Math.round(value * 100.0) / 100.0;
    }

    private static String resolveHostname() {
        try {
            return InetAddress.getLocalHost().getHostName();
        } catch (Exception e) {
            return "vps-node";
        }
    }

    private record MemInfo(
            long totalBytes,
            long usedBytes,
            long availableBytes,
            long swapTotalBytes,
            long swapUsedBytes
    ) {
    }

    private record ServerSnapshot(
            String version,
            String bukkitVersion,
            String motd,
            int port,
            int onlinePlayers,
            int maxPlayers,
            double tps1m,
            double tps5m,
            double tps15m,
            double mspt,
            int worldsCount,
            int loadedChunks,
            int totalEntities
    ) {
    }
}
