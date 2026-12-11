package com.hailan.connect.service;

import net.milkbowl.vault.economy.Economy;
import net.milkbowl.vault.economy.EconomyResponse;
import org.bukkit.OfflinePlayer;
import org.bukkit.plugin.java.JavaPlugin;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.atomic.AtomicReference;
import java.util.logging.Logger;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyDouble;
import static org.mockito.Mockito.*;

class VaultEconomyHookTest {

    private JavaPlugin plugin;
    private Economy economy;
    private OfflinePlayer player;
    private AtomicReference<Double> balance;
    private VaultEconomyHook hook;

    @BeforeEach
    void setUp() {
        plugin = mock(JavaPlugin.class);
        when(plugin.getLogger()).thenReturn(Logger.getAnonymousLogger());

        economy = mock(Economy.class);
        when(economy.isEnabled()).thenReturn(true);
        when(economy.getName()).thenReturn("TestVaultEco");
        when(economy.format(anyDouble())).thenAnswer(inv -> String.format("$%.2f", inv.getArgument(0, Double.class)));

        player = mock(OfflinePlayer.class);
        when(player.getUniqueId()).thenReturn(UUID.fromString("11111111-2222-3333-4444-555555555555"));
        when(player.getName()).thenReturn("Steve");
        when(player.isOnline()).thenReturn(true);

        balance = new AtomicReference<>(500.0);
        when(economy.hasAccount(player)).thenReturn(true);
        when(economy.getBalance(player)).thenAnswer(inv -> balance.get());
        when(economy.depositPlayer(eq(player), anyDouble())).thenAnswer(inv -> {
            double amt = inv.getArgument(1, Double.class);
            balance.set(balance.get() + amt);
            return new EconomyResponse(amt, balance.get(), EconomyResponse.ResponseType.SUCCESS, "");
        });
        when(economy.withdrawPlayer(eq(player), anyDouble())).thenAnswer(inv -> {
            double amt = inv.getArgument(1, Double.class);
            balance.set(balance.get() - amt);
            return new EconomyResponse(amt, balance.get(), EconomyResponse.ResponseType.SUCCESS, "");
        });

        VaultEconomyHook.SyncExecutor direct = new VaultEconomyHook.SyncExecutor() {
            @Override
            public <T> T callSync(Callable<T> task, long timeoutSeconds) throws Exception {
                return task.call();
            }
        };
        hook = new VaultEconomyHook(plugin, economy, direct);
    }

    @Test
    void supportsAddRemoveClampAndSetOperations() throws Exception {
        Map<String, Object> added = hook.modifyBalance(player, "add", 250.5, false);
        assertEquals(500.0, added.get("oldBalance"));
        assertEquals(750.5, added.get("newBalance"));

        // Withdrawing more than balance must clamp cleanly to 0 instead of going negative
        Map<String, Object> removed = hook.modifyBalance(player, "remove", 9999.0, false);
        assertEquals(750.5, removed.get("oldBalance"));
        assertEquals(0.0, removed.get("newBalance"));

        Map<String, Object> setUp = hook.modifyBalance(player, "set", 1200.0, false);
        assertEquals(1200.0, setUp.get("newBalance"));

        Map<String, Object> setDown = hook.modifyBalance(player, "set", 400.0, false);
        assertEquals(400.0, setDown.get("newBalance"));
    }

    @Test
    void rejectsNegativeNaNAndUnknownOperations() {
        assertThrows(IllegalArgumentException.class, () -> hook.modifyBalance(player, "add", -10.0, false));
        assertThrows(IllegalArgumentException.class, () -> hook.modifyBalance(player, "add", Double.NaN, false));
        assertThrows(IllegalArgumentException.class, () -> hook.modifyBalance(player, "multiply", 10.0, false));
    }

    @Test
    void surfacesFailedVaultTransactionAsIllegalState() {
        when(economy.depositPlayer(eq(player), anyDouble()))
                .thenReturn(new EconomyResponse(10, 500, EconomyResponse.ResponseType.FAILURE, "Account locked"));

        IllegalStateException ex = assertThrows(
                IllegalStateException.class,
                () -> hook.modifyBalance(player, "add", 10.0, false)
        );
        assertTrue(ex.getMessage().contains("Account locked"));
    }
}
