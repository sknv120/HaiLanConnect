package com.hailan.connect.web;

import com.hailan.connect.config.BridgeConfig;
import io.netty.handler.ssl.SslContext;
import io.netty.handler.ssl.SslContextBuilder;
import io.netty.handler.ssl.SslProvider;

import javax.net.ssl.KeyManagerFactory;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermission;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.logging.Logger;
import java.util.regex.Pattern;

/**
 * Provisioning and loading of built-in Netty TLS contexts (pure JDK JSSE provider so
 * relocated Netty shades never trip over native OpenSSL JNI bindings).
 */
public final class TlsContextFactory {

    private static final String KEY_ALIAS = "hailanconnect";
    private static final Pattern IPV4_PATTERN = Pattern.compile("^(\\d{1,3}\\.){3}\\d{1,3}$");
    private static final Pattern HOSTNAME_PATTERN = Pattern.compile("^[A-Za-z0-9.-]{1,253}$");

    private TlsContextFactory() {
    }

    public record TlsBundle(
            SslContext sslContext,
            String sha256Fingerprint,
            String mode,
            String subject,
            long notAfterEpochMs
    ) {
    }

    public static TlsBundle loadOrCreate(Path dataDir, BridgeConfig config, Logger logger) throws Exception {
        if (!config.isTlsEnabled()) {
            return null;
        }
        if ("custom".equalsIgnoreCase(config.getTlsMode())) {
            return loadCustomPem(dataDir, config);
        }
        return loadOrGenerateAutoPkcs12(dataDir, config, logger);
    }

    private static TlsBundle loadCustomPem(Path dataDir, BridgeConfig config) throws Exception {
        Path certFile = resolvePath(dataDir, config.getTlsCertPath());
        Path keyFile = resolvePath(dataDir, config.getTlsKeyPath());
        if (!Files.isRegularFile(certFile)) {
            throw new IllegalStateException("找不到自定义 TLS 证书文件: " + certFile.toAbsolutePath());
        }
        if (!Files.isRegularFile(keyFile)) {
            throw new IllegalStateException("找不到自定义 TLS 私钥文件: " + keyFile.toAbsolutePath());
        }

        X509Certificate leafCert;
        try (InputStream in = Files.newInputStream(certFile)) {
            CertificateFactory cf = CertificateFactory.getInstance("X.509");
            Certificate parsed = cf.generateCertificate(in);
            if (!(parsed instanceof X509Certificate x509)) {
                throw new IllegalStateException("TLS 证书不是有效的 X.509 证书: " + certFile.toAbsolutePath());
            }
            leafCert = x509;
        }

        SslContext sslContext = SslContextBuilder.forServer(certFile.toFile(), keyFile.toFile())
                .sslProvider(SslProvider.JDK)
                .protocols("TLSv1.3", "TLSv1.2")
                .build();

        return new TlsBundle(
                sslContext,
                computeSha256Fingerprint(leafCert),
                "custom",
                leafCert.getSubjectX500Principal().getName(),
                leafCert.getNotAfter().getTime()
        );
    }

    private static TlsBundle loadOrGenerateAutoPkcs12(
            Path dataDir,
            BridgeConfig config,
            Logger logger
    ) throws Exception {
        Path keystorePath = resolvePath(dataDir, config.getTlsKeystorePath());
        Path passFile = keystorePath.resolveSibling(".keystore.pass");

        if (!Files.isRegularFile(keystorePath)) {
            Path parent = keystorePath.getParent();
            if (parent != null) {
                Files.createDirectories(parent);
            }
            String password = BridgeConfig.generateSecureToken(32);
            Files.writeString(passFile, password + "\n", StandardCharsets.UTF_8);
            restrictOwnerOnly(passFile);

            generateSelfSignedPkcs12(keystorePath, passFile, config.getBindHost());
            restrictOwnerOnly(keystorePath);
            if (logger != null) {
                logger.info("已自动生成自签名 TLS 证书至 " + keystorePath.toAbsolutePath());
            }
        }

        if (!Files.isRegularFile(passFile)) {
            throw new IllegalStateException(
                    "检测到 TLS 证书库 " + keystorePath.toAbsolutePath()
                            + " 但缺少密钥口令文件 " + passFile.toAbsolutePath()
                            + "，请删除证书库后重载插件以重新生成。"
            );
        }

        char[] password = Files.readString(passFile, StandardCharsets.UTF_8).trim().toCharArray();
        KeyStore keyStore = KeyStore.getInstance("PKCS12");
        try (InputStream in = Files.newInputStream(keystorePath)) {
            keyStore.load(in, password);
        }

        X509Certificate cert = extractLeafCert(keyStore);
        if (cert == null) {
            throw new IllegalStateException("PKCS#12 证书库中未找到有效的 X.509 证书: " + keystorePath.toAbsolutePath());
        }

        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(keyStore, password);

        SslContext sslContext = SslContextBuilder.forServer(kmf)
                .sslProvider(SslProvider.JDK)
                .protocols("TLSv1.3", "TLSv1.2")
                .build();

        return new TlsBundle(
                sslContext,
                computeSha256Fingerprint(cert),
                "auto",
                cert.getSubjectX500Principal().getName(),
                cert.getNotAfter().getTime()
        );
    }

    private static void generateSelfSignedPkcs12(
            Path keystorePath,
            Path passFile,
            String bindHost
    ) throws Exception {
        Path keytool = resolveKeytoolBinary();
        List<String> cmd = new ArrayList<>();
        cmd.add(keytool.toAbsolutePath().toString());
        cmd.add("-genkeypair");
        cmd.add("-alias");
        cmd.add(KEY_ALIAS);
        cmd.add("-keyalg");
        cmd.add("EC");
        cmd.add("-groupname");
        cmd.add("secp256r1");
        cmd.add("-sigalg");
        cmd.add("SHA256withECDSA");
        cmd.add("-validity");
        cmd.add("3650");
        cmd.add("-storetype");
        cmd.add("PKCS12");
        cmd.add("-keystore");
        cmd.add(keystorePath.toAbsolutePath().toString());
        cmd.add("-storepass:file");
        cmd.add(passFile.toAbsolutePath().toString());
        cmd.add("-dname");
        cmd.add("CN=HaiLanConnect, OU=PaperBridge, O=HaiLanConnect");
        cmd.add("-ext");
        cmd.add("BasicConstraints:critical=ca:false");
        cmd.add("-ext");
        cmd.add("KeyUsage:critical=digitalSignature");
        cmd.add("-ext");
        cmd.add("ExtendedKeyUsage=serverAuth");
        cmd.add("-ext");
        cmd.add(buildSanExtension(bindHost));

        ProcessBuilder pb = new ProcessBuilder(cmd);
        pb.redirectErrorStream(true);
        Process process = pb.start();
        try {
            process.getOutputStream().close();
        } catch (IOException ignored) {
        }

        StringBuilder outputBuf = new StringBuilder();
        Thread drainThread = Thread.ofVirtual().start(() -> {
            try (InputStream in = process.getInputStream()) {
                outputBuf.append(new String(in.readAllBytes(), StandardCharsets.UTF_8));
            } catch (IOException ignored) {
            }
        });

        boolean finished = process.waitFor(30, TimeUnit.SECONDS);
        if (!finished) {
            process.destroyForcibly();
            drainThread.join(1000);
            Files.deleteIfExists(keystorePath);
            throw new IllegalStateException("keytool 生成 TLS 证书超时");
        }
        drainThread.join(2000);
        if (process.exitValue() != 0 || !Files.isRegularFile(keystorePath)) {
            Files.deleteIfExists(keystorePath);
            throw new IllegalStateException(
                    "keytool 生成 TLS 证书失败 (exit=" + process.exitValue() + "): " + outputBuf.toString().trim()
            );
        }
    }

    static String buildSanExtension(String bindHost) {
        StringBuilder san = new StringBuilder("SAN=DNS:localhost,IP:127.0.0.1");
        if (bindHost != null) {
            String trimmed = bindHost.trim();
            if (!trimmed.isEmpty()
                    && !"0.0.0.0".equals(trimmed)
                    && !"::".equals(trimmed)
                    && !"127.0.0.1".equals(trimmed)
                    && !"localhost".equalsIgnoreCase(trimmed)) {
                if (IPV4_PATTERN.matcher(trimmed).matches() || trimmed.contains(":")) {
                    String cleanIp = trimmed.replace("[", "").replace("]", "");
                    san.append(",IP:").append(cleanIp);
                } else if (HOSTNAME_PATTERN.matcher(trimmed).matches()) {
                    san.append(",DNS:").append(trimmed);
                }
            }
        }
        return san.toString();
    }

    private static Path resolveKeytoolBinary() {
        String javaHome = System.getProperty("java.home");
        boolean isWindows = System.getProperty("os.name", "").toLowerCase(Locale.ROOT).contains("win");
        String binName = isWindows ? "keytool.exe" : "keytool";
        if (javaHome != null && !javaHome.isBlank()) {
            Path candidate = Path.of(javaHome, "bin", binName);
            if (Files.isExecutable(candidate)) {
                return candidate;
            }
        }
        return Path.of(binName);
    }

    private static X509Certificate extractLeafCert(KeyStore keyStore) throws Exception {
        Certificate direct = keyStore.getCertificate(KEY_ALIAS);
        if (direct instanceof X509Certificate x509) {
            return x509;
        }
        Enumeration<String> aliases = keyStore.aliases();
        while (aliases.hasMoreElements()) {
            Certificate c = keyStore.getCertificate(aliases.nextElement());
            if (c instanceof X509Certificate x509) {
                return x509;
            }
        }
        return null;
    }

    public static String computeSha256Fingerprint(X509Certificate cert) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        byte[] digest = md.digest(cert.getEncoded());
        StringBuilder sb = new StringBuilder(digest.length * 3 - 1);
        for (int i = 0; i < digest.length; i++) {
            if (i > 0) {
                sb.append(':');
            }
            sb.append(String.format(Locale.ROOT, "%02X", digest[i] & 0xFF));
        }
        return sb.toString();
    }

    private static Path resolvePath(Path dataDir, String configuredPath) {
        Path p = Path.of(configuredPath == null ? "" : configuredPath.trim());
        if (p.isAbsolute() || dataDir == null) {
            return p;
        }
        return dataDir.resolve(p).normalize();
    }

    private static void restrictOwnerOnly(Path file) {
        try {
            Set<PosixFilePermission> perms = EnumSet.of(
                    PosixFilePermission.OWNER_READ,
                    PosixFilePermission.OWNER_WRITE
            );
            Files.setPosixFilePermissions(file, perms);
        } catch (UnsupportedOperationException | IOException ignored) {
            // Non-POSIX filesystems (e.g. Windows / FAT) safely ignore POSIX chmod
        }
    }
}
