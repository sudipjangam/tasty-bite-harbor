import React, { useEffect, useRef, useState } from 'react';
import { Badge } from '@/components/ui/badge';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  FileText,
  Calculator,
  LayoutDashboard,
  FileSpreadsheet,
  ShoppingCart,
  Package,
  Calendar,
  HelpCircle,
  Settings2,
  ListChecks,
} from 'lucide-react';
import {
  GSTDashboard,
  GSTR1Panel,
  GSTR3BPanel,
  FilingCalendar,
  HSNSummary,
  InputTaxCredit,
} from './GST';
import { GSTSettingsCard } from './GST/GSTSettingsCard';
import { GSTHelp } from './GSTHelp';
import { GSTReportPeriod, useGSTData } from '@/hooks/useGSTData';

type TabId =
  | 'overview'
  | 'helper'
  | 'gstr1'
  | 'gstr3b'
  | 'itc'
  | 'hsn'
  | 'dates'
  | 'setup'
  | 'guide';

interface TabItem {
  id: TabId;
  label: string;
  icon: React.ComponentType<{ className?: string }>;
}

const REGULAR_TABS: TabItem[] = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard },
  { id: 'helper', label: 'Filing Helper', icon: ListChecks },
  { id: 'gstr1', label: 'GSTR-1', icon: FileSpreadsheet },
  { id: 'gstr3b', label: 'GSTR-3B', icon: Calculator },
  { id: 'itc', label: 'ITC', icon: ShoppingCart },
  { id: 'hsn', label: 'HSN', icon: Package },
  { id: 'dates', label: 'Dates', icon: Calendar },
  { id: 'setup', label: 'Setup', icon: Settings2 },
  { id: 'guide', label: 'Guide', icon: HelpCircle },
];

const COMPOSITION_TABS: TabItem[] = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard },
  { id: 'setup', label: 'Setup', icon: Settings2 },
  { id: 'guide', label: 'Guide', icon: HelpCircle },
];

const NON_GST_TABS: TabItem[] = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard },
  { id: 'setup', label: 'Setup', icon: Settings2 },
];

export const TaxReporting = () => {
  const [selectedPeriod, setSelectedPeriod] =
    useState<GSTReportPeriod>('current_month');
  const [activeTab, setActiveTab] = useState<TabId>('overview');
  const tabRefs = useRef<Partial<Record<TabId, HTMLButtonElement | null>>>({});

  const { data: gstData } = useGSTData(selectedPeriod);
  const mode = gstData?.gstConfig.registrationType ?? 'none';

  const tabs =
    mode === 'regular'
      ? REGULAR_TABS
      : mode === 'composition'
        ? COMPOSITION_TABS
        : NON_GST_TABS;

  useEffect(() => {
    if (!tabs.some((t) => t.id === activeTab)) {
      setActiveTab('overview');
    }
  }, [mode, activeTab, tabs]);

  const badgeMeta =
    mode === 'regular'
      ? {
          label: 'Regular GST',
          cls: 'bg-emerald-50 dark:bg-emerald-950/40 text-emerald-700 dark:text-emerald-300 border-emerald-200 dark:border-emerald-800',
        }
      : mode === 'composition'
        ? {
            label: 'Composition 5%',
            cls: 'bg-amber-50 dark:bg-amber-950/40 text-amber-700 dark:text-amber-300 border-amber-200 dark:border-amber-800',
          }
        : {
            label: 'Non-GST Cafe',
            cls: 'bg-blue-50 dark:bg-blue-950/40 text-[#1e3a8a] dark:text-blue-300 border-blue-200 dark:border-blue-800',
          };

  const subtitle = gstData
    ? mode === 'none'
      ? `${gstData.gstConfig.stateCode} · Bill of Supply (₹0 GST)`
      : mode === 'composition'
        ? `${gstData.gstConfig.gstin || 'No GSTIN'} · Quarterly CMP-08`
        : `${gstData.gstConfig.gstin || 'Set GSTIN'} · ${gstData.gstConfig.stateCode} · ${gstData.gstConfig.defaultGstRate}% (${gstData.gstConfig.pricesIncludeTax ? 'Incl. GST' : 'Excl. GST'})`
    : 'Returns, tax compliance & filing dates';

  return (
    <div className="space-y-4 sm:space-y-5">
      {/* Header Bar */}
      <div className="bg-white dark:bg-slate-900 rounded-2xl p-4 sm:p-5 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
        <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="p-2.5 bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] rounded-xl shadow-sm shrink-0">
              <FileText className="h-5 w-5 sm:h-6 sm:w-6 text-white" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <h2 className="text-lg sm:text-2xl font-bold text-slate-900 dark:text-white whitespace-nowrap">
                  GST &amp; Tax
                </h2>
                <Badge
                  variant="outline"
                  className={`whitespace-nowrap shrink-0 text-[11px] font-semibold ${badgeMeta.cls}`}
                >
                  {badgeMeta.label}
                </Badge>
              </div>
              <p className="text-xs sm:text-sm text-slate-500 dark:text-slate-400 truncate mt-0.5">
                {subtitle}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2 w-full sm:w-auto">
            <Select
              value={selectedPeriod}
              onValueChange={(v) => setSelectedPeriod(v as GSTReportPeriod)}
            >
              <SelectTrigger className="w-full sm:w-[175px] bg-slate-50 dark:bg-slate-800 font-medium">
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

      {/* Horizontal Scrollable Pill Tabs */}
      <div
        role="tablist"
        aria-label="GST & Tax sections"
        className="flex items-center gap-1.5 overflow-x-auto pb-1 no-scrollbar"
      >
        {tabs.map((tab, index) => {
          const Icon = tab.icon;
          const active = activeTab === tab.id;
          const handleKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>) => {
            let nextIndex: number | null = null;
            if (e.key === 'ArrowRight') nextIndex = (index + 1) % tabs.length;
            else if (e.key === 'ArrowLeft')
              nextIndex = (index - 1 + tabs.length) % tabs.length;
            else if (e.key === 'Home') nextIndex = 0;
            else if (e.key === 'End') nextIndex = tabs.length - 1;
            if (nextIndex !== null) {
              e.preventDefault();
              const nextTab = tabs[nextIndex];
              setActiveTab(nextTab.id);
              tabRefs.current[nextTab.id]?.focus();
            }
          };
          return (
            <button
              key={tab.id}
              ref={(el) => {
                tabRefs.current[tab.id] = el;
              }}
              id={`gst-tab-${tab.id}`}
              type="button"
              role="tab"
              aria-selected={active}
              aria-controls={`gst-panel-${tab.id}`}
              tabIndex={active ? 0 : -1}
              onClick={() => setActiveTab(tab.id)}
              onKeyDown={handleKeyDown}
              className={`shrink-0 whitespace-nowrap inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl text-xs font-bold border transition ${
                active
                  ? 'bg-[#1e3a8a] text-white border-[#1e3a8a] shadow-sm'
                  : 'bg-white dark:bg-slate-900 text-slate-700 dark:text-slate-200 border-slate-200 dark:border-slate-700 hover:bg-slate-50 dark:hover:bg-slate-800'
              }`}
            >
              <Icon className="h-3.5 w-3.5 shrink-0" />
              <span>{tab.label}</span>
            </button>
          );
        })}
      </div>

      {/* Active Panel */}
      <div
        id={`gst-panel-${activeTab}`}
        role="tabpanel"
        aria-labelledby={`gst-tab-${activeTab}`}
        tabIndex={0}
      >
        {activeTab === 'overview' && (
          <GSTDashboard
            period={selectedPeriod}
            mode="overview"
            onOpenSetup={() => setActiveTab('setup')}
            onNavigateTab={(t) => setActiveTab(t as TabId)}
          />
        )}

        {activeTab === 'helper' && mode === 'regular' && (
          <GSTDashboard
            period={selectedPeriod}
            mode="helper"
            onOpenSetup={() => setActiveTab('setup')}
            onNavigateTab={(t) => setActiveTab(t as TabId)}
          />
        )}

        {activeTab === 'gstr1' && mode === 'regular' && (
          <GSTR1Panel period={selectedPeriod} />
        )}

        {activeTab === 'gstr3b' && mode === 'regular' && (
          <GSTR3BPanel period={selectedPeriod} />
        )}

        {activeTab === 'itc' && mode === 'regular' && (
          <InputTaxCredit period={selectedPeriod} />
        )}

        {activeTab === 'hsn' && mode === 'regular' && (
          <HSNSummary period={selectedPeriod} />
        )}

        {activeTab === 'dates' && mode === 'regular' && <FilingCalendar />}

        {activeTab === 'setup' && (
          <GSTSettingsCard onSaved={() => setActiveTab('overview')} />
        )}

        {activeTab === 'guide' && <GSTHelp />}
      </div>
    </div>
  );
};
