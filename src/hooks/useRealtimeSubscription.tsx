
import { useEffect, useRef } from 'react';
import { supabase } from '@/integrations/supabase/client';
import { useQueryClient } from '@tanstack/react-query';

interface UseRealtimeSubscriptionOptions {
  table: string;
  queryKey: string | unknown[];
  schema?: string;
  filter?: { column: string; value: any } | null;
  debounceMs?: number;
  enabled?: boolean;
}

export const useRealtimeSubscription = ({
  table,
  queryKey,
  schema = 'public',
  filter = null,
  debounceMs = 0,
  enabled = true,
}: UseRealtimeSubscriptionOptions) => {
  const queryClient = useQueryClient();
  const queryKeyRef = useRef(queryKey);
  queryKeyRef.current = queryKey;
  const serializedQueryKey = Array.isArray(queryKey) ? JSON.stringify(queryKey) : queryKey;
  const filterColumn = filter?.column;
  const filterValue = filter?.value;

  useEffect(() => {
    if (!enabled) return;

    let timeoutId: NodeJS.Timeout;

    // Create subscription options
    const subscriptionOptions: any = {
      schema,
      table,
      event: '*', // Listen for all events (INSERT, UPDATE, DELETE)
    };

    // Add filter if provided
    if (filterColumn && filterValue !== undefined && filterValue !== null) {
      subscriptionOptions.filter = `${filterColumn}=eq.${filterValue}`;
    }

    // BUG-10 fix: use safe random UUID suffix to prevent channel collisions
    const uuidSuffix = (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function')
      ? crypto.randomUUID().slice(0, 12)
      : Math.random().toString(36).substring(2, 14);
    const channelId = `${table}-${filterColumn ? `${filterColumn}-${filterValue}` : 'all'}-${uuidSuffix}`;
    const channel = supabase
      .channel(channelId)
      .on('postgres_changes', subscriptionOptions, () => {
        const key = Array.isArray(queryKeyRef.current)
          ? queryKeyRef.current
          : [queryKeyRef.current];
        // Debounce the invalidation to prevent refetch thrashing
        if (debounceMs > 0) {
          clearTimeout(timeoutId);
          timeoutId = setTimeout(() => {
            queryClient.invalidateQueries({ queryKey: key });
          }, debounceMs);
        } else {
          queryClient.invalidateQueries({ queryKey: key });
        }
      })
      .subscribe();

    // Clean up subscription when component unmounts
    return () => {
      clearTimeout(timeoutId);
      supabase.removeChannel(channel);
    };
  }, [table, schema, serializedQueryKey, queryClient, filterColumn, filterValue, debounceMs, enabled]);
};

export default useRealtimeSubscription;
