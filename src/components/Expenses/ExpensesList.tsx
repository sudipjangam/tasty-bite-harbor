import React, { useState, useMemo } from "react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { format, subDays, parseISO } from "date-fns";
import {
  Plus,
  Search,
  Filter,
  Trash2,
  Pencil,
  Calendar,
  MoreVertical,
  AlertCircle,
  ShoppingCart,
  Users as UsersIcon,
  Repeat,
  Copy,
  Download,
  ArrowUpDown,
  Paperclip,
} from "lucide-react";
import ExpenseForm from "./ExpenseForm";
import InventoryExpenseDialog from "./InventoryExpenseDialog";
import StaffSalaryExpenseDialog from "./StaffSalaryExpenseDialog";
import { useToast } from "@/hooks/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { usePlanType, isExpenseCategoryVisible } from "@/hooks/usePlanType";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import {
  computeDueRecurringTemplates,
  normalizeExpenseCategory,
  normalizePaymentMethod,
  PAYMENT_METHOD_LABELS,
} from "@/hooks/useExpenseData";

export interface ExpenseRecord {
  id: string;
  category: string;
  subcategory: string | null;
  amount: number;
  description: string | null;
  expense_date: string;
  payment_method: string;
  vendor_name: string | null;
  is_recurring: boolean;
  recurring_frequency: string | null;
  status: string;
  receipt_url?: string | null;
  created_at: string;
}

function escapeCsvCell(value: unknown): string {
  let s = String(value ?? "").replace(/\r?\n/g, " ");
  if (s && /^[=+\-@\t]/.test(s)) s = `'${s}`;
  if (/[",\n]/.test(s)) return `"${s.replace(/"/g, '""')}"`;
  return s;
}

const ExpensesList = () => {
  const [isFormOpen, setIsFormOpen] = useState(false);
  const [searchTerm, setSearchTerm] = useState("");
  const [categoryFilter, setCategoryFilter] = useState("all");
  const [dateRange, setDateRange] = useState("30");
  const [sortBy, setSortBy] = useState<"newest" | "highest" | "lowest">("newest");
  const [editingExpense, setEditingExpense] = useState<ExpenseRecord | null>(null);
  const [prefillExpense, setPrefillExpense] = useState<Partial<ExpenseRecord> | null>(null);
  const [deleteExpenseId, setDeleteExpenseId] = useState<string | null>(null);
  const [showInventoryImport, setShowInventoryImport] = useState(false);
  const [showSalaryImport, setShowSalaryImport] = useState(false);
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { businessCategory } = usePlanType();

  const {
    data: expenses = [],
    isLoading,
    refetch,
  } = useQuery({
    queryKey: ["expenses", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("expenses")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("expense_date", { ascending: false });
      if (error) throw error;
      return (data || []) as ExpenseRecord[];
    },
    enabled: !!restaurantId,
  });

  const invalidateExpenseQueries = () => {
    queryClient.invalidateQueries({ queryKey: ["expenses", restaurantId] });
    queryClient.invalidateQueries({ queryKey: ["expense-data", restaurantId] });
    queryClient.invalidateQueries({ queryKey: ["recent-expenses-overview", restaurantId] });
    queryClient.invalidateQueries({ queryKey: ["expenses-due-count", restaurantId] });
    queryClient.invalidateQueries({ queryKey: ["expense-monthly-analytics", restaurantId] });
    queryClient.invalidateQueries({ queryKey: ["expense-category-comparison", restaurantId] });
  };

  const deleteExpense = useMutation({
    mutationFn: async (id: string) => {
      const { error } = await supabase.from("expenses").delete().eq("id", id);
      if (error) throw error;
    },
    onSuccess: () => {
      invalidateExpenseQueries();
      toast({
        title: "Expense Deleted",
        description: "The expense has been removed.",
      });
    },
    onError: () => {
      toast({
        title: "Error",
        description: "Failed to delete expense.",
        variant: "destructive",
      });
    },
  });

  const filteredExpenses = useMemo(() => {
    const today = new Date();
    const minDate =
      dateRange === "all" ? null : subDays(today, Number(dateRange) || 30);
    const q = searchTerm.trim().toLowerCase();

    const list = expenses.filter((expense) => {
      const normCat = normalizeExpenseCategory(expense.category);
      const matchesSearch =
        !q ||
        expense.description?.toLowerCase().includes(q) ||
        expense.vendor_name?.toLowerCase().includes(q) ||
        expense.subcategory?.toLowerCase().includes(q) ||
        normCat.includes(q);
      const matchesCategory =
        categoryFilter === "all" || normCat === categoryFilter;
      const expenseDate = parseISO(expense.expense_date);
      const matchesDate = !minDate || expenseDate >= minDate;
      return matchesSearch && matchesCategory && matchesDate;
    });

    list.sort((a, b) => {
      if (sortBy === "highest") return (Number(b.amount) || 0) - (Number(a.amount) || 0);
      if (sortBy === "lowest") return (Number(a.amount) || 0) - (Number(b.amount) || 0);
      return new Date(b.expense_date).getTime() - new Date(a.expense_date).getTime();
    });
    return list;
  }, [expenses, searchTerm, categoryFilter, dateRange, sortBy]);

  const dueRecurring = useMemo(
    () => computeDueRecurringTemplates(expenses),
    [expenses],
  );

  const pastVendors = useMemo(() => {
    const set = new Set<string>();
    for (const e of expenses) {
      const v = String(e.vendor_name || "").trim();
      if (v) set.add(v);
    }
    return Array.from(set).sort();
  }, [expenses]);

  const totalAmount = filteredExpenses.reduce(
    (sum, expense) => sum + (Number(expense.amount) || 0),
    0,
  );

  const getCategoryColor = (category: string) => {
    const norm = normalizeExpenseCategory(category);
    const colors: Record<string, string> = {
      groceries: "bg-emerald-500/15 text-emerald-700 dark:text-emerald-300",
      ingredients: "bg-teal-500/15 text-teal-700 dark:text-teal-300",
      staff_salary: "bg-blue-500/15 text-[#1e3a8a] dark:text-blue-300",
      utilities: "bg-amber-500/15 text-amber-700 dark:text-amber-300",
      rent: "bg-rose-500/15 text-rose-700 dark:text-rose-300",
      equipment: "bg-purple-500/15 text-purple-700 dark:text-purple-300",
      marketing: "bg-orange-500/15 text-[#ea580c] dark:text-orange-300",
      maintenance: "bg-slate-500/15 text-slate-700 dark:text-slate-300",
      transport: "bg-sky-500/15 text-sky-700 dark:text-sky-300",
      packaging: "bg-violet-500/15 text-violet-700 dark:text-violet-300",
      other: "bg-slate-500/15 text-slate-700 dark:text-slate-300",
    };
    return colors[norm] || colors.other;
  };

  const getCategoryLabel = (category: string) => {
    const norm = normalizeExpenseCategory(category);
    const labels: Record<string, string> = {
      groceries: "Groceries",
      ingredients: "Ingredients",
      staff_salary: "Staff Salaries",
      utilities: "Utilities",
      rent: "Rent",
      equipment: "Equipment",
      marketing: "Marketing",
      maintenance: "Maintenance",
      transport: "Transport",
      packaging: "Packaging",
      other: "Other",
    };
    return (
      labels[norm] ||
      norm.replace(/_/g, " ").replace(/\b\w/g, (c) => c.toUpperCase())
    );
  };

  const handleEdit = (expense: ExpenseRecord) => {
    setPrefillExpense(null);
    setEditingExpense(expense);
    setIsFormOpen(true);
  };

  const handleDuplicateOrLog = (expense: ExpenseRecord) => {
    setEditingExpense(null);
    setPrefillExpense({
      category: normalizeExpenseCategory(expense.category),
      subcategory: expense.subcategory,
      amount: expense.amount,
      description: expense.description,
      payment_method: normalizePaymentMethod(expense.payment_method),
      vendor_name: expense.vendor_name,
      is_recurring: expense.is_recurring,
      recurring_frequency: expense.recurring_frequency,
      status: "paid",
    });
    setIsFormOpen(true);
  };

  const handleCopyCsv = async () => {
    const header =
      "Date,Category,Subcategory,Vendor,Payment Method,Status,Recurring,Amount,Description";
    const lines = filteredExpenses.map((e) =>
      [
        escapeCsvCell(e.expense_date),
        escapeCsvCell(getCategoryLabel(e.category)),
        escapeCsvCell(e.subcategory),
        escapeCsvCell(e.vendor_name),
        escapeCsvCell(
          PAYMENT_METHOD_LABELS[normalizePaymentMethod(e.payment_method)] ||
            e.payment_method,
        ),
        escapeCsvCell(e.status || "paid"),
        escapeCsvCell(e.is_recurring ? e.recurring_frequency || "yes" : "no"),
        (Number(e.amount) || 0).toFixed(2),
        escapeCsvCell(e.description),
      ].join(","),
    );
    try {
      if (!navigator.clipboard?.writeText) throw new Error("Clipboard unavailable");
      await navigator.clipboard.writeText([header, ...lines].join("\n"));
      toast({
        title: "CSV Copied",
        description: `${filteredExpenses.length} expenses copied to clipboard.`,
      });
    } catch {
      toast({
        title: "Copy Failed",
        description: "Clipboard permission denied or unavailable.",
        variant: "destructive",
      });
    }
  };

  const confirmDelete = () => {
    if (deleteExpenseId) {
      deleteExpense.mutate(deleteExpenseId);
      setDeleteExpenseId(null);
    }
  };

  if (isLoading) {
    return (
      <div className="space-y-3">
        {[1, 2, 3].map((i) => (
          <div key={i} className="h-20 bg-slate-200 dark:bg-slate-800 rounded-xl animate-pulse" />
        ))}
      </div>
    );
  }

  return (
    <div className="space-y-4">
      {/* Header & Action Bar */}
      <div className="flex flex-col md:flex-row gap-3 items-start md:items-center justify-between">
        <div className="flex items-center gap-2.5">
          <Badge className="bg-gradient-to-r from-[#0f2547] to-[#1e3a8a] text-white text-sm sm:text-base px-3.5 py-1.5 rounded-xl font-extrabold tabular-nums">
            {currencySymbol}{totalAmount.toLocaleString("en-IN")}
          </Badge>
          <span className="text-xs sm:text-sm text-slate-600 dark:text-slate-400 font-medium">
            {filteredExpenses.length} expenses
          </span>
        </div>
        <div className="flex flex-wrap gap-2 w-full md:w-auto">
          <Button
            onClick={() => {
              setEditingExpense(null);
              setPrefillExpense(null);
              setIsFormOpen(true);
            }}
            className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold rounded-xl text-xs sm:text-sm flex-1 sm:flex-none"
          >
            <Plus className="h-4 w-4 mr-1.5" />
            Add Expense
          </Button>
          <Button
            onClick={() => setShowInventoryImport(true)}
            variant="outline"
            className="border-emerald-300 dark:border-emerald-700 text-emerald-700 dark:text-emerald-400 rounded-xl text-xs sm:text-sm flex-1 sm:flex-none"
          >
            <ShoppingCart className="h-3.5 w-3.5 mr-1.5" />
            Inventory
          </Button>
          <Button
            onClick={() => setShowSalaryImport(true)}
            variant="outline"
            className="border-blue-300 dark:border-blue-700 text-[#1e3a8a] dark:text-blue-400 rounded-xl text-xs sm:text-sm flex-1 sm:flex-none"
          >
            <UsersIcon className="h-3.5 w-3.5 mr-1.5" />
            Salaries
          </Button>
          <Button
            type="button"
            variant="outline"
            onClick={handleCopyCsv}
            className="rounded-xl text-xs sm:text-sm"
            title="Copy filtered expenses as CSV"
          >
            <Download className="h-3.5 w-3.5 mr-1" />
            CSV
          </Button>
        </div>
      </div>

      {/* Filters Row */}
      <div className="flex flex-col sm:flex-row gap-2">
        <div className="relative flex-1">
          <Search className="absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
          <Input
            placeholder="Search vendor, category, notes..."
            value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)}
            className="pl-9 rounded-xl text-sm"
          />
        </div>
        <div className="flex gap-2">
          <Select value={dateRange} onValueChange={setDateRange}>
            <SelectTrigger className="w-full sm:w-32 rounded-xl text-xs sm:text-sm">
              <Calendar className="h-3.5 w-3.5 mr-1 text-slate-400 shrink-0" />
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="7">Last 7d</SelectItem>
              <SelectItem value="30">Last 30d</SelectItem>
              <SelectItem value="90">Last 90d</SelectItem>
              <SelectItem value="365">Last year</SelectItem>
              <SelectItem value="all">All time</SelectItem>
            </SelectContent>
          </Select>
          <Select value={categoryFilter} onValueChange={setCategoryFilter}>
            <SelectTrigger className="w-full sm:w-36 rounded-xl text-xs sm:text-sm">
              <Filter className="h-3.5 w-3.5 mr-1 text-slate-400 shrink-0" />
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Categories</SelectItem>
              {isExpenseCategoryVisible("groceries", businessCategory) && (
                <SelectItem value="groceries">Groceries</SelectItem>
              )}
              {isExpenseCategoryVisible("staff_salary", businessCategory) && (
                <SelectItem value="staff_salary">Staff Salaries</SelectItem>
              )}
              {isExpenseCategoryVisible("utilities", businessCategory) && (
                <SelectItem value="utilities">Utilities</SelectItem>
              )}
              {isExpenseCategoryVisible("rent", businessCategory) && (
                <SelectItem value="rent">Rent</SelectItem>
              )}
              {isExpenseCategoryVisible("equipment", businessCategory) && (
                <SelectItem value="equipment">Equipment</SelectItem>
              )}
              {isExpenseCategoryVisible("marketing", businessCategory) && (
                <SelectItem value="marketing">Marketing</SelectItem>
              )}
              {isExpenseCategoryVisible("maintenance", businessCategory) && (
                <SelectItem value="maintenance">Maintenance</SelectItem>
              )}
              {isExpenseCategoryVisible("transport", businessCategory) && (
                <SelectItem value="transport">Transport &amp; Fuel</SelectItem>
              )}
              <SelectItem value="packaging">Packaging</SelectItem>
              <SelectItem value="other">Other</SelectItem>
            </SelectContent>
          </Select>
          <Select value={sortBy} onValueChange={(v) => setSortBy(v as any)}>
            <SelectTrigger className="w-[100px] rounded-xl text-xs sm:text-sm">
              <ArrowUpDown className="h-3.5 w-3.5 mr-1 text-slate-400 shrink-0" />
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="newest">Newest</SelectItem>
              <SelectItem value="highest">Highest</SelectItem>
              <SelectItem value="lowest">Lowest</SelectItem>
            </SelectContent>
          </Select>
        </div>
      </div>

      {/* Recurring Reminder — 1-tap pre-fills exact template */}
      {dueRecurring.length > 0 && (
        <div className="bg-amber-50 dark:bg-amber-950/25 rounded-xl border border-amber-200 dark:border-amber-800/40 p-3">
          <div className="flex items-center gap-2 mb-2">
            <Repeat className="h-4 w-4 text-amber-600 shrink-0" />
            <span className="text-xs sm:text-sm font-bold text-amber-900 dark:text-amber-200 truncate">
              Recurring Expenses Reminder
            </span>
            <Badge className="bg-[#ea580c] text-white text-[10px] whitespace-nowrap shrink-0">
              {dueRecurring.length} due
            </Badge>
          </div>
          <div className="flex flex-wrap gap-2">
            {dueRecurring.slice(0, 6).map((e) => (
              <button
                key={e.id}
                type="button"
                onClick={() => handleDuplicateOrLog(e)}
                className="text-xs px-3 py-1.5 bg-white dark:bg-slate-900 rounded-lg border border-amber-300 dark:border-amber-700 hover:border-[#ea580c] transition-colors text-slate-800 dark:text-slate-200"
              >
                {getCategoryLabel(e.category)}
                {e.vendor_name ? ` • ${e.vendor_name}` : ""} —{" "}
                <strong>{currencySymbol}{Number(e.amount).toLocaleString("en-IN")}</strong>{" "}
                <span className="text-[#ea580c] font-semibold">
                  ({e.recurring_frequency || "monthly"}) · Log →
                </span>
              </button>
            ))}
          </div>
        </div>
      )}

      {/* Expenses List */}
      <div className="space-y-2.5">
        {filteredExpenses.length === 0 ? (
          <div className="text-center py-12 bg-slate-50 dark:bg-slate-800/40 rounded-2xl border border-slate-200 dark:border-slate-700">
            <div className="p-3 bg-[#1e3a8a] rounded-2xl inline-block mb-3">
              <AlertCircle className="h-7 w-7 text-white" />
            </div>
            <p className="text-slate-700 dark:text-slate-200 font-bold text-sm">
              No expenses found
            </p>
            <p className="text-xs text-slate-500 mt-1">
              Click &quot;Add Expense&quot; or adjust your filters.
            </p>
          </div>
        ) : (
          filteredExpenses.map((expense) => {
            const methodLabel =
              PAYMENT_METHOD_LABELS[normalizePaymentMethod(expense.payment_method)] ||
              expense.payment_method;
            const status = String(expense.status || "paid").toLowerCase();
            return (
              <div
                key={expense.id}
                className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-xl p-3 sm:p-4 hover:border-[#1e3a8a]/40 transition-colors"
              >
                <div className="flex items-start justify-between gap-2.5">
                  <div className="flex-1 min-w-0">
                    <div className="flex items-center gap-1.5 mb-1 flex-wrap">
                      <span className={`px-2 py-0.5 rounded-md text-[10.5px] font-bold ${getCategoryColor(expense.category)}`}>
                        {getCategoryLabel(expense.category)}
                      </span>
                      {expense.is_recurring && (
                        <span className="px-1.5 py-0.5 rounded bg-blue-500/15 text-[#1e3a8a] dark:text-blue-300 text-[10px] font-bold">
                          Recurring
                        </span>
                      )}
                      {expense.receipt_url && (
                        <a
                          href={expense.receipt_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 text-[10px] font-bold hover:underline"
                        >
                          <Paperclip className="h-2.5 w-2.5" />
                          Receipt
                        </a>
                      )}
                      {(status === "pending" || status === "overdue") && (
                        <span
                          className={`px-1.5 py-0.5 rounded text-[10px] font-bold capitalize ${
                            status === "overdue"
                              ? "bg-rose-500/15 text-rose-700 dark:text-rose-300"
                              : "bg-amber-500/15 text-amber-700 dark:text-amber-300"
                          }`}
                        >
                          {status}
                        </span>
                      )}
                    </div>
                    <p className="text-sm font-bold text-slate-900 dark:text-white truncate">
                      {expense.vendor_name || expense.subcategory || getCategoryLabel(expense.category)}
                    </p>
                    <p className="text-[11px] text-slate-500 dark:text-slate-400 truncate mt-0.5">
                      {format(parseISO(expense.expense_date), "dd MMM yyyy")} · {methodLabel}
                      {expense.vendor_name && expense.subcategory ? ` · ${expense.subcategory}` : ""}
                    </p>
                    {expense.description && (
                      <p className="text-xs text-slate-600 dark:text-slate-300 mt-1 line-clamp-2">
                        {expense.description}
                      </p>
                    )}
                  </div>
                  <div className="flex items-center gap-1 sm:gap-2 shrink-0">
                    <div className="text-base sm:text-lg font-extrabold tabular-nums text-rose-600 dark:text-rose-400">
                      {currencySymbol}{Number(expense.amount).toLocaleString("en-IN")}
                    </div>
                    <DropdownMenu>
                      <DropdownMenuTrigger asChild>
                        <Button variant="ghost" size="icon" className="h-8 w-8">
                          <MoreVertical className="h-4 w-4" />
                        </Button>
                      </DropdownMenuTrigger>
                      <DropdownMenuContent align="end">
                        <DropdownMenuItem onClick={() => handleEdit(expense)}>
                          <Pencil className="h-4 w-4 mr-2" />
                          Edit
                        </DropdownMenuItem>
                        <DropdownMenuItem onClick={() => handleDuplicateOrLog(expense)}>
                          <Copy className="h-4 w-4 mr-2" />
                          Duplicate
                        </DropdownMenuItem>
                        <DropdownMenuItem
                          onClick={() => setDeleteExpenseId(expense.id)}
                          className="text-rose-600 dark:text-rose-400"
                        >
                          <Trash2 className="h-4 w-4 mr-2" />
                          Delete
                        </DropdownMenuItem>
                      </DropdownMenuContent>
                    </DropdownMenu>
                  </div>
                </div>
              </div>
            );
          })
        )}
      </div>

      <ExpenseForm
        isOpen={isFormOpen}
        onClose={() => {
          setIsFormOpen(false);
          setEditingExpense(null);
          setPrefillExpense(null);
        }}
        onSuccess={() => {
          refetch();
          invalidateExpenseQueries();
        }}
        editExpense={editingExpense}
        prefillExpense={prefillExpense}
        vendorSuggestions={pastVendors}
      />

      <InventoryExpenseDialog
        isOpen={showInventoryImport}
        onClose={() => setShowInventoryImport(false)}
        onSuccess={() => {
          refetch();
          invalidateExpenseQueries();
        }}
      />

      <StaffSalaryExpenseDialog
        isOpen={showSalaryImport}
        onClose={() => setShowSalaryImport(false)}
        onSuccess={() => {
          refetch();
          invalidateExpenseQueries();
        }}
      />

      <AlertDialog
        open={!!deleteExpenseId}
        onOpenChange={() => setDeleteExpenseId(null)}
      >
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Delete Expense?</AlertDialogTitle>
            <AlertDialogDescription>
              This action cannot be undone.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancel</AlertDialogCancel>
            <AlertDialogAction
              onClick={confirmDelete}
              className="bg-rose-600 hover:bg-rose-700"
            >
              Delete
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
};

export default ExpensesList;
