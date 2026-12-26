import fs from 'fs';
import path from 'path';

const TARGETS = [
  path.join(process.cwd(), 'node_modules', 'cordova-plugin-bluetooth-serial', 'src', 'android', 'com', 'megster', 'cordova', 'BluetoothSerial.java'),
  path.join(process.cwd(), 'android', 'capacitor-cordova-android-plugins', 'src', 'main', 'java', 'com', 'megster', 'cordova', 'BluetoothSerial.java'),
];

const MARKER_V1 = '// SWADESHI_API31_BT_PERMISSIONS_PATCH';
const MARKER_V2 = '// SWADESHI_API31_BT_CONNECT_LIST_PATCH_V2';

function patchFile(filePath) {
  if (!fs.existsSync(filePath)) return;
  let src = fs.readFileSync(filePath, 'utf8');
  if (src.includes(MARKER_V2)) {
    console.log(`[patch-bt-serial] Already patched (v2): ${filePath}`);
    return;
  }

  // 1. Add Build import & marker
  if (!src.includes(MARKER_V1)) {
    src = src.replace(
      'import android.os.Handler;',
      `${MARKER_V1}\n${MARKER_V2}\nimport android.os.Build;\nimport android.os.Handler;`
    );
  } else {
    src = src.replace(MARKER_V1, `${MARKER_V1}\n${MARKER_V2}`);
  }

  // 1b. Add pendingPermissionAction / pendingPermissionArgs fields
  const oldPermField = '    private CallbackContext permissionCallback;';
  const newPermField = `    private CallbackContext permissionCallback;
    private String pendingPermissionAction;
    private CordovaArgs pendingPermissionArgs;`;
  if (!src.includes('pendingPermissionAction')) {
    if (!src.includes(oldPermField)) {
      throw new Error(`Expected permissionCallback field not found in ${filePath}`);
    }
    src = src.replace(oldPermField, newPermField);
  }

  // 1c. Gate LIST, CONNECT, CONNECT_INSECURE on BLUETOOTH_CONNECT (API 31+)
  const oldListConnect = `        if (action.equals(LIST)) {

            listBondedDevices(callbackContext);

        } else if (action.equals(CONNECT)) {

            boolean secure = true;
            connect(args, secure, callbackContext);

        } else if (action.equals(CONNECT_INSECURE)) {

            // see Android docs about Insecure RFCOMM http://goo.gl/1mFjZY
            boolean secure = false;
            connect(args, secure, callbackContext);`;

  const newListConnect = `        if (action.equals(LIST)) {

            if (hasConnectPermission()) {
                listBondedDevices(callbackContext);
            } else {
                pendingPermissionAction = LIST;
                pendingPermissionArgs = args;
                permissionCallback = callbackContext;
                cordova.requestPermissions(this, CHECK_PERMISSIONS_REQ_CODE, getConnectPermissions());
            }

        } else if (action.equals(CONNECT)) {

            if (hasConnectPermission()) {
                boolean secure = true;
                connect(args, secure, callbackContext);
            } else {
                pendingPermissionAction = CONNECT;
                pendingPermissionArgs = args;
                permissionCallback = callbackContext;
                cordova.requestPermissions(this, CHECK_PERMISSIONS_REQ_CODE, getConnectPermissions());
            }

        } else if (action.equals(CONNECT_INSECURE)) {

            // see Android docs about Insecure RFCOMM http://goo.gl/1mFjZY
            if (hasConnectPermission()) {
                boolean secure = false;
                connect(args, secure, callbackContext);
            } else {
                pendingPermissionAction = CONNECT_INSECURE;
                pendingPermissionArgs = args;
                permissionCallback = callbackContext;
                cordova.requestPermissions(this, CHECK_PERMISSIONS_REQ_CODE, getConnectPermissions());
            }`;

  if (!src.includes(oldListConnect)) {
    throw new Error(`Expected LIST/CONNECT block not found in ${filePath}`);
  }
  src = src.replace(oldListConnect, newListConnect);

  // 2. Replace DISCOVER_UNPAIRED gate (supports both fresh and v1-patched sources)
  const oldDiscoverFresh = `        } else if (action.equals(DISCOVER_UNPAIRED)) {

            if (cordova.hasPermission(ACCESS_COARSE_LOCATION)) {
                discoverUnpairedDevices(callbackContext);
            } else {
                permissionCallback = callbackContext;
                cordova.requestPermission(this, CHECK_PERMISSIONS_REQ_CODE, ACCESS_COARSE_LOCATION);
            }`;

  const oldDiscoverV1 = `        } else if (action.equals(DISCOVER_UNPAIRED)) {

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
                pendingPermissionAction = DISCOVER_UNPAIRED;
                pendingPermissionArgs = args;
                permissionCallback = callbackContext;
                cordova.requestPermissions(this, CHECK_PERMISSIONS_REQ_CODE, reqPerms);
            }`;

  if (src.includes(oldDiscoverFresh)) {
    src = src.replace(oldDiscoverFresh, newDiscover);
  } else if (src.includes(oldDiscoverV1)) {
    src = src.replace(oldDiscoverV1, newDiscover);
  } else {
    throw new Error(`Expected DISCOVER_UNPAIRED block not found in ${filePath}`);
  }

  // 2b. Surface SecurityException in listBondedDevices instead of returning empty []
  const oldListBondedSec = `        } catch (SecurityException se) {
            Log.w(TAG, "Bluetooth permission missing for getBondedDevices", se);
            callbackContext.success(deviceList);`;
  const newListBondedSec = `        } catch (SecurityException se) {
            Log.w(TAG, "Bluetooth permission missing for getBondedDevices", se);
            callbackContext.error("Bluetooth permission (Nearby devices) is required to list paired printers.");`;
  if (src.includes(oldListBondedSec)) {
    src = src.replace(oldListBondedSec, newListBondedSec);
  }

  // 2c. Guard connect() against SecurityException on API 31+
  const oldConnectBody = `    private void connect(CordovaArgs args, boolean secure, CallbackContext callbackContext) throws JSONException {
        String macAddress = args.getString(0);
        BluetoothDevice device = bluetoothAdapter.getRemoteDevice(macAddress);

        if (device != null) {
            connectCallback = callbackContext;
            bluetoothSerialService.connect(device, secure);
            buffer.setLength(0);

            PluginResult result = new PluginResult(PluginResult.Status.NO_RESULT);
            result.setKeepCallback(true);
            callbackContext.sendPluginResult(result);

        } else {
            callbackContext.error("Could not connect to " + macAddress);
        }
    }`;
  const newConnectBody = `    private void connect(CordovaArgs args, boolean secure, CallbackContext callbackContext) throws JSONException {
        String macAddress = args.getString(0);
        try {
            BluetoothDevice device = bluetoothAdapter.getRemoteDevice(macAddress);

            if (device != null) {
                connectCallback = callbackContext;
                bluetoothSerialService.connect(device, secure);
                buffer.setLength(0);

                PluginResult result = new PluginResult(PluginResult.Status.NO_RESULT);
                result.setKeepCallback(true);
                callbackContext.sendPluginResult(result);

            } else {
                callbackContext.error("Could not connect to " + macAddress);
            }
        } catch (SecurityException se) {
            Log.w(TAG, "Bluetooth permission missing for connect", se);
            callbackContext.error("Bluetooth permission (Nearby devices) is required to connect to the printer.");
        }
    }`;
  if (src.includes(oldConnectBody)) {
    src = src.replace(oldConnectBody, newConnectBody);
  }

  // 3. Add helpers and action-aware onRequestPermissionResult (fresh or v1)
  const oldPermResultFresh = `    @Override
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

  const oldPermResultV1 = `    private String[] getDiscoveryPermissions() {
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

  const newPermResult = `    private boolean hasConnectPermission() {
        if (Build.VERSION.SDK_INT >= 31) {
            return cordova.hasPermission(Manifest.permission.BLUETOOTH_CONNECT);
        }
        return true;
    }

    private String[] getConnectPermissions() {
        if (Build.VERSION.SDK_INT >= 31) {
            return new String[] {
                Manifest.permission.BLUETOOTH_CONNECT
            };
        }
        return new String[0];
    }

    private String[] getDiscoveryPermissions() {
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

        CallbackContext cb = this.permissionCallback;
        String action = this.pendingPermissionAction;
        CordovaArgs args = this.pendingPermissionArgs;
        this.permissionCallback = null;
        this.pendingPermissionAction = null;
        this.pendingPermissionArgs = null;

        if (grantResults == null || grantResults.length == 0) {
            cb.sendPluginResult(new PluginResult(
                PluginResult.Status.ERROR,
                Build.VERSION.SDK_INT >= 31
                    ? "Bluetooth permission (Nearby devices) is required."
                    : "Location permission is required to discover unpaired devices."
            ));
            return;
        }

        for (int result : grantResults) {
            if (result == PackageManager.PERMISSION_DENIED) {
                LOG.d(TAG, "User *rejected* Bluetooth permission");
                cb.sendPluginResult(new PluginResult(
                        PluginResult.Status.ERROR,
                        Build.VERSION.SDK_INT >= 31
                            ? "Bluetooth permission (Nearby devices) is required."
                            : "Location permission is required to discover unpaired devices.")
                    );
                return;
            }
        }

        if (requestCode == CHECK_PERMISSIONS_REQ_CODE) {
            LOG.d(TAG, "User granted Bluetooth permission for action: " + action);
            if (LIST.equals(action)) {
                listBondedDevices(cb);
            } else if (CONNECT.equals(action) && args != null) {
                connect(args, true, cb);
            } else if (CONNECT_INSECURE.equals(action) && args != null) {
                connect(args, false, cb);
            } else {
                discoverUnpairedDevices(cb);
            }
        }
    }`;

  if (src.includes(oldPermResultFresh)) {
    src = src.replace(oldPermResultFresh, newPermResult);
  } else if (src.includes(oldPermResultV1)) {
    src = src.replace(oldPermResultV1, newPermResult);
  } else {
    throw new Error(`Expected onRequestPermissionResult block not found in ${filePath}`);
  }

  fs.writeFileSync(filePath, src, 'utf8');
  console.log(`[patch-bt-serial] Patched (v2): ${filePath}`);
}

for (const target of TARGETS) {
  patchFile(target);
}
