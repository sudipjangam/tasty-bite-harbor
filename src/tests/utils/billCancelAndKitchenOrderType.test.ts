import { describe, it, expect, beforeEach } from "vitest";
import { toKitchenOrderType, formatItemsSummary } from "@/lib/order-utils";
import {
  cacheManagerPinHash,
  verifyManagerPinOffline,
} from "@/utils/billCancelSecurity";

describe("toKitchenOrderType", () => {
  it("normalizes non-chargeable variants to nc", () => {
    expect(toKitchenOrderType("non-chargeable")).toBe("nc");
    expect(toKitchenOrderType("non_chargeable")).toBe("nc");
    expect(toKitchenOrderType("nc")).toBe("nc");
  });

  it("normalizes hyphenated and spaced order types", () => {
    expect(toKitchenOrderType("dine-in")).toBe("dine_in");
    expect(toKitchenOrderType("dine in")).toBe("dine_in");
    expect(toKitchenOrderType("take-away")).toBe("takeaway");
    expect(toKitchenOrderType("room-service")).toBe("room_service");
    expect(toKitchenOrderType("delivery")).toBe("delivery");
    expect(toKitchenOrderType(undefined)).toBe("dine_in");
  });
});

describe("Manager PIN offline hash verification", () => {
  beforeEach(() => {
    localStorage.clear();
  });

  it("caches hashed PIN without plaintext and verifies offline", async () => {
    const restId = "rest-123";
    await cacheManagerPinHash(restId, "4589");

    const stored = localStorage.getItem(`tbh_mgr_pin_hash_${restId}`);
    expect(stored).toBeTruthy();
    expect(stored).not.toContain("4589");

    expect(await verifyManagerPinOffline(restId, "4589")).toBe(true);
    expect(await verifyManagerPinOffline(restId, "0000")).toBe(false);
    expect(await verifyManagerPinOffline("other-rest", "4589")).toBeNull();
  });
});

describe("formatItemsSummary", () => {
  it("formats string[] and object[] items compactly and caps length", () => {
    expect(formatItemsSummary([])).toBeNull();
    expect(formatItemsSummary(null)).toBeNull();

    expect(
      formatItemsSummary(["2x Paneer Tikka ([])", "1x Garlic Naan"]),
    ).toBe("2x Paneer Tikka, 1x Garlic Naan");

    expect(
      formatItemsSummary([
        { name: "Masala Chai", quantity: 2 },
        { name: "Samosa", qty: 3 },
        { name: "Dosa" },
        { name: "Idli", quantity: 1 },
        { name: "Vada", quantity: 2 },
      ]),
    ).toBe("2x Masala Chai, 3x Samosa, 1x Dosa, 1x Idli (+1 more)");

    const capped = formatItemsSummary(
      ["1x Very Long Signature Royal Maharaja Thali Platter", "2x Another Extra Long Dish Name"],
      40,
    );
    expect(capped).toBeTruthy();
    expect(capped!.length).toBeLessThanOrEqual(40);
    expect(capped!.endsWith("...")).toBe(true);
  });
});
