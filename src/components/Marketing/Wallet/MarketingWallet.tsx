import React, { useState, useEffect } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "../../ui/button";
import {
  IndianRupee,
  CreditCard,
  History,
  Loader2,
  AlertCircle,
  ChevronDown,
} from "lucide-react";
import { useToast } from "@/hooks/use-toast";
import { WA_RATE_MARKETING, WA_RATE_UTILITY } from "@/hooks/useMarketingData";

interface Wallet {
  balance: number;
  restaurant_id: string;
}

interface WalletTransaction {
  id: string;
  amount: number;
  transaction_type: "deposit" | "deduction" | "refund";
  description: string;
  created_at: string;
}

interface MarketingWalletProps {
  restaurantId: string;
  onBalanceChange?: (newBalance: number) => void;
}

export function MarketingWallet({
  restaurantId,
  onBalanceChange,
}: MarketingWalletProps) {
  const { toast } = useToast();
  const [wallet, setWallet] = useState<Wallet | null>(null);
  const [transactions, setTransactions] = useState<WalletTransaction[]>([]);
  const [loading, setLoading] = useState(true);
  const [rechargeAmount, setRechargeAmount] = useState<string>("500");
  const [isRecharging, setIsRecharging] = useState(false);
  const [totalSent, setTotalSent] = useState(0);
  const [showTransactions, setShowTransactions] = useState(false);

  const fetchWalletData = async () => {
    try {
      setLoading(true);
      // Fetch wallet
      const { data: walletData, error: walletError } = await supabase
        .from("restaurant_wallets")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .single();

      if (walletError && walletError.code !== "PGRST116") throw walletError;

      if (walletData) {
        setWallet(walletData);
        if (onBalanceChange) onBalanceChange(walletData.balance);
      }

      // Fetch transactions
      const { data: txData, error: txError } = await supabase
        .from("wallet_transactions")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("created_at", { ascending: false })
        .limit(5);

      if (txError) throw txError;
      setTransactions(txData || []);

      // Fetch total accepted/delivered sends from whatsapp_campaign_sends
      const { count, error: countError } = await supabase
        .from("whatsapp_campaign_sends")
        .select("*", { count: "exact", head: true })
        .eq("restaurant_id", restaurantId)
        .in("status", ["sent", "delivered", "read"]);

      if (!countError && count !== null) {
        setTotalSent(count);
      }
    } catch (error: any) {
      console.error("Error fetching wallet data:", error);
      toast({
        title: "Error",
        description: "Failed to load wallet information",
        variant: "destructive",
      });
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (restaurantId) {
      fetchWalletData();

      // Subscribe to wallet changes
      const subscription = supabase
        .channel(`wallet_changes_${restaurantId}`)
        .on(
          "postgres_changes",
          {
            event: "*",
            schema: "public",
            table: "restaurant_wallets",
            filter: `restaurant_id=eq.${restaurantId}`,
          },
          (payload) => {
            const newWallet = payload.new as Wallet;
            setWallet(newWallet);
            if (onBalanceChange) onBalanceChange(newWallet.balance);
          },
        )
        .on(
          "postgres_changes",
          {
            event: "INSERT",
            schema: "public",
            table: "wallet_transactions",
            filter: `restaurant_id=eq.${restaurantId}`,
          },
          () => {
            // Refetch to get the latest 5 transactions
            fetchWalletData();
          },
        )
        .subscribe();

      return () => {
        supabase.removeChannel(subscription);
      };
    }
  }, [restaurantId]);

  const razorpayLoadRef = React.useRef<Promise<boolean> | null>(null);

  const loadRazorpay = () => {
    if ((window as any).Razorpay) return Promise.resolve(true);
    if (razorpayLoadRef.current) return razorpayLoadRef.current;

    const existing = document.querySelector(
      'script[src="https://checkout.razorpay.com/v1/checkout.js"]',
    ) as HTMLScriptElement | null;
    if (existing?.dataset.failed === "true") {
      existing.remove();
    }

    const promise = new Promise<boolean>((resolve) => {
      const current = document.querySelector(
        'script[src="https://checkout.razorpay.com/v1/checkout.js"]',
      ) as HTMLScriptElement | null;
      const script = current || document.createElement("script");

      const handleLoad = () => {
        if ((window as any).Razorpay) {
          script.dataset.loaded = "true";
          resolve(true);
        } else {
          script.dataset.failed = "true";
          script.remove();
          razorpayLoadRef.current = null;
          resolve(false);
        }
      };
      const handleError = () => {
        script.dataset.failed = "true";
        script.remove();
        razorpayLoadRef.current = null;
        resolve(false);
      };

      script.addEventListener("load", handleLoad, { once: true });
      script.addEventListener("error", handleError, { once: true });

      if (!current) {
        script.src = "https://checkout.razorpay.com/v1/checkout.js";
        script.async = true;
        document.body.appendChild(script);
      }
    });

    razorpayLoadRef.current = promise;
    return promise;
  };

  const handleRecharge = async () => {
    const amount = Number(rechargeAmount);
    if (!Number.isFinite(amount) || amount < 100) {
      toast({
        title: "Invalid Amount",
        description: "Minimum recharge amount is ₹100",
        variant: "destructive",
      });
      return;
    }

    try {
      setIsRecharging(true);
      const res = await loadRazorpay();
      if (!res) {
        toast({
          title: "Error",
          description: "Failed to load Razorpay SDK",
          variant: "destructive",
        });
        return;
      }

      // Create order
      const { data, error } = await supabase.functions.invoke(
        "create-wallet-recharge-order",
        {
          body: { restaurantId, amount },
        },
      );

      if (error || !data?.success) {
        throw new Error(
          data?.error || error?.message || "Failed to create order",
        );
      }

      const options = {
        key: data.key_id,
        amount: data.order.amount,
        currency: data.order.currency,
        name: "Swadeshi Solutions",
        description: "Wallet Recharge",
        order_id: data.order.id,
        prefill: {
          name: data.prefill.name,
          email: data.prefill.email,
          contact: data.prefill.contact,
        },
        theme: {
          color: "#eab308",
        },
        handler: async function (response: any) {
          toast({
            title: "Verifying",
            description: "Please wait while we verify your payment...",
          });
          try {
            const { data: verifyData, error: verifyError } =
              await supabase.functions.invoke("verify-wallet-recharge", {
                body: {
                  razorpay_payment_id: response.razorpay_payment_id,
                  razorpay_order_id: response.razorpay_order_id,
                  razorpay_signature: response.razorpay_signature,
                  restaurant_id: restaurantId,
                },
              });

            if (verifyError || !verifyData?.success) {
              throw new Error(
                verifyData?.error ||
                  verifyError?.message ||
                  "Verification failed",
              );
            }

            toast({
              title: "Success",
              description: "Wallet recharged successfully!",
            });
            fetchWalletData(); // Refresh UI
          } catch (err: any) {
            console.error("Payment verification error:", err);
            toast({
              title: "Payment verification failed",
              description: err.message || "Something went wrong",
              variant: "destructive",
            });
          }
        },
      };

      const rzp = new (window as any).Razorpay(options);
      rzp.on("payment.failed", function (response: any) {
        toast({
          title: "Payment failed",
          description: response.error.description,
          variant: "destructive",
        });
      });
      rzp.open();
    } catch (error: any) {
      console.error("Recharge error:", error);
      toast({
        title: "Error",
        description: error.message || "Failed to initiate recharge",
        variant: "destructive",
      });
    } finally {
      setIsRecharging(false);
    }
  };

  if (loading) {
    return (
      <div className="flex items-center gap-2 px-4 py-2.5 rounded-xl border border-black/[0.06] dark:border-white/[0.06] bg-white/60 dark:bg-white/[0.03] backdrop-blur-sm text-xs text-muted-foreground">
        <Loader2 className="w-3.5 h-3.5 animate-spin text-yellow-500" />
        Loading wallet...
      </div>
    );
  }

  return (
    <div className="flex flex-col rounded-2xl border border-[#1e3a8a]/25 dark:border-blue-400/25 overflow-hidden shadow-sm">
      {/* ── Swadeshi Navy→Orange Compact Wallet Banner ── */}
      <div className="flex flex-wrap items-center gap-3 px-4 py-3 bg-gradient-to-r from-[#0f2547] via-[#1e3a8a] to-[#ea580c] text-white">
        {/* Balance */}
        <div className="flex items-center gap-2.5 mr-2">
          <div className="w-9 h-9 rounded-xl bg-white/15 flex items-center justify-center flex-shrink-0">
            <CreditCard className="w-4 h-4 text-white" />
          </div>
          <div>
            <p className="text-[10px] font-bold text-white/75 uppercase tracking-wider leading-none mb-0.5">
              WA Wallet Balance
            </p>
            <div className="flex items-baseline gap-0.5">
              <IndianRupee className="w-3.5 h-3.5 text-white" />
              <span className="text-xl font-black text-white leading-none tabular-nums">
                {wallet?.balance?.toFixed(2) ?? "0.00"}
              </span>
            </div>
          </div>
        </div>

        {/* Rate tags (single source of truth) */}
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="text-[10px] font-bold text-white/95 bg-white/15 px-2 py-1 rounded-lg">
            Marketing ₹{WA_RATE_MARKETING.toFixed(2)}/msg
          </span>
          <span className="text-[10px] font-bold text-white/95 bg-white/15 px-2 py-1 rounded-lg">
            Utility ₹{WA_RATE_UTILITY.toFixed(2)}/msg
          </span>
          <span className="text-[10px] font-bold text-white/90 bg-white/10 px-2 py-1 rounded-lg">
            Sent: {totalSent}
          </span>
        </div>

        <div className="flex-1" />

        {/* History toggle — visible on ALL viewports (desktop + mobile/Capacitor) */}
        <button
          type="button"
          onClick={() => setShowTransactions((v) => !v)}
          className="flex items-center gap-1.5 text-[11px] font-semibold text-white/90 hover:text-white bg-white/10 px-2.5 py-1.5 rounded-lg transition-colors"
        >
          <History className="w-3.5 h-3.5" />
          {transactions.length > 0 ? (
            <span>
              {transactions[0].transaction_type === "deposit" ? "+" : "-"}₹
              {Math.abs(transactions[0].amount).toFixed(2)}
            </span>
          ) : (
            "History"
          )}
          <ChevronDown
            className={`w-3 h-3 transition-transform duration-200 ${showTransactions ? "rotate-180" : ""}`}
          />
        </button>

        {/* Recharge controls */}
        <div className="flex items-center gap-2">
          <select
            value={rechargeAmount}
            onChange={(e) => setRechargeAmount(e.target.value)}
            className="h-8 text-xs font-bold text-[#0f2547] bg-white border-0 rounded-lg px-2 focus:outline-none cursor-pointer"
          >
            <option value="100">₹100</option>
            <option value="500">₹500</option>
            <option value="1000">₹1,000</option>
            <option value="2000">₹2,000</option>
            <option value="5000">₹5,000</option>
          </select>
          <Button
            onClick={handleRecharge}
            disabled={isRecharging}
            size="sm"
            className="h-8 text-xs font-bold bg-white hover:bg-slate-100 text-[#0f2547] px-3 rounded-lg shadow-sm gap-1.5"
          >
            {isRecharging ? (
              <Loader2 className="w-3 h-3 animate-spin" />
            ) : (
              <CreditCard className="w-3 h-3" />
            )}
            Add Funds
          </Button>
        </div>
      </div>

      {/* ── Collapsible Transactions Panel ── */}
      {showTransactions && (
        <div className="border-t border-yellow-500/15 bg-white/60 dark:bg-white/[0.02] px-4 py-3">
          {transactions.length === 0 ? (
            <div className="flex items-center gap-2 py-2 text-xs text-gray-400">
              <AlertCircle className="w-3.5 h-3.5 opacity-50" />
              No recent transactions
            </div>
          ) : (
            <div className="space-y-0">
              <p className="text-[10px] font-semibold uppercase tracking-wider text-gray-400 mb-2">Recent Transactions</p>
              {transactions.map((tx, i) => (
                <div
                  key={tx.id}
                  className={`flex items-center justify-between py-1.5 text-xs ${
                    i < transactions.length - 1 ? "border-b border-black/[0.04] dark:border-white/[0.04]" : ""
                  }`}
                >
                  <div className="flex items-center gap-2 min-w-0">
                    <div className={`w-1.5 h-1.5 rounded-full flex-shrink-0 ${
                      tx.transaction_type === "deposit" ? "bg-green-500" : "bg-red-400"
                    }`} />
                    <span className="text-gray-600 dark:text-gray-400 truncate max-w-[280px]">{tx.description}</span>
                    <span className="text-[10px] text-gray-400 flex-shrink-0">
                      {new Date(tx.created_at).toLocaleDateString("en-IN", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" })}
                    </span>
                  </div>
                  <span className={`font-bold flex-shrink-0 ml-4 ${
                    tx.transaction_type === "deposit" ? "text-green-600 dark:text-green-400" : "text-red-500 dark:text-red-400"
                  }`}>
                    {tx.transaction_type === "deposit" ? "+" : "-"}₹{Math.abs(tx.amount).toFixed(2)}
                  </span>
                </div>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
