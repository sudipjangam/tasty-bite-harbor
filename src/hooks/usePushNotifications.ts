import { useEffect, useState } from 'react';
import { Capacitor } from '@capacitor/core';
import { PushNotifications, Token, ActionPerformed, PushNotificationSchema } from '@capacitor/push-notifications';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';

let _activePushUserId: string | null = null;
let _activePushToken: string | null = null;
let _cleanupInFlight: Promise<void> | null = null;

/**
 * Deletes the registered FCM token for the current device user and unregisters
 * native push notifications. Deduplicated so concurrent sign-out callers can
 * await completion before navigating/reloading.
 */
export const cleanupPushNotificationToken = async (): Promise<void> => {
  if (!Capacitor.isNativePlatform()) return;
  if (_cleanupInFlight) return _cleanupInFlight;

  const userId = _activePushUserId;
  const fcmToken = _activePushToken;
  _activePushUserId = null;
  _activePushToken = null;

  _cleanupInFlight = (async () => {
    try {
      if (userId && fcmToken) {
        await supabase
          .from('user_push_tokens')
          .delete()
          .eq('user_id', userId)
          .eq('token', fcmToken);
      }
    } catch (err) {
      console.warn('Error deleting push token on sign-out:', err);
    }
    try {
      await PushNotifications.unregister();
    } catch {
      // Ignore if unregister not supported on platform version
    }
  })().finally(() => {
    _cleanupInFlight = null;
  });

  return _cleanupInFlight;
};

export const usePushNotifications = () => {
  const { user } = useAuth();
  const [token, setToken] = useState<string | null>(null);

  useEffect(() => {
    if (!Capacitor.isNativePlatform()) return;

    const { data: authSub } = supabase.auth.onAuthStateChange((event) => {
      if (event === 'SIGNED_OUT') {
        setToken(null);
        void cleanupPushNotificationToken();
      }
    });

    // Register push notifications only when a user is logged in
    if (!user) {
      return () => {
        authSub.subscription.unsubscribe();
      };
    }

    _activePushUserId = user.id;

    // On success, we should be able to receive notifications
    const addListeners = async () => {
      // Clear existing listeners to prevent duplicates if the hook re-runs
      await PushNotifications.removeAllListeners();

      await PushNotifications.addListener('registration', async (t: Token) => {
        setToken(t.value);
        _activePushToken = t.value;

        // Save the token to our Supabase database so our Edge Function can target it
        if (user) {
          const displayName = (user as any).user_metadata?.first_name
            ? `${(user as any).user_metadata.first_name} ${(user as any).user_metadata.last_name || ''}`.trim()
            : user.email || 'Android User';

          const { error } = await supabase
            .from('user_push_tokens')
            .upsert({
              user_id: user.id,
              token: t.value,
              device_type: Capacitor.getPlatform(),
              user_name: displayName,
              user_email: user.email,
              device_name: `${Capacitor.getPlatform().toUpperCase()} Device`,
              updated_at: new Date().toISOString(),
            } as any, { onConflict: 'user_id, token' });

          if (error) {
            console.error("Error saving push token to DB:", error);
          }
        }
      });

      await PushNotifications.addListener('registrationError', (error: any) => {
        console.error('Error on registration: ', JSON.stringify(error));
      });

      // Show us the notification payload if the app is open on our device
      await PushNotifications.addListener('pushNotificationReceived', (notification: PushNotificationSchema) => {
      });

      // Method called when tapping on a notification
      await PushNotifications.addListener('pushNotificationActionPerformed', (notification: ActionPerformed) => {
      });

    };

    const registerPush = async () => {
      try {
        const permStatus = await PushNotifications.checkPermissions();

        if (permStatus.receive === 'prompt') {
          const newStatus = await PushNotifications.requestPermissions();
          if (newStatus.receive !== 'granted') {
            console.warn('User denied push notification permission');
            return;
          }
        } else if (permStatus.receive !== 'granted') {
          console.warn('Push notification permission is not granted:', permStatus.receive);
          return;
        }

        if (Capacitor.getPlatform() === 'android') {
          try {
            await PushNotifications.createChannel({
              id: 'swadeshi_solutions_channel_silent',
              name: 'Swadeshi Solutions Notifications (Silent)',
              description: 'General notifications for orders (No Sound)',
              importance: 3,
              visibility: 1,
            });
          } catch (channelErr) {
            console.error('Error creating push channel', channelErr);
          }
        }

        // Register with Apple / Google to receive push via APNS/FCM
        // We MUST call this AFTER adding listeners to ensure we catch the 'registration' event
        await PushNotifications.register();
      } catch (e) {
        console.error("Failed to register for push notifications:", e);
      }
    };

    // Sequence is critical: Listeners FIRST, then Register
    const init = async () => {
      await addListeners();
      await registerPush();
    };

    init();

    return () => {
      authSub.subscription.unsubscribe();
      PushNotifications.removeAllListeners();
    };

  }, [user]);

  return { token };
};
