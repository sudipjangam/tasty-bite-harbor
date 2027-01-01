import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";

interface DateFilterProps {
  value: string;
  onChange: (value: string) => void;
  compact?: boolean;
}

const DateFilter = ({ value, onChange, compact = false }: DateFilterProps) => {
  if (compact) {
    return (
      <Tabs value={value} onValueChange={onChange} className="inline-block">
        <TabsList className="h-8 p-0.5 bg-slate-100 dark:bg-slate-800 rounded-xl border border-slate-200 dark:border-slate-700 gap-0.5">
          <TabsTrigger 
            value="today" 
            className="h-7 px-2.5 text-xs rounded-lg data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white font-bold transition-all"
          >
            Today
          </TabsTrigger>
          <TabsTrigger 
            value="yesterday"
            className="h-7 px-2.5 text-xs rounded-lg data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white font-bold transition-all"
          >
            Yesterday
          </TabsTrigger>
          <TabsTrigger 
            value="last7days"
            className="h-7 px-2.5 text-xs rounded-lg data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white font-bold transition-all"
          >
            7 Days
          </TabsTrigger>
          <TabsTrigger 
            value="thisMonth"
            className="h-7 px-2.5 text-xs rounded-lg data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white font-bold transition-all"
          >
            Month
          </TabsTrigger>
          <TabsTrigger 
            value="all"
            className="h-7 px-2.5 text-xs rounded-lg data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white font-bold transition-all"
          >
            All
          </TabsTrigger>
        </TabsList>
      </Tabs>
    );
  }

  return (
    <div className="mb-4">
      <Tabs value={value} onValueChange={onChange} className="w-full">
        <TabsList className="grid grid-cols-5 w-full max-w-lg bg-slate-100 dark:bg-slate-800 p-1 rounded-xl border border-slate-200 dark:border-slate-700">
          <TabsTrigger 
            value="today" 
            className="data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white rounded-lg transition-all duration-200 dark:text-slate-300 dark:data-[state=active]:text-white font-bold"
          >
            Today
          </TabsTrigger>
          <TabsTrigger 
            value="yesterday"
            className="data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white rounded-lg transition-all duration-200 dark:text-slate-300 dark:data-[state=active]:text-white font-bold"
          >
            Yesterday
          </TabsTrigger>
          <TabsTrigger 
            value="last7days"
            className="data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white rounded-lg transition-all duration-200 dark:text-slate-300 dark:data-[state=active]:text-white font-bold"
          >
            7 Days
          </TabsTrigger>
          <TabsTrigger 
            value="thisMonth"
            className="data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white rounded-lg transition-all duration-200 dark:text-slate-300 dark:data-[state=active]:text-white font-bold"
          >
            Month
          </TabsTrigger>
          <TabsTrigger 
            value="all"
            className="data-[state=active]:bg-gradient-to-r data-[state=active]:from-[#0f2547] data-[state=active]:to-[#1d4ed8] data-[state=active]:text-white rounded-lg transition-all duration-200 dark:text-slate-300 dark:data-[state=active]:text-white font-bold"
          >
            All
          </TabsTrigger>
        </TabsList>
      </Tabs>
    </div>
  );
};

export default DateFilter;
