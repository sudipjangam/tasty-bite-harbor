import React, { useState, useMemo, useEffect } from "react";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import {
  Search,
  UtensilsCrossed,
  X,
  Flame,
  Leaf,
  Drumstick,
  BellRing,
  Receipt,
  Egg,
  ArrowLeft,
  Clock,
  Sparkles,
  LayoutGrid,
  List,
} from "lucide-react";
import { formatEntityLabel } from "./entityLabel";
import {
  MenuItemCard,
  CustomerMenuItem,
  isVegItem,
  isEggItem,
  normalizeDietaryTag,
} from "./MenuItemCard";
import {
  VenueCategory,
  VenueThemeTokens,
  resolveVenueTheme,
} from "./venueTheme";
import {
  GuestLang,
  LANGUAGE_LABELS,
  getGuestTranslations,
  getLocalizedItemText,
} from "./venueI18n";

export type DietaryTagFilter =
  | "all"
  | "non_veg"
  | "egg"
  | "bestseller"
  | "spicy"
  | "jain"
  | "gluten_free";

const MENU_TYPE_ORDER = ["all_day", "room_service", "bar", "banquet"];

function parseDbTimeMinutes(raw?: string | null): number | null {
  if (!raw) return null;
  const parts = raw.trim().split(":");
  if (parts.length < 2) return null;
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  if (Number.isNaN(h) || Number.isNaN(m)) return null;
  return h * 60 + m;
}

export function isCategoryActiveNow(
  startTime?: string | null,
  endTime?: string | null,
  now: Date = new Date(),
): boolean {
  const startMin = parseDbTimeMinutes(startTime);
  const endMin = parseDbTimeMinutes(endTime);
  if (startMin === null || endMin === null) return true;
  if (startMin === endMin) return true;

  const currentMin = now.getHours() * 60 + now.getMinutes();
  if (startMin < endMin) {
    return currentMin >= startMin && currentMin <= endMin;
  }
  // Overnight window (e.g. 22:00 to 02:00)
  return currentMin >= startMin || currentMin <= endMin;
}

function formatWindowShort(start?: string | null, end?: string | null): string {
  if (!start || !end) return "";
  return `${start.slice(0, 5)} – ${end.slice(0, 5)}`;
}

interface MenuBrowserProps {
  menuItems: CustomerMenuItem[];
  categoriesMeta?: VenueCategory[];
  restaurantName: string;
  tableName?: string;
  entityType?: "table" | "room";
  activeOrdersCount?: number;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  enabledLanguages?: GuestLang[];
  onChangeLang?: (lang: GuestLang) => void;
  onBackToVenue?: () => void;
  onCustomize?: (item: CustomerMenuItem) => void;
  onCallWaiter?: () => void;
  onViewBill?: () => void;
}

export const MenuBrowser: React.FC<MenuBrowserProps> = ({
  menuItems,
  categoriesMeta = [],
  restaurantName,
  tableName,
  entityType = "table",
  activeOrdersCount = 0,
  theme: providedTheme,
  lang = "en",
  enabledLanguages = ["en", "hi", "mr"],
  onChangeLang,
  onBackToVenue,
  onCustomize,
  onCallWaiter,
  onViewBill,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);

  const [searchTerm, setSearchTerm] = useState("");
  const [selectedMenuType, setSelectedMenuType] = useState<string>("all_day");
  const [selectedCategory, setSelectedCategory] = useState<string>("All");
  const [vegOnly, setVegOnly] = useState(false);
  const [tagFilter, setTagFilter] = useState<DietaryTagFilter>("all");
  const [menuLayout, setMenuLayout] = useState<"grid" | "list">("list");
  const [layoutAutoPicked, setLayoutAutoPicked] = useState(false);
  const entityLabel = formatEntityLabel(entityType, tableName, t.room, t.table);

  // Auto-pick Grid when >=50% of menu items have photos, List otherwise (respects manual toggle afterwards)
  useEffect(() => {
    if (layoutAutoPicked || menuItems.length === 0) return;
    const withPhoto = menuItems.filter((m) => Boolean(m.image && m.image.trim().length > 0)).length;
    setMenuLayout(withPhoto / menuItems.length >= 0.5 ? "grid" : "list");
    setLayoutAutoPicked(true);
  }, [menuItems, layoutAutoPicked]);

  // Map category name -> category metadata (menu_type, active window)
  const categoryMetaMap = useMemo(() => {
    const map = new Map<string, VenueCategory>();
    for (const cat of categoriesMeta) {
      if (cat?.name) {
        map.set(cat.name.trim().toLowerCase(), cat);
      }
    }
    return map;
  }, [categoriesMeta]);

  // Discover available menu_types from categoriesMeta and items
  const availableMenuTypes = useMemo(() => {
    const typesSet = new Set<string>();
    for (const cat of categoriesMeta) {
      typesSet.add(cat.menu_type?.trim() || "all_day");
    }
    for (const item of menuItems) {
      if (!item.is_available) continue;
      const meta = categoryMetaMap.get(item.category.trim().toLowerCase());
      typesSet.add(meta?.menu_type?.trim() || "all_day");
    }
    if (typesSet.size === 0) typesSet.add("all_day");

    return Array.from(typesSet).sort((a, b) => {
      const ia = MENU_TYPE_ORDER.indexOf(a);
      const ib = MENU_TYPE_ORDER.indexOf(b);
      if (ia !== -1 && ib !== -1) return ia - ib;
      if (ia !== -1) return -1;
      if (ib !== -1) return 1;
      return a.localeCompare(b);
    });
  }, [categoriesMeta, menuItems, categoryMetaMap]);

  useEffect(() => {
    if (!availableMenuTypes.includes(selectedMenuType)) {
      setSelectedMenuType(availableMenuTypes[0] || "all_day");
    }
  }, [availableMenuTypes, selectedMenuType]);

  // Check if category is in selectedMenuType & active time window
  const menuTypeItemsInfo = useMemo(() => {
    const now = new Date();
    const inMenuType: CustomerMenuItem[] = [];
    const activeItems: CustomerMenuItem[] = [];
    const closedWindows = new Set<string>();

    for (const item of menuItems) {
      if (!item.is_available) continue;
      const meta = categoryMetaMap.get(item.category.trim().toLowerCase());
      const itemMenuType = meta?.menu_type?.trim() || "all_day";
      if (itemMenuType !== selectedMenuType) continue;

      inMenuType.push(item);
      if (isCategoryActiveNow(meta?.active_start_time, meta?.active_end_time, now)) {
        activeItems.push(item);
      } else if (meta?.active_start_time && meta?.active_end_time) {
        closedWindows.add(
          formatWindowShort(meta.active_start_time, meta.active_end_time),
        );
      }
    }

    return {
      inMenuTypeCount: inMenuType.length,
      activeItems,
      closedWindows: Array.from(closedWindows),
    };
  }, [menuItems, categoryMetaMap, selectedMenuType]);

  // Category pills for active items in selectedMenuType
  const categories = useMemo(() => {
    const catCounts = menuTypeItemsInfo.activeItems.reduce((acc, item) => {
      acc[item.category] = (acc[item.category] || 0) + 1;
      return acc;
    }, {} as Record<string, number>);

    return [
      { name: "All", count: menuTypeItemsInfo.activeItems.length },
      ...Object.entries(catCounts).map(([name, count]) => ({ name, count })),
    ];
  }, [menuTypeItemsInfo.activeItems]);

  useEffect(() => {
    if (
      selectedCategory !== "All" &&
      !categories.some((c) => c.name === selectedCategory)
    ) {
      setSelectedCategory("All");
    }
  }, [categories, selectedCategory]);

  // Filter items by Category + Search + VegOnly + DietaryTag
  const filteredItems = useMemo(() => {
    const query = searchTerm.trim().toLowerCase();

    return menuTypeItemsInfo.activeItems.filter((item) => {
      const localized = getLocalizedItemText(item, lang);
      const matchesSearch =
        !query ||
        item.name.toLowerCase().includes(query) ||
        (item.description || "").toLowerCase().includes(query) ||
        localized.name.toLowerCase().includes(query) ||
        localized.description.toLowerCase().includes(query);

      const matchesCategory =
        selectedCategory === "All" || item.category === selectedCategory;

      const isVeg = isVegItem(item);
      const isEgg = isEggItem(item);
      if (vegOnly && !isVeg) return false;

      const tags = new Set(
        (item.dietary_tags || []).map((tag) => normalizeDietaryTag(tag)),
      );

      let matchesTag = true;
      if (tagFilter === "non_veg") matchesTag = !isVeg && !isEgg;
      if (tagFilter === "egg") matchesTag = isEgg;
      if (tagFilter === "bestseller")
        matchesTag = !!item.is_bestseller || tags.has("bestseller");
      if (tagFilter === "spicy") matchesTag = tags.has("spicy");
      if (tagFilter === "jain") matchesTag = tags.has("jain");
      if (tagFilter === "gluten_free") matchesTag = tags.has("gluten_free");

      return matchesSearch && matchesCategory && matchesTag;
    });
  }, [
    menuTypeItemsInfo.activeItems,
    searchTerm,
    lang,
    selectedCategory,
    vegOnly,
    tagFilter,
  ]);

  const getMenuTypeLabel = (menuType: string) => {
    const key = menuType as keyof typeof t.menuTypes;
    if (t.menuTypes[key]) return t.menuTypes[key];
    return menuType
      .replace(/_/g, " ")
      .replace(/\b\w/g, (c) => c.toUpperCase());
  };

  const handleToggleVegOnly = () => {
    const next = !vegOnly;
    setVegOnly(next);
    if (next && (tagFilter === "non_veg" || tagFilter === "egg")) {
      setTagFilter("all");
    }
  };

  const tagOptions: {
    id: DietaryTagFilter;
    label: string;
    icon?: React.FC<{ className?: string }>;
  }[] = [
    { id: "all", label: t.all },
    { id: "bestseller", label: t.bestseller, icon: Flame },
    { id: "spicy", label: `🌶️ ${t.spicy}` },
    { id: "jain", label: t.jain, icon: Sparkles },
    { id: "gluten_free", label: t.glutenFree },
    ...(!vegOnly
      ? [
          { id: "non_veg" as const, label: t.nonVeg, icon: Drumstick },
          { id: "egg" as const, label: t.egg, icon: Egg },
        ]
      : []),
  ];

  const isClosedTimeWindow =
    menuTypeItemsInfo.inMenuTypeCount > 0 &&
    menuTypeItemsInfo.activeItems.length === 0 &&
    menuTypeItemsInfo.closedWindows.length > 0;

  return (
    <div className="space-y-3">
      {/* Unclipped 2-Line Swadeshi Navy Header Card */}
      <div
        className="rounded-3xl p-3.5 sm:p-4 text-white shadow-lg space-y-2.5"
        style={{
          background:
            "linear-gradient(135deg, #0F2547 0%, #1E3A8A 62%, #1D4ED8 100%)",
        }}
      >
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2.5 min-w-0 flex-1">
            {onBackToVenue ? (
              <button
                type="button"
                onClick={onBackToVenue}
                aria-label={t.venueInfo}
                className="w-8 h-8 rounded-xl bg-white/15 hover:bg-white/25 border border-white/20 flex items-center justify-center shrink-0 transition-colors"
              >
                <ArrowLeft className="w-4 h-4 text-white" />
              </button>
            ) : (
              <div className="w-8 h-8 rounded-xl bg-white/15 border border-white/20 flex items-center justify-center shrink-0">
                <UtensilsCrossed className="w-4 h-4 text-amber-300" />
              </div>
            )}

            <div className="min-w-0 flex-1">
              <h1
                className="text-sm sm:text-base font-black tracking-tight leading-tight truncate"
                style={{ color: "#ffffff" }}
              >
                {restaurantName}
              </h1>
              <p className="text-[11px] font-bold flex items-center gap-1.5 text-emerald-200 truncate">
                <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 shrink-0" />
                <span className="truncate">
                  {entityLabel} · {entityType === "room" ? t.roomServiceLabel : t.dineIn}
                </span>
              </p>
            </div>
          </div>

          {enabledLanguages.length > 1 && onChangeLang && (
            <div className="inline-flex items-center rounded-full bg-black/30 p-0.5 border border-white/20 shrink-0">
              {enabledLanguages.map((code) => (
                <button
                  key={code}
                  type="button"
                  onClick={() => onChangeLang(code)}
                  className={`px-2 py-0.5 rounded-full text-[10px] font-bold transition-all ${
                    lang === code
                      ? "bg-white text-[#0f2547]"
                      : "text-white/80 hover:text-white"
                  }`}
                >
                  {LANGUAGE_LABELS[code]?.short || code.toUpperCase()}
                </button>
              ))}
            </div>
          )}
        </div>

        {/* Compact Quick Action Strip (prevents header crowding/truncation!) */}
        {(onCallWaiter || onViewBill) && (
          <div className="flex items-center gap-1.5 overflow-x-auto scrollbar-hide">
            {onCallWaiter && (
              <button
                type="button"
                onClick={onCallWaiter}
                className="px-2.5 py-1 rounded-full bg-white/15 hover:bg-white/25 border border-white/20 text-[11px] font-bold text-white flex items-center gap-1 whitespace-nowrap shrink-0"
              >
                <BellRing className="w-3 h-3 text-emerald-300" />
                <span>{entityType === "room" ? t.roomServiceLabel : t.waiter}</span>
              </button>
            )}
            {onViewBill && (
              <button
                type="button"
                onClick={onViewBill}
                className="px-2.5 py-1 rounded-full bg-[#ea580c] hover:bg-[#c2410c] text-[11px] font-bold text-white flex items-center gap-1 whitespace-nowrap shrink-0"
                style={{ color: "#ffffff" }}
              >
                <Receipt className="w-3 h-3" />
                <span>
                  {t.bill} {activeOrdersCount > 0 ? `(${activeOrdersCount})` : ""}
                </span>
              </button>
            )}
          </div>
        )}
      </div>

      {/* Zero-Overlap Sticky Controls Bar */}
      <div
        className={`sticky top-0 z-30 -mx-4 px-4 pt-2.5 pb-2.5 space-y-2.5 border-b ${theme.stickyBg} ${theme.border} shadow-sm`}
      >
        {/* Multi-Menu Type Tabs */}
        {availableMenuTypes.length > 1 && (
          <div className="flex items-center gap-1.5 overflow-x-auto scrollbar-hide">
            {availableMenuTypes.map((mt) => {
              const active = selectedMenuType === mt;
              return (
                <button
                  key={mt}
                  type="button"
                  onClick={() => {
                    setSelectedMenuType(mt);
                    setSelectedCategory("All");
                  }}
                  className={`px-3.5 py-1.5 rounded-2xl text-xs font-extrabold whitespace-nowrap transition-all ${
                    active ? theme.pillActive : theme.pillInactive
                  }`}
                >
                  {getMenuTypeLabel(mt)}
                </button>
              );
            })}
          </div>
        )}

        {/* Search + Veg-Only Toggle */}
        <div className="flex items-center gap-2">
          <div className="relative flex-1 min-w-0">
            <Search className={`absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 ${theme.textMuted}`} />
            <Input
              type="text"
              placeholder={t.searchPlaceholder}
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
              className={`pl-9 pr-8 h-9 rounded-2xl text-xs ${theme.inputBg}`}
            />
            {searchTerm && (
              <button
                type="button"
                onClick={() => setSearchTerm("")}
                className={`absolute right-2.5 top-1/2 -translate-y-1/2 ${theme.textMuted}`}
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          <button
            type="button"
            onClick={handleToggleVegOnly}
            aria-pressed={vegOnly}
            className={`h-9 px-2.5 rounded-2xl text-xs font-extrabold whitespace-nowrap flex items-center gap-1 border transition-all shrink-0 ${
              vegOnly
                ? "bg-emerald-600 text-white border-emerald-600 shadow-sm"
                : `${theme.surface} ${theme.border} ${theme.textSecondary}`
            }`}
          >
            <Leaf className="w-3.5 h-3.5" />
            <span>{t.vegOnly}</span>
          </button>

          {/* QSR Grid / List Toggle */}
          <div className={`inline-flex rounded-2xl p-0.5 border ${theme.border} ${theme.surface} shrink-0`}>
            <button
              type="button"
              onClick={() => setMenuLayout("grid")}
              aria-label="Grid view"
              className={`p-1.5 rounded-xl transition-all ${
                menuLayout === "grid" ? theme.pillActive : theme.textMuted
              }`}
            >
              <LayoutGrid className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              onClick={() => setMenuLayout("list")}
              aria-label="List view"
              className={`p-1.5 rounded-xl transition-all ${
                menuLayout === "list" ? theme.pillActive : theme.textMuted
              }`}
            >
              <List className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>

        {/* Dietary Tag Pills */}
        <div className="flex items-center gap-1.5 overflow-x-auto scrollbar-hide">
          {tagOptions.map((opt) => {
            const Icon = opt.icon;
            const active = tagFilter === opt.id;
            return (
              <button
                key={opt.id}
                type="button"
                onClick={() =>
                  setTagFilter(active && opt.id !== "all" ? "all" : opt.id)
                }
                className={`px-2.5 py-1 rounded-xl text-[11px] font-bold whitespace-nowrap flex items-center gap-1 transition-all shrink-0 ${
                  active ? theme.pillActive : theme.pillInactive
                }`}
              >
                {Icon && <Icon className="w-3 h-3" />}
                <span>{opt.label}</span>
              </button>
            );
          })}
        </div>

        {/* Sticky Horizontal Category Pills */}
        {categories.length > 1 && (
          <div className="flex items-center gap-1.5 overflow-x-auto scrollbar-hide pt-0.5">
            {categories.map((category) => {
              const active = selectedCategory === category.name;
              return (
                <button
                  key={category.name}
                  type="button"
                  onClick={() => setSelectedCategory(category.name)}
                  className={`px-3 py-1 rounded-full text-xs font-bold whitespace-nowrap transition-all shrink-0 ${
                    active ? theme.pillActive : theme.pillInactive
                  }`}
                >
                  {category.name === "All" ? t.all : category.name} ({category.count})
                </button>
              );
            })}
          </div>
        )}
      </div>

      {/* Menu Item Grid */}
      {isClosedTimeWindow ? (
        <div
          className={`text-center py-12 ${theme.surface} rounded-3xl border border-dashed ${theme.border} p-6 space-y-2`}
        >
          <Clock className={`w-9 h-9 ${theme.accentText} mx-auto`} />
          <p className={`text-sm font-bold ${theme.textPrimary}`}>
            {t.menuClosedWindow}
          </p>
          <p className={`text-xs ${theme.textMuted}`}>
            {menuTypeItemsInfo.closedWindows.join(" • ")}
          </p>
        </div>
      ) : filteredItems.length === 0 ? (
        <div
          className={`text-center py-12 ${theme.surface} rounded-3xl border border-dashed ${theme.border} p-6`}
        >
          <UtensilsCrossed className={`w-10 h-10 ${theme.textMuted} mx-auto mb-2 opacity-60`} />
          <p className={`text-xs font-bold ${theme.textSecondary}`}>
            {t.noItemsMatch}
          </p>
          <Button
            variant="link"
            size="sm"
            onClick={() => {
              setSearchTerm("");
              setSelectedCategory("All");
              setVegOnly(false);
              setTagFilter("all");
            }}
            className={`${theme.accentText} text-xs font-bold mt-1`}
          >
            {t.resetFilters}
          </Button>
        </div>
      ) : menuLayout === "grid" ? (
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5 pt-1">
          {filteredItems.map((item) => (
            <MenuItemCard
              key={item.id}
              item={item}
              theme={theme}
              lang={lang}
              layout="grid"
              onCustomize={onCustomize}
            />
          ))}
        </div>
      ) : (
        <div className="space-y-4 pt-1">
          {Array.from(
            filteredItems.reduce((acc, item) => {
              const key = item.category || "Other";
              const list = acc.get(key) || [];
              list.push(item);
              acc.set(key, list);
              return acc;
            }, new Map<string, CustomerMenuItem[]>()),
          ).map(([catName, catItems]) => (
            <div key={catName} className="space-y-1.5">
              <div className="flex items-center justify-between px-1">
                <span className={`text-[11px] font-extrabold uppercase tracking-wider ${theme.textMuted}`}>
                  {catName}
                </span>
                <span className={`text-[10px] font-semibold ${theme.textMuted}`}>
                  {catItems.length}
                </span>
              </div>
              <div className={`rounded-2xl border ${theme.border} ${theme.surface} shadow-sm overflow-hidden divide-y divide-slate-200/70 dark:divide-slate-800/80`}>
                {catItems.map((item) => (
                  <MenuItemCard
                    key={item.id}
                    item={item}
                    theme={theme}
                    lang={lang}
                    layout="list"
                    embedded={true}
                    onCustomize={onCustomize}
                  />
                ))}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
};
