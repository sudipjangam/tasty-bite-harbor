package com.swadeshisolutions.app;

import android.app.Application;
import android.util.Log;

public class MainApplication extends Application {
    private static final String TAG = "SwadeshiCrashGuard";

    @Override
    public void onCreate() {
        super.onCreate();

        // Global crash guard to prevent repeated NullPointerException crash loops on Android devices
        final Thread.UncaughtExceptionHandler defaultHandler = Thread.getDefaultUncaughtExceptionHandler();

        Thread.setDefaultUncaughtExceptionHandler((thread, throwable) -> {
            Log.e(TAG, "Caught uncaught exception on thread [" + thread.getName() + "]: " + throwable.getMessage(), throwable);

            String stack = Log.getStackTraceString(throwable);
            // Only intercept known non-fatal exceptions from legacy Bluetooth serial or MIUI OEM quirks;
            // never swallow WebView/Chromium/ViewGroup crashes which leave the UI frozen.
            if (stack.contains("megster") ||
                stack.contains("BluetoothSerial") ||
                stack.contains("Miui")) {
                Log.w(TAG, "Safely suppressed known OEM/BT plugin exception: " + throwable.getClass().getName());
                return;
            }

            // For other fatal errors, delegate to default handler
            if (defaultHandler != null) {
                defaultHandler.uncaughtException(thread, throwable);
            }
        });
    }
}
