import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { screen, fireEvent, waitFor, act } from "@testing-library/react";
import { renderWithProviders } from "../../utils/test-utils";

const { appStateListeners } = vi.hoisted(() => ({
  appStateListeners: [] as Array<(state: { isActive: boolean }) => void>,
}));

vi.mock("@capacitor/core", () => ({
  Capacitor: {
    isNativePlatform: () => true,
    getPlatform: () => "android",
  },
  registerPlugin: () => ({}),
}));

vi.mock("@capacitor/app", () => ({
  App: {
    addListener: vi.fn((_event: string, cb: (state: { isActive: boolean }) => void) => {
      appStateListeners.push(cb);
      return Promise.resolve({ remove: vi.fn() });
    }),
  },
}));

import { QSRPrinterDialog } from "@/components/QSR/QSRPrinterDialog";
import { nativePrinterBridge } from "@/services/nativePrinterBridge";

describe("QSRPrinterDialog & nativePrinterBridge Bluetooth discovery", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    appStateListeners.length = 0;
    localStorage.clear();
  });

  afterEach(() => {
    delete (window as any).bluetoothSerial;
    delete (window as any).cordova;
  });

  it("loads paired devices, refreshes on app resume, and discovers nearby printers", async () => {
    const bondedDevices = [
      { name: "MPT-II Thermal", address: "00:11:22:33:44:55" },
    ];
    let listCallCount = 0;

    (window as any).cordova = {
      plugins: {
        permissions: {
          BLUETOOTH_CONNECT: "android.permission.BLUETOOTH_CONNECT",
          BLUETOOTH_SCAN: "android.permission.BLUETOOTH_SCAN",
          ACCESS_FINE_LOCATION: "android.permission.ACCESS_FINE_LOCATION",
          requestPermissions: vi.fn((_perms, onOk) => onOk({ hasPermission: true })),
        },
      },
    };

    (window as any).bluetoothSerial = {
      isEnabled: vi.fn((ok) => ok()),
      isConnected: vi.fn((_ok, err) => err()),
      list: vi.fn((ok) => {
        listCallCount += 1;
        if (listCallCount === 1) {
          ok([]);
        } else {
          ok(bondedDevices);
        }
      }),
      setDeviceDiscoveredListener: vi.fn(),
      clearDeviceDiscoveredListener: vi.fn(),
      discoverUnpaired: vi.fn((ok) =>
        ok([{ name: "RPP-300", address: "AA:BB:CC:DD:EE:FF" }]),
      ),
      connect: vi.fn((_addr, ok) => ok()),
    };

    renderWithProviders(
      <QSRPrinterDialog isOpen={true} onClose={vi.fn()} />,
    );

    expect(
      await screen.findByText(/No paired printers found/i),
    ).toBeInTheDocument();

    // Simulate returning from Android Bluetooth Settings after pairing
    await act(async () => {
      for (const listener of appStateListeners) {
        listener({ isActive: true });
      }
    });

    expect(
      await screen.findByText("MPT-II Thermal (00:11:22:33:44:55)"),
    ).toBeInTheDocument();

    // Scan Nearby adds unpaired/nearby printers too
    fireEvent.click(screen.getByRole("button", { name: /Scan Nearby/i }));
    expect(
      await screen.findByText("RPP-300 (AA:BB:CC:DD:EE:FF) [Nearby]"),
    ).toBeInTheDocument();
  });

  it("surfaces permission denial and Bluetooth OFF errors instead of returning empty list", async () => {
    (window as any).cordova = {
      plugins: {
        permissions: {
          BLUETOOTH_CONNECT: "android.permission.BLUETOOTH_CONNECT",
          BLUETOOTH_SCAN: "android.permission.BLUETOOTH_SCAN",
          requestPermissions: vi.fn((_perms, onOk) => onOk({ hasPermission: false })),
        },
      },
    };
    (window as any).bluetoothSerial = {
      isEnabled: vi.fn((ok) => ok()),
      list: vi.fn((ok) => ok([])),
    };

    await expect(nativePrinterBridge.discoverBluetooth()).rejects.toThrow(
      /Nearby devices/i,
    );

    (window as any).bluetoothSerial.isEnabled = vi.fn((_ok, err) => err());
    await expect(nativePrinterBridge.discoverBluetooth()).rejects.toThrow(
      /Bluetooth is turned OFF/i,
    );

    renderWithProviders(
      <QSRPrinterDialog isOpen={true} onClose={vi.fn()} />,
    );

    await waitFor(() => {
      expect(
        screen.getByText(/Bluetooth is turned OFF/i),
      ).toBeInTheDocument();
    });
  });
});
