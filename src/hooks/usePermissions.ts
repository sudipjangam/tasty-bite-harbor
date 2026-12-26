import { useEffect } from 'react';
import { Capacitor } from '@capacitor/core';
import { LocalNotifications } from '@capacitor/local-notifications';

export const usePermissions = () => {
  useEffect(() => {
    if (!Capacitor.isNativePlatform()) return;

    let timer: NodeJS.Timeout;

    const requestAllPermissions = async () => {
      try {
        // 1. Request Local Notification Permissions safely if needed
        try {
          const status = await LocalNotifications.checkPermissions();
          if (status.display === 'prompt') {
            await LocalNotifications.requestPermissions();
          }
        } catch (e) {
          console.warn("LocalNotifications permission check failed", e);
        }

        // 2. Request Bluetooth Permissions (Android 12+) via cordova plugin safely after a short pause
        setTimeout(() => {
          if (Capacitor.getPlatform() === 'android') {
            const match = navigator.userAgent.match(/Android\s+(\d+)/i);
            const isBelow12 = match ? Number.parseInt(match[1], 10) < 12 : false;
            const perms = (window as any).cordova?.plugins?.permissions;
            if (perms) {
              const PERMISSIONS = (
                isBelow12
                  ? [perms.ACCESS_FINE_LOCATION]
                  : [perms.BLUETOOTH_CONNECT, perms.BLUETOOTH_SCAN]
              ).filter(Boolean);

              if (PERMISSIONS.length > 0) {
                perms.requestPermissions(
                  PERMISSIONS,
                  (_status: any) => {},
                  (err: any) => console.warn('Bluetooth permissions request note:', err)
                );
              }
            }
          }
        }, 1500);
      } catch (err) {
        console.warn('Error requesting permissions:', err);
      }
    };

    // Stagger after splash screen and initial UI mount (3.5s) to prevent collision with push auth
    timer = setTimeout(requestAllPermissions, 3500);

    return () => {
      if (timer) clearTimeout(timer);
    };
  }, []);
};
