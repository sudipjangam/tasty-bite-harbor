import { describe, it, expect } from "vitest";
import { buildMenuItemsReportData } from "@/hooks/useReportsData";

describe("buildMenuItemsReportData", () => {
  const menuItems = [
    {
      name: "Cold Coffee",
      price: 150,
      category: "Beverages",
      is_available: true,
      is_veg: true,
    },
    {
      name: "Chai",
      price: 20,
      category: "Beverages",
      is_available: true,
      is_veg: true,
    },
  ];

  it("includes custom order items in tableData and chartData without merging into short catalog names", () => {
    const orders = [
      {
        order_type: "takeaway",
        total: 670,
        items: [
          "1x Cold Coffee (Less Ice) @150",
          "2x Special Masala Chai @60",
          "1x Chef Special Platter () @400",
        ],
      },
      {
        order_type: null,
        total: 120,
        items: ["2x special masala chai @60"],
      },
      {
        order_type: "non-chargeable",
        total: 0,
        items: ["5x Free Tasting Item @100"],
      },
    ];

    const report = buildMenuItemsReportData(menuItems, orders);

    const platterRow = report.tableData.find(
      (r) => r["Item Name"] === "Chef Special Platter",
    );
    expect(platterRow).toBeDefined();
    expect(platterRow?.Category).toBe("Custom Item");
    expect(platterRow?.["Qty Sold"]).toBe(1);
    expect(platterRow?.["Rate (₹)"]).toBe("₹400");
    expect(platterRow?.["Revenue (₹)"]).toBe("₹400.00");

    // Must not falsely match catalog item "Chai"
    const customChaiRow = report.tableData.find(
      (r) => r["Item Name"] === "Special Masala Chai",
    );
    expect(customChaiRow).toBeDefined();
    expect(customChaiRow?.Category).toBe("Custom Item");
    expect(customChaiRow?.["Qty Sold"]).toBe(4);
    expect(customChaiRow?.["Revenue (₹)"]).toBe("₹240.00");

    const catalogChaiRow = report.tableData.find((r) => r["Item Name"] === "Chai");
    expect(catalogChaiRow?.["Qty Sold"]).toBe(0);

    // Catalog item with parenthetical notes still matches catalog entry
    const coldCoffeeRow = report.tableData.find(
      (r) => r["Item Name"] === "Cold Coffee",
    );
    expect(coldCoffeeRow?.["Qty Sold"]).toBe(1);
    expect(coldCoffeeRow?.["Revenue (₹)"]).toBe("₹150.00");

    // Non-chargeable order items remain excluded
    expect(
      report.tableData.find((r) => r["Item Name"] === "Free Tasting Item"),
    ).toBeUndefined();

    // Grand total row stays at bottom and matches summary
    const grandTotalRow = report.tableData[report.tableData.length - 1];
    expect(grandTotalRow["Item Name"]).toBe("━━ GRAND TOTAL ━━");
    expect(grandTotalRow["Qty Sold"]).toBe(6);
    expect(grandTotalRow["Revenue (₹)"]).toBe("₹790.00");
    expect(grandTotalRow["Variance (₹)"]).toBe("₹0.00");

    // Chart data must exclude GRAND TOTAL row and include custom items
    expect(
      report.chartData?.some((c) => c.name === "━━ GRAND TOTAL ━━"),
    ).toBe(false);
    expect(
      report.chartData?.some((c) => String(c.name).includes("Special Masala")),
    ).toBe(true);
  });

  it("handles JSON custom item objects marked with isCustom even if catalog has similar name", () => {
    const orders = [
      {
        order_type: "dine-in",
        total: 250,
        items: [
          JSON.stringify({
            name: "Cold Coffee",
            quantity: 1,
            price: 250,
            isCustom: true,
          }),
        ],
      },
    ];

    const report = buildMenuItemsReportData(menuItems, orders);
    const rows = report.tableData.filter((r) => r["Item Name"] === "Cold Coffee");
    // Catalog Cold Coffee has 0 sold; Custom Cold Coffee appears with 1 sold at ₹250
    expect(rows).toHaveLength(2);
    const customRow = rows.find((r) => r.Category === "Custom Item");
    expect(customRow?.["Qty Sold"]).toBe(1);
    expect(customRow?.["Revenue (₹)"]).toBe("₹250.00");
  });
});
