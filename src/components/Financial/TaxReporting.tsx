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
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  FileText,
  Calculator,
  LayoutDashboard,
  FileSpreadsheet,
  ShoppingCart,
  Package,
  Calendar,
  HelpCircle,
} from "lucide-react";
import {
  GSTDashboard,
  GSTR1Panel,
  GSTR3BPanel,
  FilingCalendar,
  HSNSummary,
  InputTaxCredit,
} from "./GST";
import { GSTHelp } from "./GSTHelp";
import { GSTReportPeriod } from "@/hooks/useGSTData";

export const TaxReporting = () => {
  const [selectedPeriod, setSelectedPeriod] =
    useState<GSTReportPeriod>("current_month");
  const [activeTab, setActiveTab] = useState("dashboard");

  return (
    <div className="space-y-6">
      {/* Modern Header */}
      <div className="bg-white dark:bg-slate-900 rounded-2xl p-4 sm:p-5 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a]">
        <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="p-2.5 bg-gradient-to-br from-[#1e3a8a] to-[#1d4ed8] rounded-xl shadow-sm shrink-0">
              <FileText className="h-6 w-6 text-white" />
            </div>
            <div className="min-w-0">
              <h2 className="text-xl sm:text-2xl font-bold text-slate-900 dark:text-white truncate">
                GST Reporting
              </h2>
              <p className="text-xs sm:text-sm text-muted-foreground truncate">
                Returns, tax compliance &amp; filing dates
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2 w-full sm:w-auto">
            <Select
              value={selectedPeriod}
              onValueChange={(v) => setSelectedPeriod(v as GSTReportPeriod)}
            >
              <SelectTrigger className="w-full sm:w-[175px] bg-white dark:bg-slate-800">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="current_month">Current Month</SelectItem>
                <SelectItem value="last_month">Last Month</SelectItem>
                <SelectItem value="current_quarter">Current Quarter</SelectItem>
                <SelectItem value="last_quarter">Last Quarter</SelectItem>
                <SelectItem value="current_year">Current Year</SelectItem>
              </SelectContent>
            </Select>
          </div>
        </div>
      </div>

      {/* Wrapped Tab Grid — zero horizontal clipping */}
      <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full">
        <TabsList className="grid grid-cols-3 sm:grid-cols-4 md:grid-cols-7 w-full bg-slate-100 dark:bg-slate-800 rounded-xl p-1 h-auto gap-1">
          <TabsTrigger
            value="dashboard"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <LayoutDashboard className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">
              Summary
            </span>
          </TabsTrigger>
          <TabsTrigger
            value="gstr1"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <FileSpreadsheet className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">GSTR-1</span>
          </TabsTrigger>
          <TabsTrigger
            value="gstr3b"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <Calculator className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">GSTR-3B</span>
          </TabsTrigger>
          <TabsTrigger
            value="itc"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <ShoppingCart className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">ITC</span>
          </TabsTrigger>
          <TabsTrigger
            value="hsn"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <Package className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">HSN</span>
          </TabsTrigger>
          <TabsTrigger
            value="calendar"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <Calendar className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">Dates</span>
          </TabsTrigger>
          <TabsTrigger
            value="help"
            className="flex flex-col items-center gap-0.5 py-2 px-2 data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg"
          >
            <HelpCircle className="h-4 w-4" />
            <span className="text-[11px] font-semibold whitespace-nowrap">Guide</span>
          </TabsTrigger>
        </TabsList>

        {/* Tab Contents */}
        <div className="mt-6">
          <TabsContent value="dashboard">
            <GSTDashboard period={selectedPeriod} />
          </TabsContent>

          <TabsContent value="gstr1">
            <GSTR1Panel period={selectedPeriod} />
          </TabsContent>

          <TabsContent value="gstr3b">
            <GSTR3BPanel period={selectedPeriod} />
          </TabsContent>

          <TabsContent value="itc">
            <InputTaxCredit period={selectedPeriod} />
          </TabsContent>

          <TabsContent value="hsn">
            <HSNSummary period={selectedPeriod} />
          </TabsContent>

          <TabsContent value="calendar">
            <FilingCalendar />
          </TabsContent>

          <TabsContent value="help">
            <GSTHelp />
          </TabsContent>
        </div>
      </Tabs>
    </div>
  );
};
