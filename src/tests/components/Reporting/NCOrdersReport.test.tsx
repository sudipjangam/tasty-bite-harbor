import { describe, it, expect, vi, beforeEach } from "vitest";
import { screen, waitFor, fireEvent } from "@testing-library/react";
import { renderWithProviders } from "../../utils/test-utils";
import { NCOrdersReport } from "@/components/Reporting/NCOrdersReport";

const mockNcOrders = [
  {
    id: "de753062-55d5-442e-8278-e92f2911e1da",
    created_at: new Date().toISOString(),
    total: 0,
    discount_amount: 340,
    original_subtotal: 340,
    nc_reason: "owner_complimentary",
    discount_notes: "VIP guest treat",
    customer_name: "Mama",
    items: ["1x Mushroom Onion Truffle @340"],
    kitchen_items: null,
    attendant: "mukund yewale",
  },
  {
    id: "ord-2",
    created_at: new Date().toISOString(),
    total: 0,
    discount_amount: 710,
    original_subtotal: 710,
    nc_reason: "other",
    discount_notes: null,
    customer_name: "GranthikNc",
    items: ["2x Cold Coffee @150", "1x Veg Sandwich @410"],
    kitchen_items: null,
    attendant: "Rohan Jadhav",
  },
];

vi.mock("@/hooks/useRestaurantId", () => ({
  useRestaurantId: () => ({ restaurantId: "rest-1", isLoading: false }),
}));

vi.mock("@/contexts/CurrencyContext", () => ({
  useCurrencyContext: () => ({
    symbol: "₹",
    currencyCode: "INR",
    formatCurrency: (n: number) => `₹${n.toLocaleString("en-IN")}`,
  }),
  CurrencyProvider: ({ children }: { children: React.ReactNode }) => children,
}));

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    from: vi.fn((table: string) => {
      if (table === "kitchen_orders") {
        return {
          select: vi.fn().mockReturnThis(),
          in: vi.fn().mockResolvedValue({ data: [], error: null }),
        };
      }
      const chain: any = {
        _isRevenue: false,
        select: vi.fn((cols: string) => {
          chain._isRevenue = !cols.includes("nc_reason");
          return chain;
        }),
        eq: vi.fn().mockReturnThis(),
        neq: vi.fn().mockReturnThis(),
        or: vi.fn().mockReturnThis(),
        gte: vi.fn().mockReturnThis(),
        lte: vi.fn().mockReturnThis(),
        order: vi.fn().mockReturnThis(),
        then: vi.fn((resolve: any) =>
          resolve({
            data: chain._isRevenue ? [{ total: 10000 }] : mockNcOrders,
            error: null,
          }),
        ),
      };
      return chain;
    }),
  },
}));

describe("Reporting NCOrdersReport UI/UX & Popup", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("renders light-first lookup list, supports item search, and shows readable NC Order Details popup", async () => {
    renderWithProviders(<NCOrdersReport />);

    await waitFor(() => {
      expect(screen.getByText("Mama")).toBeInTheDocument();
    });

    expect(screen.getByText("GranthikNc")).toBeInTheDocument();

    // Search by item name finds matching order
    const searchInput = screen.getByPlaceholderText(
      /Search customer, item, staff, reason/i,
    );
    fireEvent.change(searchInput, { target: { value: "Mushroom" } });

    expect(screen.getByText("Mama")).toBeInTheDocument();
    expect(screen.queryByText("GranthikNc")).not.toBeInTheDocument();

    // Clicking order opens light-theme readable detail popup
    fireEvent.click(screen.getByText("Mama"));

    await waitFor(() => {
      expect(screen.getByText("NC Order Details")).toBeInTheDocument();
    });

    expect(screen.getByText("Mushroom Onion Truffle")).toBeInTheDocument();
    expect(screen.getByText("Notes:")).toBeInTheDocument();
    expect(screen.getByText(/VIP guest treat/)).toBeInTheDocument();
    expect(
      screen.getByText("ID: de753062-55d5-442e-8278-e92f2911e1da"),
    ).toBeInTheDocument();

    // Dialog uses light-first bg-white class instead of dark hardcoded inline background
    const dialog = screen.getByRole("dialog");
    expect(dialog.className).toContain("bg-white");
    expect(dialog.style.background).toBe("");
  });
});
