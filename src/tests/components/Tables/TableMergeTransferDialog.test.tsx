import { describe, it, expect, vi, beforeEach } from "vitest";
import { screen, fireEvent, waitFor } from "@testing-library/react";
import { renderWithProviders } from "../../utils/test-utils";
import {
  TableMergeTransferDialog,
  type ShiftableTable,
} from "@/components/Tables/TableMergeTransferDialog";

vi.mock("@/services/thermalPrinterService", () => ({
  thermalPrinterService: {
    isConnected: () => false,
  },
}));

const tables: ShiftableTable[] = [
  {
    id: "t1",
    name: "Table 1",
    capacity: 2,
    status: "occupied",
    activeOrderItems: 2,
    activeOrderTotal: 450,
  },
  {
    id: "t2",
    name: "Table 2",
    capacity: 4,
    status: "available",
  },
  {
    id: "t3",
    name: "Table 3",
    capacity: 4,
    status: "reserved",
  },
  {
    id: "t4",
    name: "Table 4",
    capacity: 6,
    status: "occupied",
    activeOrderItems: 3,
    activeOrderTotal: 900,
  },
];

describe("TableMergeTransferDialog", () => {
  const onTransfer = vi.fn().mockResolvedValue(undefined);
  const onClose = vi.fn();

  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("shifts to a free table with reason, dirty flag, and print slip option", async () => {
    renderWithProviders(
      <TableMergeTransferDialog
        isOpen={true}
        onClose={onClose}
        sourceTable={tables[0]}
        availableTables={tables}
        onTransfer={onTransfer}
      />,
    );

    // Free tables visible on Shift tab, occupied Table 4 not listed
    expect(screen.getByText("Table 2")).toBeInTheDocument();
    expect(screen.getByText("Table 3")).toBeInTheDocument();
    expect(screen.queryByText("Table 4")).not.toBeInTheDocument();

    fireEvent.click(screen.getByText("Table 2"));
    fireEvent.click(screen.getByText("AC / Fan"));
    fireEvent.click(screen.getByText(/Mark Table 1 as Needs Cleaning/i));
    fireEvent.click(screen.getByText(/Print Kitchen \/ Runner Shift Slip/i));
    fireEvent.click(screen.getByRole("button", { name: /Confirm Shift/i }));

    await waitFor(() => {
      expect(onTransfer).toHaveBeenCalledWith({
        fromTable: tables[0],
        toTable: tables[1],
        mode: "shift",
        vacatedStatus: "dirty",
        reason: "AC / Fan",
        printSlip: true,
      });
    });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("lists occupied tables on Merge and Swap tabs with combined bill preview", async () => {
    renderWithProviders(
      <TableMergeTransferDialog
        isOpen={true}
        onClose={onClose}
        sourceTable={tables[0]}
        availableTables={tables}
        onTransfer={onTransfer}
      />,
    );

    const mergeTab = screen.getByRole("tab", { name: /Merge/i });
    fireEvent.mouseDown(mergeTab, { button: 0 });
    fireEvent.click(mergeTab);
    expect(await screen.findByText("Table 4")).toBeInTheDocument();

    fireEvent.click(screen.getByText("Table 4"));
    expect(screen.getByText(/Combined bill estimate: ₹1350/i)).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: /Confirm Merge/i }));

    await waitFor(() => {
      expect(onTransfer).toHaveBeenCalledWith(
        expect.objectContaining({
          fromTable: tables[0],
          toTable: tables[3],
          mode: "merge",
        }),
      );
    });
  });
});
