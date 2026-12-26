import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { renderHook, act } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import React from 'react';

const {
  mockGetSession,
  mockRefreshSession,
  mockConnect,
  mockIsConnected,
  mockIsConnecting,
  mockConnectionState,
  mockSetAuth,
} = vi.hoisted(() => ({
  mockGetSession: vi.fn(),
  mockRefreshSession: vi.fn(),
  mockConnect: vi.fn(),
  mockIsConnected: vi.fn(() => true),
  mockIsConnecting: vi.fn(() => false),
  mockConnectionState: vi.fn(() => 'open'),
  mockSetAuth: vi.fn(),
}));

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    auth: {
      getSession: mockGetSession,
      refreshSession: mockRefreshSession,
    },
    realtime: {
      connect: mockConnect,
      isConnected: mockIsConnected,
      isConnecting: mockIsConnecting,
      connectionState: mockConnectionState,
      setAuth: mockSetAuth,
    },
  },
}));

vi.mock('@/utils/platform', () => ({
  isNativeApp: () => false,
}));

import {
  APP_WAKE_EVENT,
  INTERACTION_IDLE_THRESHOLD_MS,
  RECOVERY_DEBOUNCE_MS,
  WAKE_IDLE_THRESHOLD_MS,
  isSessionExpiringSoon,
  reconnectRealtimeIfNeeded,
  refreshSessionIfNeeded,
  shouldTriggerWakeRecovery,
  useIdleWakeRecovery,
} from '@/hooks/useIdleWakeRecovery';

function createWrapper(queryClient: QueryClient) {
  return ({ children }: { children: React.ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  );
}

describe('useIdleWakeRecovery', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-12-26T10:00:00.000Z'));
    vi.clearAllMocks();
    Object.defineProperty(navigator, 'onLine', {
      configurable: true,
      value: true,
    });
    mockGetSession.mockResolvedValue({
      data: {
        session: {
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          access_token: 'valid-token',
        },
      },
    });
    mockRefreshSession.mockResolvedValue({
      data: {
        session: {
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          access_token: 'refreshed-token',
        },
      },
    });
    mockIsConnected.mockReturnValue(true);
    mockIsConnecting.mockReturnValue(false);
    mockConnectionState.mockReturnValue('open');

    queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
  });

  afterEach(() => {
    queryClient.clear();
    vi.useRealTimers();
  });

  it('evaluates session expiry and wake thresholds accurately', () => {
    const now = Date.now();
    expect(isSessionExpiringSoon(Math.floor(now / 1000) + 60, now)).toBe(true);
    expect(isSessionExpiringSoon(Math.floor(now / 1000) - 10, now)).toBe(true);
    expect(isSessionExpiringSoon(Math.floor(now / 1000) + 600, now)).toBe(false);
    expect(isSessionExpiringSoon(null, now)).toBe(false);

    expect(
      shouldTriggerWakeRecovery({
        reason: 'visibilitychange',
        idleMs: 30_000,
        sinceLastRecoveryMs: 60_000,
      }),
    ).toBe(false);
    expect(
      shouldTriggerWakeRecovery({
        reason: 'visibilitychange',
        idleMs: WAKE_IDLE_THRESHOLD_MS,
        sinceLastRecoveryMs: 60_000,
      }),
    ).toBe(true);
    expect(
      shouldTriggerWakeRecovery({
        reason: 'interaction',
        idleMs: WAKE_IDLE_THRESHOLD_MS,
        sinceLastRecoveryMs: 60_000,
      }),
    ).toBe(false);
    expect(
      shouldTriggerWakeRecovery({
        reason: 'interaction',
        idleMs: INTERACTION_IDLE_THRESHOLD_MS,
        sinceLastRecoveryMs: 60_000,
      }),
    ).toBe(true);
    expect(
      shouldTriggerWakeRecovery({
        reason: 'online',
        idleMs: 5_000,
        sinceLastRecoveryMs: 60_000,
        isOnline: true,
      }),
    ).toBe(true);
    expect(
      shouldTriggerWakeRecovery({
        reason: 'online',
        idleMs: 5_000,
        sinceLastRecoveryMs: 60_000,
        isOnline: false,
      }),
    ).toBe(false);
  });

  it('refreshes expiring sessions and updates Realtime auth token', async () => {
    mockGetSession.mockResolvedValueOnce({
      data: {
        session: {
          expires_at: Math.floor(Date.now() / 1000) + 30,
          access_token: 'expiring-token',
        },
      },
    });

    const refreshed = await refreshSessionIfNeeded();
    expect(refreshed).toBe(true);
    expect(mockRefreshSession).toHaveBeenCalledTimes(1);
    expect(mockSetAuth).toHaveBeenCalledWith('refreshed-token');
  });

  it('reconnects Realtime only when disconnected and not connecting', () => {
    mockIsConnected.mockReturnValue(true);
    expect(reconnectRealtimeIfNeeded()).toBe(false);
    expect(mockConnect).not.toHaveBeenCalled();

    mockIsConnected.mockReturnValue(false);
    mockIsConnecting.mockReturnValue(true);
    mockConnectionState.mockReturnValue('connecting');
    expect(reconnectRealtimeIfNeeded()).toBe(false);
    expect(mockConnect).not.toHaveBeenCalled();

    mockIsConnecting.mockReturnValue(false);
    mockConnectionState.mockReturnValue('closed');
    expect(reconnectRealtimeIfNeeded()).toBe(true);
    expect(mockConnect).toHaveBeenCalledTimes(1);
  });

  it('triggers wake recovery on pointerdown after >=2 min screen-on idle and emits app:wake', async () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    const wakeEvents: CustomEvent[] = [];
    const onWake = (e: Event) => wakeEvents.push(e as CustomEvent);
    window.addEventListener(APP_WAKE_EVENT, onWake);

    mockIsConnected.mockReturnValue(false);
    mockConnectionState.mockReturnValue('closed');

    renderHook(() => useIdleWakeRecovery(), {
      wrapper: createWrapper(queryClient),
    });

    // Advance 30s — below 2 min interaction threshold
    await act(async () => {
      vi.advanceTimersByTime(30_000);
      window.dispatchEvent(new Event('pointerdown'));
      await Promise.resolve();
    });
    expect(mockConnect).not.toHaveBeenCalled();
    expect(wakeEvents).toHaveLength(0);

    // Advance 2m+ with no activity
    await act(async () => {
      vi.advanceTimersByTime(INTERACTION_IDLE_THRESHOLD_MS + 1_000);
      window.dispatchEvent(new Event('pointerdown'));
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(mockConnect).toHaveBeenCalledTimes(1);
    expect(invalidateSpy).toHaveBeenCalledWith({
      type: 'active',
      stale: true,
    });
    expect(wakeEvents).toHaveLength(1);
    expect(wakeEvents[0].detail.reason).toBe('interaction');

    window.removeEventListener(APP_WAKE_EVENT, onWake);
  });

  it('debounces focus/visibility wake and enforces 60s idle threshold', async () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    renderHook(() => useIdleWakeRecovery(), {
      wrapper: createWrapper(queryClient),
    });

    // 10s idle focus should be ignored
    await act(async () => {
      vi.advanceTimersByTime(10_000);
      window.dispatchEvent(new Event('focus'));
      vi.advanceTimersByTime(RECOVERY_DEBOUNCE_MS + 50);
      await Promise.resolve();
    });
    expect(invalidateSpy).not.toHaveBeenCalled();

    // 90s idle focus triggers once even when focus + online fire close together
    await act(async () => {
      vi.advanceTimersByTime(90_000);
      window.dispatchEvent(new Event('focus'));
      window.dispatchEvent(new Event('focus'));
      vi.advanceTimersByTime(RECOVERY_DEBOUNCE_MS + 50);
      await Promise.resolve();
      await Promise.resolve();
    });
    expect(invalidateSpy).toHaveBeenCalledTimes(1);
  });
});
