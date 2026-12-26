import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import {
  createResilientFetch,
  isIdempotentMethod,
  isRetryableReadError,
  isRetryableReadStatus,
} from '@/integrations/supabase/client';

describe('resilient fetch helper', () => {
  const originalOnLine = navigator.onLine;

  beforeEach(() => {
    vi.useFakeTimers();
    Object.defineProperty(navigator, 'onLine', {
      configurable: true,
      value: true,
    });
  });

  afterEach(() => {
    vi.useRealTimers();
    Object.defineProperty(navigator, 'onLine', {
      configurable: true,
      value: originalOnLine,
    });
  });

  it('classifies idempotent methods and retryable conditions strictly', () => {
    expect(isIdempotentMethod('GET')).toBe(true);
    expect(isIdempotentMethod('get')).toBe(true);
    expect(isIdempotentMethod('HEAD')).toBe(true);
    expect(isIdempotentMethod('POST')).toBe(false);
    expect(isIdempotentMethod('PATCH')).toBe(false);
    expect(isIdempotentMethod('PUT')).toBe(false);
    expect(isIdempotentMethod('DELETE')).toBe(false);

    expect(isRetryableReadStatus(502)).toBe(true);
    expect(isRetryableReadStatus(503)).toBe(true);
    expect(isRetryableReadStatus(504)).toBe(true);
    expect(isRetryableReadStatus(500)).toBe(false);
    expect(isRetryableReadStatus(400)).toBe(false);
    expect(isRetryableReadStatus(401)).toBe(false);

    expect(isRetryableReadError(new TypeError('Failed to fetch'), false)).toBe(true);
    expect(isRetryableReadError(new TypeError('Failed to fetch'), true)).toBe(false);
    const abortErr = new Error('aborted');
    abortErr.name = 'AbortError';
    expect(isRetryableReadError(abortErr, false)).toBe(true);
    expect(isRetryableReadError(abortErr, true)).toBe(false);
    expect(isRetryableReadError(new Error('permission denied'), false)).toBe(false);
  });

  it('retries a GET read once on stale keep-alive TypeError and succeeds', async () => {
    const okResponse = new Response(JSON.stringify({ ok: true }), { status: 200 });
    const mockFetch = vi
      .fn<typeof fetch>()
      .mockRejectedValueOnce(new TypeError('Failed to fetch'))
      .mockResolvedValueOnce(okResponse);

    const resilientFetch = createResilientFetch(() => mockFetch, {
      getTimeoutMs: 5000,
      retryDelayMs: 100,
      maxReadRetries: 1,
    });

    const promise = resilientFetch('https://api.example.com/rest/v1/tables', {
      method: 'GET',
    });
    await vi.advanceTimersByTimeAsync(150);
    const res = await promise;

    expect(res.status).toBe(200);
    expect(mockFetch).toHaveBeenCalledTimes(2);
  });

  it('retries a GET read once on timeout AbortError and succeeds on attempt 2', async () => {
    const okResponse = new Response('[]', { status: 200 });
    const mockFetch = vi
      .fn<typeof fetch>()
      .mockImplementationOnce((_input, init) => {
        return new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            reject(init.signal?.reason ?? new Error('aborted'));
          });
        });
      })
      .mockResolvedValueOnce(okResponse);

    const resilientFetch = createResilientFetch(() => mockFetch, {
      getTimeoutMs: 2000,
      retryDelayMs: 100,
      maxReadRetries: 1,
    });

    const promise = resilientFetch('https://api.example.com/rest/v1/kitchen_orders');
    await vi.advanceTimersByTimeAsync(2200);
    const res = await promise;

    expect(res.status).toBe(200);
    expect(mockFetch).toHaveBeenCalledTimes(2);
  });

  it('retries a GET read once on 503 gateway error and stops after 1 retry', async () => {
    const mockFetch = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(new Response('bad gateway', { status: 503 }))
      .mockResolvedValueOnce(new Response('still bad', { status: 503 }));

    const resilientFetch = createResilientFetch(() => mockFetch, {
      getTimeoutMs: 5000,
      retryDelayMs: 50,
      maxReadRetries: 1,
    });

    const promise = resilientFetch('https://api.example.com/rest/v1/orders');
    await vi.advanceTimersByTimeAsync(100);
    const res = await promise;

    expect(res.status).toBe(503);
    expect(mockFetch).toHaveBeenCalledTimes(2);
  });

  it('NEVER retries non-idempotent POST, PATCH, PUT, or DELETE mutations', async () => {
    for (const method of ['POST', 'PATCH', 'PUT', 'DELETE']) {
      const mockFetch = vi
        .fn<typeof fetch>()
        .mockRejectedValueOnce(new TypeError('Failed to fetch'));

      const resilientFetch = createResilientFetch(() => mockFetch, {
        getTimeoutMs: 2000,
        mutationTimeoutMs: 5000,
        retryDelayMs: 50,
        maxReadRetries: 1,
      });

      await expect(
        resilientFetch('https://api.example.com/rest/v1/orders', {
          method,
          body: JSON.stringify({ total: 100 }),
        }),
      ).rejects.toThrow('Failed to fetch');
      expect(mockFetch).toHaveBeenCalledTimes(1);
    }
  });

  it('does not retry when caller cancels via AbortSignal', async () => {
    const callerController = new AbortController();
    const mockFetch = vi.fn<typeof fetch>().mockImplementation((_input, init) => {
      return new Promise((_resolve, reject) => {
        init?.signal?.addEventListener('abort', () => {
          const err = new Error('caller cancelled');
          err.name = 'AbortError';
          reject(err);
        });
      });
    });

    const resilientFetch = createResilientFetch(() => mockFetch, {
      getTimeoutMs: 5000,
      retryDelayMs: 50,
      maxReadRetries: 1,
    });

    const promise = resilientFetch('https://api.example.com/rest/v1/orders', {
      signal: callerController.signal,
    });
    callerController.abort();

    await expect(promise).rejects.toThrow();
    expect(mockFetch).toHaveBeenCalledTimes(1);
  });

  it('fails fast without retrying when navigator.onLine is false', async () => {
    Object.defineProperty(navigator, 'onLine', {
      configurable: true,
      value: false,
    });

    const mockFetch = vi
      .fn<typeof fetch>()
      .mockRejectedValueOnce(new TypeError('Failed to fetch'));

    const resilientFetch = createResilientFetch(() => mockFetch, {
      getTimeoutMs: 2000,
      retryDelayMs: 50,
      maxReadRetries: 1,
    });

    await expect(
      resilientFetch('https://api.example.com/rest/v1/tables'),
    ).rejects.toThrow('Failed to fetch');
    expect(mockFetch).toHaveBeenCalledTimes(1);
  });
});
