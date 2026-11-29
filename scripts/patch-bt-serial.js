import fs from 'fs';
import path from 'path';

const TARGETS = [
  path.join(process.cwd(), 'node_modules', 'cordova-plugin-bluetooth-serial', 'src', 'android', 'com', 'megster', 'cordova', 'BluetoothSerial.java'),
  path.join(process.cwd(), 'android', 'capacitor-cordova-android-plugins', 'src', 'main', 'java', 'com', 'megster', 'cordova', 'BluetoothSerial.java'),
];

const MARKER = '// SWADESHI_API31_BT_PERMISSIONS_PATCH';

function patchFile(filePath) {
  if (!fs.existsSync(filePath)) return;
  let src = fs.readFileSync(filePath, 'utf8');
  if (src.includes(MARKER)) {
    console.log(`[patch-bt-serial] Already patched: ${filePath}`);
    return;
  }

  // 1. Add Build import
  src = src.replace(
    'import android.os.Handler;',
    `${MARKER}\nimport android.os.Build;\nimport android.os.Handler;`
  );

  // 2. Replace DISCOVER_UNPAIRED location-only gate with API-level-aware check
  const oldDiscover = `        } else if (action.equals(DISCOVER_UNPAIRED)) {

            if (cordova.hasPermission(ACCESS_COARSE_LOCATION)) {
                discoverUnpairedDevices(callbackContext);
            } else {
                permissionCallback = callbackContext;
                cordova.requestPermission(this, CHECK_PERMISSIONS_REQ_CODE, ACCESS_COARSE_LOCATION);
            }`;

  const newDiscover = `        } else if (action.equals(DISCOVER_UNPAIRED)) {

            String[] reqPerms = getDiscoveryPermissions();
            boolean hasAll = true;
            for (String p : reqPerms) {
                if (!cordova.hasPermission(p)) {
                    hasAll = false;
                    break;
                }
            }
            if (hasAll) {
                discoverUnpairedDevices(callbackContext);
            } else {
                permissionCallback = callbackContext;
                cordova.requestPermissions(this, CHECK_PERMISSIONS_REQ_CODE, reqPerms);
            }`;

  if (!src.includes(oldDiscover)) {
    throw new Error(`Expected DISCOVER_UNPAIRED block not found in ${filePath}`);
  }
  src = src.replace(oldDiscover, newDiscover);

  // 3. Add getDiscoveryPermissions() and update onRequestPermissionResult
  const oldPermResult = `    @Override
    public void onRequestPermissionResult(int requestCode, String[] permissions,
                                          int[] grantResults) throws JSONException {

        for(int result:grantResults) {
            if(result == PackageManager.PERMISSION_DENIED) {
                LOG.d(TAG, "User *rejected* location permission");
                this.permissionCallback.sendPluginResult(new PluginResult(
                        PluginResult.Status.ERROR,
                        "Location permission is required to discover unpaired devices.")
                    );
                return;
            }
        }

        switch(requestCode) {
            case CHECK_PERMISSIONS_REQ_CODE:
                LOG.d(TAG, "User granted location permission");
                discoverUnpairedDevices(permissionCallback);
                break;
        }
    }`;

  const newPermResult = `    private String[] getDiscoveryPermissions() {
        if (Build.VERSION.SDK_INT >= 31) {
            return new String[] {
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT
            };
        }
        return new String[] { ACCESS_COARSE_LOCATION };
    }

    @Override
    public void onRequestPermissionResult(int requestCode, String[] permissions,
                                          int[] grantResults) throws JSONException {
        if (this.permissionCallback == null) {
            return;
        }

        if (grantResults == null || grantResults.length == 0) {
            this.permissionCallback.sendPluginResult(new PluginResult(
                PluginResult.Status.ERROR,
                Build.VERSION.SDK_INT >= 31
                    ? "Bluetooth scan/connect permissions are required to discover devices."
                    : "Location permission is required to discover unpaired devices."
            ));
            this.permissionCallback = null;
            return;
        }

        for (int result : grantResults) {
            if (result == PackageManager.PERMISSION_DENIED) {
                LOG.d(TAG, "User *rejected* discovery permission");
                this.permissionCallback.sendPluginResult(new PluginResult(
                        PluginResult.Status.ERROR,
                        Build.VERSION.SDK_INT >= 31
                            ? "Bluetooth scan/connect permissions are required to discover devices."
                            : "Location permission is required to discover unpaired devices.")
                    );
                this.permissionCallback = null;
                return;
            }
        }

        switch (requestCode) {
            case CHECK_PERMISSIONS_REQ_CODE:
                LOG.d(TAG, "User granted discovery permission");
                CallbackContext cb = this.permissionCallback;
                this.permissionCallback = null;
                discoverUnpairedDevices(cb);
                break;
        }
    }`;

  if (!src.includes(oldPermResult)) {
    throw new Error(`Expected onRequestPermissionResult block not found in ${filePath}`);
  }
  src = src.replace(oldPermResult, newPermResult);

  fs.writeFileSync(filePath, src, 'utf8');
  console.log(`[patch-bt-serial] Patched: ${filePath}`);
}

for (const target of TARGETS) {
  patchFile(target);
}
