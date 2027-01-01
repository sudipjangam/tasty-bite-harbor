import React, { useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Progress } from "@/components/ui/progress";
import { Badge } from "@/components/ui/badge";
import { useFinancialData } from "@/hooks/useFinancialData";
import { CreateBudgetDialog } from "./CreateBudgetDialog";
import { EditBudgetDialog } from "./EditBudgetDialog";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { 
  Target, 
  TrendingUp, 
  TrendingDown, 
  AlertTriangle, 
  Pencil, 
  Trash2,
  PlusCircle,
  LayoutDashboard,
  Calendar,
  CheckCircle2,
  XCircle,
  Sparkles,
  RotateCcw
} from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useQueryClient } from "@tanstack/react-query";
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

interface BudgetLineItem {
  id: string;
  budgeted_amount: number;
  actual_amount: number;
  variance_amount: number;
  variance_percentage: number;
  period_start: string;
  period_end: string;
  account: {
    id: string;
    account_name: string;
    account_code: string;
    account_type: string;
  } | null;
}

interface Budget {
  id: string;
  budget_name: string;
  budget_type: string;
  budget_year: number;
  status: string;
  created_at: string;
  budget_line_items: BudgetLineItem[];
}

export const BudgetManagement = () => {
  const {
    data: financialData,
    isLoading,
    isError,
    error: financialError,
    refetch,
  } = useFinancialData();
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const [isCreateOpen, setIsCreateOpen] = useState(false);
  const [editingBudget, setEditingBudget] = useState<Budget | null>(null);
  const [deletingBudget, setDeletingBudget] = useState<Budget | null>(null);
  const [isDeleting, setIsDeleting] = useState(false);

  const calculateVariance = (actual: number, budgeted: number) => {
    if (budgeted === 0) return 0;
    return ((actual - budgeted) / budgeted) * 100;
  };

  const getVarianceColor = (variance: number, isExpense: boolean = true) => {
    if (isExpense) {
      return variance > 0 ? "text-red-600" : "text-green-600";
    }
    return variance > 0 ? "text-green-600" : "text-red-600";
  };

  const getVarianceIcon = (variance: number, isExpense: boolean = true) => {
    const isPositive = variance > 0;
    const isGood = isExpense ? !isPositive : isPositive;
    
    if (Math.abs(variance) > 10) {
      return isGood ? <TrendingDown className="h-4 w-4 text-green-500" /> : <AlertTriangle className="h-4 w-4 text-red-500" />;
    }
    return isGood ? <TrendingDown className="h-4 w-4 text-green-500" /> : <TrendingUp className="h-4 w-4 text-orange-500" />;
  };

  const handleDeleteBudget = async () => {
    if (!deletingBudget) return;
    
    try {
      setIsDeleting(true);
      
      // Delete line items first
      await supabase
        .from("budget_line_items")
        .delete()
        .eq("budget_id", deletingBudget.id);
      
      // Delete budget
      const { error } = await supabase
        .from("budgets")
        .delete()
        .eq("id", deletingBudget.id);
        
      if (error) throw error;
      
      toast({
        title: "Budget Deleted",
        description: `${deletingBudget.budget_name} has been deleted`
      });
      
      queryClient.invalidateQueries({ queryKey: ["financial-data"] });
    } catch (error: any) {
      toast({
        title: "Error",
        description: error.message || "Failed to delete budget",
        variant: "destructive"
      });
    } finally {
      setIsDeleting(false);
      setDeletingBudget(null);
    }
  };

  if (isLoading) {
    return (
      <div className="space-y-6 animate-pulse">
        <div className="h-20 bg-gray-200 dark:bg-gray-700 rounded-2xl" />
        <div className="grid grid-cols-3 gap-4">
          {[1, 2, 3].map(i => (
            <div key={i} className="h-32 bg-gray-200 dark:bg-gray-700 rounded-2xl" />
          ))}
        </div>
      </div>
    );
  }

  if (isError && !financialData) {
    return (
      <Card className="border-destructive/30 bg-destructive/5">
        <CardContent className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 py-6">
          <div className="flex items-start gap-3">
            <AlertTriangle className="h-5 w-5 text-destructive mt-0.5" />
            <div>
              <p className="font-semibold text-sm text-destructive">Failed to load budget data</p>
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

  const budgets = (financialData?.budgets || []) as Budget[];
  
  // Calculate totals from actual budget data
  const totalBudgeted = budgets.reduce((total, budget) => {
    return total + (budget.budget_line_items?.reduce((sum, item) => 
      sum + (item.budgeted_amount || 0), 0) || 0);
  }, 0);
  
  const totalActual = budgets.reduce((total, budget) => {
    return total + (budget.budget_line_items?.reduce((sum, item) => 
      sum + (item.actual_amount || 0), 0) || 0);
  }, 0);
  
  const remaining = totalBudgeted - totalActual;
  const usedPercentage = totalBudgeted > 0 ? (totalActual / totalBudgeted) * 100 : 0;

  // Generate dynamic alerts from actual budget data
  const generateAlerts = () => {
    const alerts: { type: 'danger' | 'warning' | 'success'; title: string; message: string; budget: string }[] = [];
    
    budgets.forEach(budget => {
      budget.budget_line_items?.forEach(item => {
        if (!item.account) return;
        
        const variance = calculateVariance(item.actual_amount, item.budgeted_amount);
        const accountName = item.account.account_name;
        
        if (variance > 10) {
          alerts.push({
            type: 'danger',
            title: `${accountName} Over Budget`,
            message: `Spent ₹${item.actual_amount.toLocaleString()} against budget of ₹${item.budgeted_amount.toLocaleString()} (${Math.abs(variance).toFixed(1)}% over)`,
            budget: budget.budget_name
          });
        } else if (variance > 0 && variance <= 10) {
          alerts.push({
            type: 'warning',
            title: `${accountName} Near Limit`,
            message: `Spent ₹${item.actual_amount.toLocaleString()} against budget of ₹${item.budgeted_amount.toLocaleString()} (${variance.toFixed(1)}% over)`,
            budget: budget.budget_name
          });
        } else if (variance < -10 && item.actual_amount > 0) {
          alerts.push({
            type: 'success',
            title: `${accountName} Under Budget`,
            message: `Spent ₹${item.actual_amount.toLocaleString()} against budget of ₹${item.budgeted_amount.toLocaleString()} (${Math.abs(variance).toFixed(1)}% under)`,
            budget: budget.budget_name
          });
        }
      });
    });
    
    return alerts.slice(0, 5); // Show top 5 alerts
  };

  const alerts = generateAlerts();

  return (
    <div className="space-y-6">
      {isError && (
        <div className="p-4 rounded-xl bg-destructive/10 border border-destructive/20 text-destructive flex items-center justify-between gap-3">
          <div>
            <p className="font-semibold text-sm">Failed to refresh budget data</p>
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
      {/* Swadeshi-aligned Header */}
      <div className="bg-white dark:bg-slate-900 rounded-2xl p-4 sm:p-5 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-amber-500">
        <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="p-2.5 bg-gradient-to-br from-amber-500 to-orange-600 rounded-xl shadow-sm shrink-0">
              <Target className="h-6 w-6 text-white" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <h2 className="text-xl sm:text-2xl font-bold text-slate-900 dark:text-white truncate">
                  Budget Management
                </h2>
                {budgets.length > 0 && (
                  <Badge variant="secondary" className="bg-amber-50 text-amber-800 border border-amber-200 dark:bg-amber-950/60 dark:text-amber-300 dark:border-amber-800/50">
                    {budgets.length} Budget{budgets.length !== 1 ? 's' : ''}
                  </Badge>
                )}
              </div>
              <p className="text-xs sm:text-sm text-muted-foreground truncate">
                Track monthly limits vs actual spend
              </p>
            </div>
          </div>
          <Button onClick={() => setIsCreateOpen(true)} className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white shrink-0">
            <PlusCircle className="mr-2 h-4 w-4" />
            New Budget
          </Button>
        </div>
      </div>

      {/* Budget Overview Cards */}
      <div className="grid grid-cols-3 gap-2.5 sm:gap-4">
        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a]">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 p-3 sm:p-4 pb-1 sm:pb-2">
            <CardTitle className="text-[11px] sm:text-sm font-medium text-slate-600 dark:text-slate-300 truncate">Total Budget</CardTitle>
            <div className="hidden sm:flex p-1.5 bg-indigo-50 dark:bg-indigo-950/60 rounded-lg shrink-0">
              <Target className="h-4 w-4 text-[#1e3a8a] dark:text-indigo-300" />
            </div>
          </CardHeader>
          <CardContent className="p-3 sm:p-4 pt-0">
            <div className="text-sm sm:text-2xl font-bold text-[#1e3a8a] dark:text-indigo-200 tabular-nums truncate">
              <CurrencyDisplay amount={totalBudgeted} />
            </div>
            <p className="text-[10px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {budgets.length > 0 ? 'Active' : 'No budgets'}
            </p>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#f97316]">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 p-3 sm:p-4 pb-1 sm:pb-2">
            <CardTitle className="text-[11px] sm:text-sm font-medium text-slate-600 dark:text-slate-300 truncate">Actual Spent</CardTitle>
            <div className="hidden sm:flex p-1.5 bg-orange-50 dark:bg-orange-950/60 rounded-lg shrink-0">
              <TrendingUp className="h-4 w-4 text-[#ea580c] dark:text-orange-400" />
            </div>
          </CardHeader>
          <CardContent className="p-3 sm:p-4 pt-0">
            <div className="text-sm sm:text-2xl font-bold text-[#ea580c] dark:text-orange-300 tabular-nums truncate">
              <CurrencyDisplay amount={totalActual} />
            </div>
            <p className="text-[10px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {usedPercentage.toFixed(1)}% used
            </p>
          </CardContent>
        </Card>

        <Card className={`bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] ${remaining >= 0 ? 'border-t-emerald-600' : 'border-t-rose-600'}`}>
          <CardHeader className="flex flex-row items-center justify-between space-y-0 p-3 sm:p-4 pb-1 sm:pb-2">
            <CardTitle className="text-[11px] sm:text-sm font-medium text-slate-600 dark:text-slate-300 truncate">
              {remaining >= 0 ? 'Remaining' : 'Over Limit'}
            </CardTitle>
            <div className={`hidden sm:flex p-1.5 rounded-lg shrink-0 ${remaining >= 0 ? 'bg-emerald-50 dark:bg-emerald-950/60' : 'bg-rose-50 dark:bg-rose-950/60'}`}>
              {remaining >= 0 ? (
                <TrendingDown className="h-4 w-4 text-emerald-600 dark:text-emerald-400" />
              ) : (
                <AlertTriangle className="h-4 w-4 text-rose-600 dark:text-rose-400" />
              )}
            </div>
          </CardHeader>
          <CardContent className="p-3 sm:p-4 pt-0">
            <div className={`text-sm sm:text-2xl font-bold tabular-nums truncate ${remaining >= 0 ? 'text-emerald-700 dark:text-emerald-300' : 'text-rose-600 dark:text-rose-400'}`}>
              <CurrencyDisplay amount={Math.abs(remaining)} />
            </div>
            <p className="text-[10px] sm:text-xs text-muted-foreground mt-0.5 truncate">
              {Math.abs(100 - usedPercentage).toFixed(1)}% {remaining >= 0 ? 'left' : 'over'}
            </p>
          </CardContent>
        </Card>
      </div>

      {/* Budget List */}
      {budgets.length > 0 ? (
        <div className="space-y-4">
          {budgets.map((budget) => {
            const budgetTotal = budget.budget_line_items?.reduce((sum, item) => sum + item.budgeted_amount, 0) || 0;
            const budgetActual = budget.budget_line_items?.reduce((sum, item) => sum + item.actual_amount, 0) || 0;
            const budgetProgress = budgetTotal > 0 ? (budgetActual / budgetTotal) * 100 : 0;
            
            return (
              <Card key={budget.id} className="bg-white/50 dark:bg-gray-800/50 backdrop-blur-sm">
                <CardHeader>
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-3">
                      <div className="p-2 bg-gradient-to-br from-[#1e3a8a] to-[#1d4ed8] rounded-xl shrink-0">
                        <LayoutDashboard className="h-5 w-5 text-white" />
                      </div>
                      <div>
                        <CardTitle className="text-lg">{budget.budget_name}</CardTitle>
                        <CardDescription className="flex items-center gap-2">
                          <Calendar className="h-3 w-3" />
                          {budget.budget_year} • {budget.budget_type}
                          <Badge variant={budget.status === 'active' ? 'default' : 'secondary'}>
                            {budget.status}
                          </Badge>
                        </CardDescription>
                      </div>
                    </div>
                    <div className="flex items-center gap-2">
                      <Button 
                        variant="outline" 
                        size="sm"
                        onClick={() => setEditingBudget(budget)}
                      >
                        <Pencil className="h-4 w-4 mr-1" />
                        Edit
                      </Button>
                      <Button 
                        variant="outline" 
                        size="sm"
                        className="text-red-600 hover:text-red-700 hover:bg-red-50"
                        onClick={() => setDeletingBudget(budget)}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </div>
                  </div>
                  
                  {/* Budget Progress */}
                  <div className="mt-4">
                    <div className="flex justify-between text-sm mb-2">
                      <span>Progress: <CurrencyDisplay amount={budgetActual} /> / <CurrencyDisplay amount={budgetTotal} /></span>
                      <span className={budgetProgress > 100 ? 'text-red-600' : 'text-green-600'}>
                        {budgetProgress.toFixed(1)}%
                      </span>
                    </div>
                    <Progress value={Math.min(budgetProgress, 100)} className="h-2" />
                  </div>
                </CardHeader>
                
                <CardContent>
                  <div className="space-y-3">
                    {budget.budget_line_items?.map((item) => {
                      const variance = calculateVariance(item.actual_amount, item.budgeted_amount);
                      const itemProgress = item.budgeted_amount > 0 ? (item.actual_amount / item.budgeted_amount) * 100 : 0;
                      const isExpense = item.account?.account_type === 'expense';
                      
                      return (
                        <div key={item.id} className="flex items-center gap-4 p-3 bg-gray-50 dark:bg-gray-800 rounded-xl">
                          <div className="flex-1">
                            <div className="flex items-center justify-between">
                              <div className="flex items-center gap-2">
                                <span className="font-medium">{item.account?.account_name || 'Unknown Account'}</span>
                                {variance !== 0 && (
                                  <Badge 
                                    variant={Math.abs(variance) > 10 ? "destructive" : "secondary"}
                                    className="flex items-center gap-1"
                                  >
                                    {getVarianceIcon(variance, isExpense)}
                                    {variance > 0 ? "+" : ""}{variance.toFixed(1)}%
                                  </Badge>
                                )}
                              </div>
                              <div className="text-right">
                                <div className="font-semibold">
                                  <CurrencyDisplay amount={item.actual_amount} />
                                </div>
                                <div className="text-xs text-muted-foreground">
                                  Budget: <CurrencyDisplay amount={item.budgeted_amount} />
                                </div>
                              </div>
                            </div>
                            <Progress value={Math.min(itemProgress, 100)} className="h-1.5 mt-2" />
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </CardContent>
              </Card>
            );
          })}
        </div>
      ) : (
        <Card className="bg-gray-50 dark:bg-gray-800/50 border-dashed">
          <CardContent className="flex flex-col items-center justify-center py-12">
            <div className="p-4 bg-gray-100 dark:bg-gray-700 rounded-full mb-4">
              <Target className="h-8 w-8 text-gray-400" />
            </div>
            <h3 className="text-lg font-semibold text-gray-600 dark:text-gray-300">No Budgets Created</h3>
            <p className="text-muted-foreground text-center mt-2 max-w-md">
              Create your first budget to start tracking expenses against planned targets.
            </p>
            <Button onClick={() => setIsCreateOpen(true)} className="mt-4">
              <PlusCircle className="mr-2 h-4 w-4" />
              Create First Budget
            </Button>
          </CardContent>
        </Card>
      )}

      {/* Budget Alerts */}
      {alerts.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <AlertTriangle className="h-5 w-5" />
              Budget Alerts
            </CardTitle>
            <CardDescription>
              Categories that need attention
            </CardDescription>
          </CardHeader>
          <CardContent>
            <div className="space-y-3">
              {alerts.map((alert, index) => (
                <div 
                  key={index} 
                  className={`flex items-center gap-3 p-3 border rounded-lg ${
                    alert.type === 'danger' ? 'bg-red-50 dark:bg-red-900/20 border-red-200 dark:border-red-800' :
                    alert.type === 'warning' ? 'bg-yellow-50 dark:bg-yellow-900/20 border-yellow-200 dark:border-yellow-800' :
                    'bg-green-50 dark:bg-green-900/20 border-green-200 dark:border-green-800'
                  }`}
                >
                  {alert.type === 'danger' ? (
                    <XCircle className="h-5 w-5 text-red-500 shrink-0" />
                  ) : alert.type === 'warning' ? (
                    <AlertTriangle className="h-5 w-5 text-yellow-500 shrink-0" />
                  ) : (
                    <CheckCircle2 className="h-5 w-5 text-green-500 shrink-0" />
                  )}
                  <div className="flex-1">
                    <div className="font-medium">{alert.title}</div>
                    <div className="text-sm text-muted-foreground">
                      {alert.message}
                    </div>
                    <div className="text-xs text-muted-foreground mt-1">
                      Budget: {alert.budget}
                    </div>
                  </div>
                  <Badge variant={
                    alert.type === 'danger' ? 'destructive' : 
                    alert.type === 'warning' ? 'secondary' : 
                    'default'
                  }>
                    {alert.type === 'danger' ? 'Over Budget' : alert.type === 'warning' ? 'Watch' : 'On Track'}
                  </Badge>
                </div>
              ))}
            </div>
          </CardContent>
        </Card>
      )}

      {/* Dialogs */}
      <CreateBudgetDialog 
        open={isCreateOpen} 
        onOpenChange={setIsCreateOpen}
      />

      {editingBudget && (
        <EditBudgetDialog
          open={!!editingBudget}
          onOpenChange={(open) => !open && setEditingBudget(null)}
          budget={editingBudget}
        />
      )}

      <AlertDialog open={!!deletingBudget} onOpenChange={(open) => !open && setDeletingBudget(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Delete Budget</AlertDialogTitle>
            <AlertDialogDescription>
              Are you sure you want to delete "{deletingBudget?.budget_name}"? This will also delete all associated budget line items. This action cannot be undone.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel disabled={isDeleting}>Cancel</AlertDialogCancel>
            <AlertDialogAction 
              onClick={handleDeleteBudget}
              disabled={isDeleting}
              className="bg-red-600 hover:bg-red-700"
            >
              {isDeleting ? "Deleting..." : "Delete"}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
};
