package com.swadeshisolutions.app;

import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebView;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.WebViewListener;

public class MainActivity extends BridgeActivity {
    private static final String TAG = "MainActivity";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        try {
            // Register custom TCP printer plugin before bridge initialises
            registerPlugin(TcpPrinterPlugin.class);
        } catch (Exception e) {
            Log.e(TAG, "Failed to register custom plugins", e);
        }

        try {
            super.onCreate(savedInstanceState);
        } catch (Exception e) {
            Log.e(TAG, "Exception during super.onCreate", e);
        }

        try {
            if (getBridge() != null) {
                getBridge().addWebViewListener(new WebViewListener() {
                    @Override
                    public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                        boolean didCrash = detail != null && detail.didCrash();
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && detail != null) {
                            Log.e(TAG, "WebView renderer gone (didCrash=" + didCrash
                                    + ", priority=" + detail.rendererPriorityAtExit() + ")");
                        } else {
                            Log.e(TAG, "WebView renderer gone (didCrash=" + didCrash + ")");
                        }
                        if (!isFinishing() && !isDestroyed()) {
                            runOnUiThread(() -> {
                                if (!isFinishing() && !isDestroyed()) {
                                    try {
                                        recreate();
                                    } catch (Exception err) {
                                        Log.e(TAG, "Failed to recreate activity after renderer exit", err);
                                    }
                                }
                            });
                        }
                        // Return true so Android does not kill the host process on idle/OOM renderer reclaim
                        return true;
                    }
                });
            }
        } catch (Exception e) {
            Log.e(TAG, "Failed to register WebViewListener", e);
        }
    }

    @Override
    public void onTrimMemory(int level) {
        try {
            super.onTrimMemory(level);
            if (level >= TRIM_MEMORY_COMPLETE) {
                if (getBridge() != null && getBridge().getWebView() != null) {
                    getBridge().getWebView().clearCache(false);
                }
            }
        } catch (Exception ignored) {
        }
    }
}
