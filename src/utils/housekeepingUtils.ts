export const toLocalYmd = (date: Date = new Date()): string => {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, "0");
  const d = String(date.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
};

export const parseLocalYmd = (ymd?: string | null): Date | null => {
  if (!ymd) return null;
  const parts = ymd.split("T")[0].split("-").map(Number);
  if (parts.length !== 3 || parts.some(Number.isNaN)) return null;
  return new Date(parts[0], parts[1] - 1, parts[2]);
};

export const formatShortLocalDate = (ymd?: string | null): string => {
  const d = parseLocalYmd(ymd);
  if (!d) return "";
  return d.toLocaleDateString("en-IN", { day: "numeric", month: "short" });
};

export const formatTaskTime = (timeStr?: string | null): string => {
  if (!timeStr) return "";
  const clean = timeStr.slice(0, 5);
  const [hStr, mStr] = clean.split(":");
  const h = Number(hStr);
  const m = Number(mStr);
  if (Number.isNaN(h) || Number.isNaN(m)) return timeStr;
  const period = h >= 12 ? "PM" : "AM";
  const hr12 = h % 12 || 12;
  return `${hr12}:${String(m).padStart(2, "0")} ${period}`;
};

export const formatCleaningType = (type?: string | null): string => {
  const t = (type || "standard").toLowerCase();
  if (t === "post_checkout" || t === "checkout" || t === "turnover") return "Post-Checkout";
  if (t === "deep" || t === "deep_clean") return "Deep Clean";
  if (t === "maintenance") return "Maintenance";
  if (t === "touch_up") return "Touch-Up";
  return "Standard";
};

export const normalizeCleaningTypeValue = (type?: string | null): string => {
  const t = (type || "standard").toLowerCase();
  if (t === "post_checkout" || t === "checkout" || t === "turnover") return "post_checkout";
  if (t === "deep" || t === "deep_clean") return "deep";
  if (t === "maintenance") return "maintenance";
  return "standard";
};

export const isCheckoutCleanType = (type?: string | null): boolean => {
  const t = (type || "").toLowerCase();
  return t === "post_checkout" || t === "checkout" || t === "turnover";
};

export const calcElapsedMinutes = (iso?: string | null): number => {
  if (!iso) return 0;
  const ts = new Date(iso).getTime();
  if (Number.isNaN(ts)) return 0;
  return Math.max(0, Math.floor((Date.now() - ts) / 60000));
};

export const getSlaInfo = (
  status: string,
  priority?: string | null,
  startedIso?: string | null,
  createdIso?: string | null,
): { minutes: number; level: "ok" | "warn" | "overdue"; label: string } | null => {
  if (status === "completed" || status === "inspected" || status === "cancelled") return null;
  const refIso = status === "in_progress" ? startedIso || createdIso : createdIso;
  const minutes = calcElapsedMinutes(refIso);
  if (minutes <= 0) return null;
  const isUrgent = (priority || "").toLowerCase() === "urgent";
  if (minutes >= (isUrgent ? 35 : 45)) {
    return { minutes, level: "overdue", label: `${minutes}m SLA!` };
  }
  if (minutes >= (isUrgent ? 20 : 30)) {
    return { minutes, level: "warn", label: `${minutes}m` };
  }
  return { minutes, level: "ok", label: `${minutes}m` };
};

export const normalizeMaintStatus = (status?: string | null): "open" | "in_progress" | "completed" | "closed" => {
  const s = (status || "open").toLowerCase();
  if (s === "pending" || s === "open") return "open";
  if (s === "in_progress") return "in_progress";
  if (s === "resolved" || s === "completed") return "completed";
  return "closed";
};

export const getChecklistProgress = (checklist: any): { done: number; total: number } => {
  if (!Array.isArray(checklist) || checklist.length === 0) return { done: 0, total: 10 };
  const done = checklist.filter((item) => item?.checked || item?.skipped).length;
  return { done, total: Math.max(checklist.length, 10) };
};
