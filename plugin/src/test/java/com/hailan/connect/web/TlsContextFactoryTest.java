package com.hailan.connect.web;

import com.hailan.connect.config.BridgeConfig;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Set;
import java.util.logging.Logger;

import static org.junit.jupiter.api.Assertions.*;

class TlsContextFactoryTest {

    @Test
    void autoGeneratesAndReloadsStablePkcs12CertWithValidSha256Fingerprint(@TempDir Path tempDir) throws Exception {
        BridgeConfig cfg = new BridgeConfig(
                "0.0.0.0",
                25580,
                "Test Server",
                true,
                "auto",
                "certs/hailan-tls.p12",
                "certs/fullchain.pem",
                "certs/privkey.pem",
                "admin-token-1234567890",
                List.of(new BridgeConfig.TokenEntry("default-admin", "admin-token-1234567890", BridgeConfig.Role.ADMIN)),
                Set.of(),
                true,
                2,
                300,
                300
        );

        TlsContextFactory.TlsBundle first = TlsContextFactory.loadOrCreate(tempDir, cfg, Logger.getAnonymousLogger());
        assertNotNull(first);
        assertNotNull(first.sslContext());
        assertEquals("auto", first.mode());
        assertTrue(first.sha256Fingerprint().matches("^([0-9A-F]{2}:){31}[0-9A-F]{2}$"),
                "Fingerprint must be 32 colon-separated uppercase hex bytes: " + first.sha256Fingerprint());
        assertTrue(Files.isRegularFile(tempDir.resolve("certs/hailan-tls.p12")));
        assertTrue(Files.isRegularFile(tempDir.resolve("certs/.keystore.pass")));

        // Second load must reuse existing cert and produce the exact same fingerprint (TOFU stability)
        TlsContextFactory.TlsBundle second = TlsContextFactory.loadOrCreate(tempDir, cfg, Logger.getAnonymousLogger());
        assertNotNull(second);
        assertEquals(first.sha256Fingerprint(), second.sha256Fingerprint());
    }

    @Test
    void buildSanExtensionHandlesWildcardIpAndHostname() {
        assertEquals("SAN=DNS:localhost,IP:127.0.0.1", TlsContextFactory.buildSanExtension("0.0.0.0"));
        assertEquals("SAN=DNS:localhost,IP:127.0.0.1", TlsContextFactory.buildSanExtension("127.0.0.1"));
        assertEquals("SAN=DNS:localhost,IP:127.0.0.1,IP:192.168.1.50", TlsContextFactory.buildSanExtension("192.168.1.50"));
        assertEquals("SAN=DNS:localhost,IP:127.0.0.1,DNS:mc.example.com", TlsContextFactory.buildSanExtension("mc.example.com"));
    }
}
