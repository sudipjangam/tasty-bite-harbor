import React, { useState } from 'react';
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Plus, Trash2, Sparkles } from 'lucide-react';
import { useCurrencyContext } from '@/contexts/CurrencyContext';

interface AdditionalChargesSectionProps {
  charges: { name: string; amount: number }[];
  onChargesChange: (charges: { name: string; amount: number }[]) => void;
}

const QUICK_ACTIVITIES = [
  { name: 'Jungle Safari', amount: 2500 },
  { name: 'Spa & Massage', amount: 1500 },
  { name: 'Campfire / Bonfire', amount: 800 },
  { name: 'Laundry', amount: 300 },
  { name: 'Extra Mattress', amount: 600 },
  { name: 'Airport Pickup', amount: 1200 },
  { name: 'Late Checkout', amount: 500 },
  { name: 'Minibar', amount: 400 },
];

const AdditionalChargesSection: React.FC<AdditionalChargesSectionProps> = ({
  charges,
  onChargesChange
}) => {
  const [newCharge, setNewCharge] = useState<{ name: string; amount: string }>({
    name: '',
    amount: ''
  });
  const { symbol: currencySymbol } = useCurrencyContext();

  const handleAddCharge = () => {
    const raw = parseFloat(newCharge.amount);
    const rounded = Math.round(raw * 100) / 100;
    if (!newCharge.name.trim() || !Number.isFinite(rounded) || rounded <= 0) return;

    onChargesChange([
      ...charges,
      {
        name: newCharge.name.trim(),
        amount: rounded,
      },
    ]);
    setNewCharge({ name: '', amount: '' });
  };

  const handlePresetClick = (preset: { name: string; amount: number }) => {
    setNewCharge({
      name: preset.name,
      amount: String(preset.amount),
    });
  };

  const handleRemoveCharge = (index: number) => {
    onChargesChange(charges.filter((_, i) => i !== index));
  };

  const totalExtras = charges.reduce((sum, c) => sum + (Number(c.amount) || 0), 0);

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <div className="p-2 rounded-xl bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] text-white">
            <Sparkles className="h-4 w-4" />
          </div>
          <div>
            <h3 className="text-base font-bold text-[#0f2547] dark:text-white">
              Extra Activities &amp; Additional Charges
            </h3>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Safari, spa, laundry, bonfire, pickup or custom charges
            </p>
          </div>
        </div>
        {totalExtras > 0 && (
          <span className="px-2.5 py-1 rounded-full bg-blue-600/10 text-blue-700 dark:text-blue-300 text-xs font-extrabold">
            +{currencySymbol}{totalExtras.toFixed(2)}
          </span>
        )}
      </div>

      {/* Quick Preset Activity Chips */}
      <div className="flex flex-wrap gap-1.5">
        {QUICK_ACTIVITIES.map((preset) => (
          <button
            key={preset.name}
            type="button"
            onClick={() => handlePresetClick(preset)}
            className="px-2.5 py-1 rounded-full text-xs font-semibold border border-blue-200 dark:border-blue-800 bg-white dark:bg-slate-800 text-[#0f2547] dark:text-blue-200 hover:bg-blue-50 dark:hover:bg-blue-950/40 transition-colors"
          >
            + {preset.name} ({currencySymbol}{preset.amount})
          </button>
        ))}
      </div>

      {/* Custom Entry Row */}
      <div className="flex flex-wrap sm:flex-nowrap items-center gap-2">
        <Input
          placeholder="Activity / charge (e.g. Jungle Safari)"
          className="flex-1 min-w-[160px] bg-white dark:bg-slate-800"
          value={newCharge.name}
          onChange={(e) => setNewCharge({ ...newCharge, name: e.target.value })}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              e.preventDefault();
              handleAddCharge();
            }
          }}
        />
        <Input
          type="number"
          min="0"
          step="0.01"
          placeholder={`Amount (${currencySymbol})`}
          className="w-32 bg-white dark:bg-slate-800"
          value={newCharge.amount}
          onChange={(e) => setNewCharge({ ...newCharge, amount: e.target.value })}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              e.preventDefault();
              handleAddCharge();
            }
          }}
        />
        <Button
          type="button"
          size="sm"
          onClick={handleAddCharge}
          className="bg-[#0f2547] hover:bg-[#1e3a8a] text-white font-bold px-3"
        >
          <Plus className="h-4 w-4 mr-1" /> Add
        </Button>
      </div>

      {charges.length > 0 && (
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead>Activity / Service</TableHead>
              <TableHead className="text-right">Amount ({currencySymbol})</TableHead>
              <TableHead className="w-12"></TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {charges.map((charge, index) => (
              <TableRow key={`${charge.name}-${index}`}>
                <TableCell className="font-medium">{charge.name}</TableCell>
                <TableCell className="text-right font-semibold">
                  {currencySymbol}{Number(charge.amount || 0).toFixed(2)}
                </TableCell>
                <TableCell>
                  <Button
                    type="button"
                    variant="ghost"
                    size="sm"
                    onClick={() => handleRemoveCharge(index)}
                    className="h-8 w-8 p-0"
                    aria-label={`Remove ${charge.name}`}
                  >
                    <Trash2 className="h-4 w-4 text-destructive" />
                  </Button>
                </TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      )}
    </div>
  );
};

export default AdditionalChargesSection;
