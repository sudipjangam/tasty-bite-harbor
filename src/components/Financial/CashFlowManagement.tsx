import React, { useState } from "react";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Badge } from "@/components/ui/badge";
import { useFinancialData } from "@/hooks/useFinancialData";
import {
  TrendingUp,
  TrendingDown,
  DollarSign,
  Clock,
  AlertTriangle,
  RotateCcw,
} from "lucide-react";
import { format } from "date-fns";
import { useToast } from "@/hooks/use-toast";
import { CurrencyDisplay } from "@/components/ui/currency-display";

export const CashFlowManagement = () => {
  const { data: financialData, isLoading, isError, error: financialError, refetch } = useFinancialData();
  const { toast } = useToast();

  const formatCurrency = (amount: number) => {
    return new Intl.NumberFormat("en-IN", {
      style: "currency",
      currency: "INR",
    }).format(amount);
  };

  const handleGenerateCashFlowReport = async () => {
    try {
      toast({
        title: "Generating Cash Flow Report",
        description: "Your report is being prepared...",
      });

      if (!financialData?.restaurantId) {
        toast({
          title: "Error",
          description: "Restaurant information not found",
          variant: "destructive",
        });
        return;
      }

      // Generate CSV content
      const csvContent = [
        ["Date", "Type", "Description", "Amount", "Status"],
        ...overdueInvoices.map((invoice) => [
          format(new Date(invoice.due_date), "yyyy-MM-dd"),
          "Receivable (Overdue)",
          `Invoice ${invoice.invoice_number} - ${invoice.customer_name}`,
          (invoice.total_amount - invoice.paid_amount).toString(),
          invoice.status,
        ]),
        ...financialData.invoices
          .filter(
            (invoice) =>
              invoice.status !== "paid" &&
              invoice.status !== "cancelled" &&
              !overdueInvoices.find((o) => o.id === invoice.id),
          )
          .map((invoice) => [
            format(new Date(invoice.due_date), "yyyy-MM-dd"),
            "Receivable",
            `Invoice ${invoice.invoice_number} - ${invoice.customer_name}`,
            (invoice.total_amount - invoice.paid_amount).toString(),
            invoice.status,
          ]),
        ...recentPayments.map((payment) => [
          format(new Date(payment.payment_date), "yyyy-MM-dd"),
          "Payment Received",
          `Payment ${payment.payment_number}`,
          payment.amount.toString(),
          "Completed",
        ]),
      ]
        .map((row) => row.join(","))
        .join("\n");

      // Create and download file
      const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
      const link = document.createElement("a");
      const url = URL.createObjectURL(blob);
      link.setAttribute("href", url);
      link.setAttribute(
        "download",
        `cash-flow-report-${format(new Date(), "yyyy-MM-dd")}.csv`,
      );
      link.style.visibility = "hidden";
      document.body.appendChild(link);
      link.click();
      document.body.removeChild(link);

      toast({
        title: "Report Generated",
        description: "Cash flow report has been downloaded successfully",
      });
    } catch (error) {
      toast({
        title: "Error",
        description: "Failed to generate cash flow report",
        variant: "destructive",
      });
    }
  };

  const parseCalendarDay = (value?: string | null) => {
    if (!value) return null;
    const raw = String(value);
    const d = new Date(raw.length === 10 ? `${raw}T00:00:00` : raw);
    if (Number.isNaN(d.getTime())) return null;
    d.setHours(0, 0, 0, 0);
    return d;
  };

  const getUnpaidInvoices = () => {
    if (!financialData?.invoices) return [];
    return financialData.invoices.filter(
      (invoice) =>
        invoice.status !== "paid" && invoice.status !== "cancelled",
    );
  };

  const getOverdueInvoices = () => {
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    return getUnpaidInvoices().filter((invoice) => {
      const due = parseCalendarDay(invoice.due_date);
      return due !== null && due < today;
    });
  };

  const getTotalReceivables = () => {
    if (!financialData?.invoices) return 0;
    return financialData.invoices
      .filter(
        (invoice) =>
          invoice.status !== "paid" && invoice.status !== "cancelled",
      )
      .reduce(
        (sum, invoice) => sum + (invoice.total_amount - invoice.paid_amount),
        0,
      );
  };

  const getRecentPayments = () => {
    if (!financialData?.payments) return [];
    return financialData.payments.slice(0, 5);
  };

  if (isLoading) {
    return <div>Loading cash flow data...</div>;
  }

  if (isError && !financialData) {
    return (
      <Card className="border-destructive/30 bg-destructive/5">
        <CardContent className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 py-6">
          <div className="flex items-start gap-3">
            <AlertTriangle className="h-5 w-5 text-destructive mt-0.5" />
            <div>
              <p className="font-semibold text-sm text-destructive">Failed to load cash flow data</p>
              <p className="text-xs text-muted-foreground">
                {(financialError as Error)?.message || "A network or server error occurred."}
              </p>
            </div>
          </div>
          <Button variant="outline" size="sm" onClick={() => refetch()}>
            <RotateCcw className="mr-2 h-3.5 w-3.5" />
            Retry
          </Button>
        </CardContent>
      </Card>
    );
  }

  const overdueInvoices = getOverdueInvoices();
  const totalReceivables = getTotalReceivables();
  const recentPayments = getRecentPayments();

  return (
    <div className="space-y-6">
      {isError && (
        <div className="p-4 rounded-xl bg-destructive/10 border border-destructive/20 text-destructive flex items-center justify-between gap-3">
          <div>
            <p className="font-semibold text-sm">Failed to refresh cash flow data</p>
            <p className="text-xs text-muted-foreground">
              Showing cached data. {(financialError as Error)?.message || "Please retry."}
            </p>
          </div>
          <Button variant="outline" size="sm" onClick={() => refetch()}>
            <RotateCcw className="mr-2 h-3.5 w-3.5" />
            Retry
          </Button>
        </div>
      )}
      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
        <div>
          <h2 className="text-xl md:text-2xl font-bold bg-gradient-to-r from-cyan-600 via-blue-600 to-indigo-600 bg-clip-text text-transparent">
            Cash Flow Management
          </h2>
          <p className="text-sm md:text-base text-muted-foreground">
            Monitor your cash inflows and outflows
          </p>
        </div>
        <Button
          onClick={() => handleGenerateCashFlowReport()}
          className="w-full sm:w-auto text-sm bg-gradient-to-r from-cyan-500 to-blue-600 hover:from-cyan-600 hover:to-blue-700 text-white shadow-lg hover:shadow-xl transition-all duration-300"
        >
          Generate Cash Flow Report
        </Button>
      </div>

      {/* Cash Flow Summary Cards — compact 3-col strip */}
      <div className="grid grid-cols-3 gap-2.5 sm:gap-4">
        {/* Total Receivables Card */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-blue-700 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3 pt-3 sm:px-5 sm:pt-4">
            <CardTitle className="text-xs font-semibold text-blue-700 dark:text-blue-300 truncate">
              Receivables
            </CardTitle>
            <DollarSign className="h-4 w-4 text-blue-700 dark:text-blue-400 hidden sm:block" />
          </CardHeader>
          <CardContent className="px-3 pb-3 sm:px-5 sm:pb-4">
            <div className="text-base sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
              <CurrencyDisplay amount={totalReceivables} />
            </div>
            <p className="text-[11px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {financialData?.invoices?.filter((i) => i.status !== "paid" && i.status !== "cancelled").length || 0} unpaid
            </p>
          </CardContent>
        </Card>

        {/* Overdue Amount Card */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-rose-600 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3 pt-3 sm:px-5 sm:pt-4">
            <CardTitle className="text-xs font-semibold text-rose-700 dark:text-rose-300 truncate">
              Overdue
            </CardTitle>
            <AlertTriangle className="h-4 w-4 text-rose-600 dark:text-rose-400 hidden sm:block" />
          </CardHeader>
          <CardContent className="px-3 pb-3 sm:px-5 sm:pb-4">
            <div className="text-base sm:text-2xl font-bold tabular-nums text-rose-600 dark:text-rose-400 truncate">
              <CurrencyDisplay
                amount={overdueInvoices.reduce(
                  (sum, invoice) =>
                    sum + (invoice.total_amount - invoice.paid_amount),
                  0,
                )}
              />
            </div>
            <p className="text-[11px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {overdueInvoices.length} late
            </p>
          </CardContent>
        </Card>

        {/* This Month Payments Card */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3 pt-3 sm:px-5 sm:pt-4">
            <CardTitle className="text-xs font-semibold text-emerald-700 dark:text-emerald-300 truncate">
              Collected
            </CardTitle>
            <TrendingUp className="h-4 w-4 text-emerald-600 dark:text-emerald-400 hidden sm:block" />
          </CardHeader>
          <CardContent className="px-3 pb-3 sm:px-5 sm:pb-4">
            <div className="text-base sm:text-2xl font-bold tabular-nums text-emerald-700 dark:text-emerald-400 truncate">
              <CurrencyDisplay
                amount={recentPayments.reduce(
                  (sum, payment) => sum + payment.amount,
                  0,
                )}
              />
            </div>
            <p className="text-[11px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {recentPayments.length} received
            </p>
          </CardContent>
        </Card>
      </div>

      <Tabs defaultValue="receivables" className="w-full">
        <TabsList className="grid grid-cols-3 w-full gap-1 bg-slate-100 dark:bg-slate-800 rounded-xl p-1 h-auto">
          <TabsTrigger
            value="receivables"
            className="text-xs sm:text-sm py-2 rounded-lg truncate data-[state=active]:bg-white dark:data-[state=active]:bg-slate-900 data-[state=active]:text-blue-700 dark:data-[state=active]:text-blue-300 data-[state=active]:shadow-sm"
          >
            Receivables
          </TabsTrigger>
          <TabsTrigger
            value="payments"
            className="text-xs sm:text-sm py-2 rounded-lg truncate data-[state=active]:bg-white dark:data-[state=active]:bg-slate-900 data-[state=active]:text-emerald-700 dark:data-[state=active]:text-emerald-300 data-[state=active]:shadow-sm"
          >
            Payments
          </TabsTrigger>
          <TabsTrigger
            value="forecast"
            className="text-xs sm:text-sm py-2 rounded-lg truncate data-[state=active]:bg-white dark:data-[state=active]:bg-slate-900 data-[state=active]:text-orange-600 dark:data-[state=active]:text-orange-300 data-[state=active]:shadow-sm"
          >
            Forecast
          </TabsTrigger>
        </TabsList>

        <TabsContent value="receivables" className="mt-6">
          <Card>
            <CardHeader>
              <CardTitle>Outstanding Receivables</CardTitle>
              <CardDescription>
                Invoices pending payment and overdue amounts
              </CardDescription>
            </CardHeader>
            <CardContent>
              <div className="space-y-4">
                {financialData?.invoices
                  ?.filter(
                    (invoice) =>
                      invoice.status !== "paid" &&
                      invoice.status !== "cancelled",
                  )
                  .map((invoice) => {
                    const isOverdue = new Date(invoice.due_date) < new Date();
                    const remainingAmount =
                      invoice.total_amount - invoice.paid_amount;

                    return (
                      <div
                        key={invoice.id}
                        className="flex items-center justify-between p-4 border rounded-lg"
                      >
                        <div className="flex-1">
                          <div className="flex items-center gap-2">
                            <span className="font-medium">
                              {invoice.invoice_number}
                            </span>
                            <Badge
                              variant={isOverdue ? "destructive" : "secondary"}
                            >
                              {isOverdue ? "Overdue" : invoice.status}
                            </Badge>
                          </div>
                          <p className="text-sm text-muted-foreground">
                            {invoice.customer_name} • Due:{" "}
                            {format(new Date(invoice.due_date), "MMM dd, yyyy")}
                          </p>
                        </div>
                        <div className="text-right">
                          <div className="font-semibold">
                            {formatCurrency(remainingAmount)}
                          </div>
                          {invoice.paid_amount > 0 && (
                            <div className="text-xs text-muted-foreground">
                              Paid: {formatCurrency(invoice.paid_amount)}
                            </div>
                          )}
                        </div>
                      </div>
                    );
                  })}

                {(!financialData?.invoices ||
                  financialData.invoices.length === 0) && (
                  <div className="text-center py-8 text-muted-foreground">
                    No outstanding receivables
                  </div>
                )}
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="payments" className="mt-6">
          <Card>
            <CardHeader>
              <CardTitle>Recent Payments</CardTitle>
              <CardDescription>
                Latest payments received from customers
              </CardDescription>
            </CardHeader>
            <CardContent>
              <div className="space-y-4">
                {recentPayments.map((payment) => (
                  <div
                    key={payment.id}
                    className="flex items-center justify-between p-4 border rounded-lg"
                  >
                    <div className="flex-1">
                      <div className="flex items-center gap-2">
                        <span className="font-medium">
                          {payment.payment_number}
                        </span>
                        <Badge variant="outline">
                          {payment.payment_method}
                        </Badge>
                      </div>
                      <p className="text-sm text-muted-foreground">
                        {format(new Date(payment.payment_date), "MMM dd, yyyy")}
                        {payment.reference_number &&
                          ` • Ref: ${payment.reference_number}`}
                      </p>
                    </div>
                    <div className="text-right">
                      <div className="font-semibold text-green-600">
                        {formatCurrency(payment.amount)}
                      </div>
                    </div>
                  </div>
                ))}

                {recentPayments.length === 0 && (
                  <div className="text-center py-8 text-muted-foreground">
                    No recent payments
                  </div>
                )}
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="forecast" className="mt-6">
          {(() => {
            const today = new Date();
            today.setHours(0, 0, 0, 0);
            const in30Days = new Date(today);
            in30Days.setDate(in30Days.getDate() + 30);
            const ago30Days = new Date(today);
            ago30Days.setDate(ago30Days.getDate() - 30);

            const unpaidInvoices = getUnpaidInvoices();
            const dueWithin30d = unpaidInvoices
              .filter((invoice) => {
                const d = parseCalendarDay(invoice.due_date);
                return d !== null && d >= today && d <= in30Days;
              })
              .reduce(
                (sum, invoice) =>
                  sum + Math.max(0, invoice.total_amount - invoice.paid_amount),
                0,
              );

            const overdueTotal = unpaidInvoices
              .filter((invoice) => {
                const d = parseCalendarDay(invoice.due_date);
                return d !== null && d < today;
              })
              .reduce(
                (sum, invoice) =>
                  sum + Math.max(0, invoice.total_amount - invoice.paid_amount),
                0,
              );

            const collected30d = (financialData?.payments || [])
              .filter((p) => {
                if (!p.payment_date) return false;
                const d = new Date(p.payment_date + (p.payment_date.length === 10 ? "T00:00:00" : ""));
                return d >= ago30Days;
              })
              .reduce((sum, p) => sum + Number(p.amount || 0), 0);

            return (
              <Card>
                <CardHeader>
                  <CardTitle>Cash Flow Forecast</CardTitle>
                  <CardDescription>
                    30-day horizon from invoices due next 30 days &amp; last 30-day collections
                  </CardDescription>
                </CardHeader>
                <CardContent className="space-y-3 text-sm">
                  <div className="flex justify-between gap-3 py-1.5 border-b border-slate-100 dark:border-slate-800">
                    <span className="text-muted-foreground">Expected inflows (due within 30d)</span>
                    <span className="font-semibold tabular-nums text-emerald-700 dark:text-emerald-400">
                      +{formatCurrency(dueWithin30d)}
                    </span>
                  </div>
                  <div className="flex justify-between gap-3 py-1.5 border-b border-slate-100 dark:border-slate-800">
                    <span className="text-muted-foreground">Overdue balance (past due date)</span>
                    <span className="font-semibold tabular-nums text-rose-600 dark:text-rose-400">
                      {formatCurrency(overdueTotal)}
                    </span>
                  </div>
                  <div className="flex justify-between gap-3 pt-1 font-bold">
                    <span>Collected (last 30 days)</span>
                    <span className="tabular-nums text-blue-700 dark:text-blue-400">
                      {formatCurrency(collected30d)}
                    </span>
                  </div>
                </CardContent>
              </Card>
            );
          })()}
        </TabsContent>
      </Tabs>
    </div>
  );
};
