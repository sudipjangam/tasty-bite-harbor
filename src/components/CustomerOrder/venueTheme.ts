import type { GuestLang } from "./venueI18n";

export type ThemePresetId =
  | "noir_brass"
  | "ivory_olive"
  | "terracotta"
  | "coastal_blue"
  | "wine_rosegold"
  | "classic_amber";

export interface VenueConfig {
  hero_image_url?: string | null;
  tagline?: string | null;
  gallery_urls?: string[] | null;
  amenities?: string[] | null;
  booking_url?: string | null;
  theme_preset?: ThemePresetId | string | null;
  enabled_languages?: GuestLang[] | string[] | null;
  venue_landing_first?: boolean | null;
}

export interface VenueSocialMedia {
  google_review_url?: string | null;
  instagram_url?: string | null;
  facebook_url?: string | null;
  [key: string]: unknown;
}

export interface DayScheduleEntry {
  location?: string;
  link?: string;
  startTime?: string;
  endTime?: string;
  open?: string;
  close?: string;
  closed?: boolean;
}

export interface VenueRestaurantInfo {
  id: string;
  name: string;
  logo_url?: string | null;
  description?: string | null;
  phone?: string | null;
  whatsapp_phone_number?: string | null;
  address?: string | null;
  website?: string | null;
  current_location_link?: string | null;
  operating_hours?: Record<string, unknown> | string | null;
  weekly_schedule?: Record<string, DayScheduleEntry> | null;
  social_media?: VenueSocialMedia | null;
  rating?: number | null;
  total_reviews?: number | null;
  cuisine_types?: string[] | null;
  qr_service_charge_percent?: number | null;
  qr_payment_required?: boolean | null;
}

export interface VenueCategory {
  id?: string;
  name: string;
  menu_type?: string | null;
  active_start_time?: string | null;
  active_end_time?: string | null;
}

export interface VenueThemeTokens {
  id: ThemePresetId;
  label: string;
  isDark: boolean;
  pageBg: string;
  surface: string;
  surfaceElevated: string;
  surfaceMuted: string;
  border: string;
  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  accentBg: string;
  accentHoverBg: string;
  accentText: string;
  accentBorder: string;
  accentSoftBg: string;
  ctaGradient: string;
  pillActive: string;
  pillInactive: string;
  headerBg: string;
  stickyBg: string;
  inputBg: string;
  heroFallbackBg: string;
  cssVars: Record<string, string>;
}

export const VENUE_THEMES: Record<ThemePresetId, VenueThemeTokens> = {
  noir_brass: {
    id: "noir_brass",
    label: "Noir & Brass",
    isDark: true,
    pageBg: "bg-[#0D0D10] text-[#F5EFE6]",
    surface: "bg-[#16161B] text-[#F5EFE6]",
    surfaceElevated: "bg-[#1E1E25] text-[#F5EFE6]",
    surfaceMuted: "bg-[#22222A]",
    border: "border-[#2D2A24]",
    textPrimary: "text-[#F7F1E5]",
    textSecondary: "text-[#D4CBB8]",
    textMuted: "text-[#9A9182]",
    accentBg: "bg-[#C89D3C] text-[#11100C]",
    accentHoverBg: "hover:bg-[#D8AD4A]",
    accentText: "text-[#E2BA5A]",
    accentBorder: "border-[#C89D3C]/40",
    accentSoftBg: "bg-[#C89D3C]/15",
    ctaGradient:
      "bg-gradient-to-r from-[#C89D3C] via-[#DFB759] to-[#B5892A] text-[#12100B] hover:brightness-105 shadow-lg shadow-[#C89D3C]/20",
    pillActive: "bg-[#C89D3C] text-[#11100C] shadow-sm shadow-[#C89D3C]/30",
    pillInactive: "bg-[#1E1E25] text-[#C8BFA8] hover:bg-[#282832] border border-[#2F2C25]",
    headerBg: "bg-gradient-to-r from-[#17161B] via-[#1C1A1F] to-[#111115] border-[#2E2A22]",
    stickyBg: "bg-[#0D0D10]/95 backdrop-blur-xl border-[#2A2720]",
    inputBg: "bg-[#1A1A21] border-[#322F28] text-[#F7F1E5] placeholder:text-[#7E7668]",
    heroFallbackBg: "bg-gradient-to-br from-[#1C1914] via-[#141318] to-[#0B0B0E]",
    cssVars: {
      "--venue-bg": "#0D0D10",
      "--venue-surface": "#16161B",
      "--venue-accent": "#C89D3C",
      "--venue-accent-fg": "#11100C",
      "--venue-text": "#F7F1E5",
      "--venue-muted": "#9A9182",
      "--venue-border": "#2D2A24",
    },
  },
  ivory_olive: {
    id: "ivory_olive",
    label: "Ivory & Olive",
    isDark: false,
    pageBg: "bg-[#F9F6EE] text-[#1E2417]",
    surface: "bg-white text-[#1E2417]",
    surfaceElevated: "bg-[#FDFBF5] text-[#1E2417]",
    surfaceMuted: "bg-[#F1EDE0]",
    border: "border-[#E3DEC9]",
    textPrimary: "text-[#1E2417]",
    textSecondary: "text-[#424B36]",
    textMuted: "text-[#6F7862]",
    accentBg: "bg-[#4A5D23] text-white",
    accentHoverBg: "hover:bg-[#3C4D1B]",
    accentText: "text-[#4A5D23]",
    accentBorder: "border-[#4A5D23]/30",
    accentSoftBg: "bg-[#4A5D23]/10",
    ctaGradient:
      "bg-gradient-to-r from-[#4A5D23] via-[#5B702D] to-[#3E4F1D] text-white hover:brightness-105 shadow-lg shadow-[#4A5D23]/25",
    pillActive: "bg-[#4A5D23] text-white shadow-sm shadow-[#4A5D23]/25",
    pillInactive: "bg-[#EFECE0] text-[#424B36] hover:bg-[#E5E0CE] border border-[#DDD7C3]",
    headerBg: "bg-gradient-to-r from-[#283314] via-[#34421B] to-[#1E270F] text-white border-[#3B4A20]",
    stickyBg: "bg-[#F9F6EE]/95 backdrop-blur-xl border-[#E3DEC9]",
    inputBg: "bg-white border-[#DDD7C3] text-[#1E2417] placeholder:text-[#868E79]",
    heroFallbackBg: "bg-gradient-to-br from-[#34421B] via-[#263113] to-[#18200B]",
    cssVars: {
      "--venue-bg": "#F9F6EE",
      "--venue-surface": "#FFFFFF",
      "--venue-accent": "#4A5D23",
      "--venue-accent-fg": "#FFFFFF",
      "--venue-text": "#1E2417",
      "--venue-muted": "#6F7862",
      "--venue-border": "#E3DEC9",
    },
  },
  terracotta: {
    id: "terracotta",
    label: "Terracotta Clay",
    isDark: false,
    pageBg: "bg-[#FDF6F0] text-[#2A1810]",
    surface: "bg-white text-[#2A1810]",
    surfaceElevated: "bg-[#FFF9F4] text-[#2A1810]",
    surfaceMuted: "bg-[#F7EAE0]",
    border: "border-[#EDD8C8]",
    textPrimary: "text-[#2A1810]",
    textSecondary: "text-[#5C3A2B]",
    textMuted: "text-[#8A6554]",
    accentBg: "bg-[#C2542D] text-white",
    accentHoverBg: "hover:bg-[#A94522]",
    accentText: "text-[#C2542D]",
    accentBorder: "border-[#C2542D]/30",
    accentSoftBg: "bg-[#C2542D]/10",
    ctaGradient:
      "bg-gradient-to-r from-[#C2542D] via-[#D46239] to-[#B04622] text-white hover:brightness-105 shadow-lg shadow-[#C2542D]/25",
    pillActive: "bg-[#C2542D] text-white shadow-sm shadow-[#C2542D]/25",
    pillInactive: "bg-[#F5E7DC] text-[#5C3A2B] hover:bg-[#EDD9CA] border border-[#E6CEBC]",
    headerBg: "bg-gradient-to-r from-[#4A2013] via-[#632C1A] to-[#3A170D] text-white border-[#723622]",
    stickyBg: "bg-[#FDF6F0]/95 backdrop-blur-xl border-[#EDD8C8]",
    inputBg: "bg-white border-[#E6CEBC] text-[#2A1810] placeholder:text-[#9D7868]",
    heroFallbackBg: "bg-gradient-to-br from-[#6B2D19] via-[#4A1E11] to-[#2B1008]",
    cssVars: {
      "--venue-bg": "#FDF6F0",
      "--venue-surface": "#FFFFFF",
      "--venue-accent": "#C2542D",
      "--venue-accent-fg": "#FFFFFF",
      "--venue-text": "#2A1810",
      "--venue-muted": "#8A6554",
      "--venue-border": "#EDD8C8",
    },
  },
  coastal_blue: {
    id: "coastal_blue",
    label: "Coastal Blue",
    isDark: false,
    pageBg: "bg-[#F3F8FC] text-[#0F2438]",
    surface: "bg-white text-[#0F2438]",
    surfaceElevated: "bg-[#F8FBFE] text-[#0F2438]",
    surfaceMuted: "bg-[#E6EFF7]",
    border: "border-[#D4E2EF]",
    textPrimary: "text-[#0F2438]",
    textSecondary: "text-[#2E4D6B]",
    textMuted: "text-[#5E7B96]",
    accentBg: "bg-[#156091] text-white",
    accentHoverBg: "hover:bg-[#104D75]",
    accentText: "text-[#156091]",
    accentBorder: "border-[#156091]/30",
    accentSoftBg: "bg-[#156091]/10",
    ctaGradient:
      "bg-gradient-to-r from-[#156091] via-[#1C74AD] to-[#0E4D78] text-white hover:brightness-105 shadow-lg shadow-[#156091]/25",
    pillActive: "bg-[#156091] text-white shadow-sm shadow-[#156091]/25",
    pillInactive: "bg-[#E7F0F8] text-[#2E4D6B] hover:bg-[#DAE7F3] border border-[#CCDDED]",
    headerBg: "bg-gradient-to-r from-[#0E314D] via-[#134267] to-[#092338] text-white border-[#1A517B]",
    stickyBg: "bg-[#F3F8FC]/95 backdrop-blur-xl border-[#D4E2EF]",
    inputBg: "bg-white border-[#CCDDED] text-[#0F2438] placeholder:text-[#748FA8]",
    heroFallbackBg: "bg-gradient-to-br from-[#134267] via-[#0D2E49] to-[#071B2C]",
    cssVars: {
      "--venue-bg": "#F3F8FC",
      "--venue-surface": "#FFFFFF",
      "--venue-accent": "#156091",
      "--venue-accent-fg": "#FFFFFF",
      "--venue-text": "#0F2438",
      "--venue-muted": "#5E7B96",
      "--venue-border": "#D4E2EF",
    },
  },
  wine_rosegold: {
    id: "wine_rosegold",
    label: "Wine & Rose Gold",
    isDark: true,
    pageBg: "bg-[#170B10] text-[#FBF2F0]",
    surface: "bg-[#221118] text-[#FBF2F0]",
    surfaceElevated: "bg-[#2C1620] text-[#FBF2F0]",
    surfaceMuted: "bg-[#351B27]",
    border: "border-[#4A2635]",
    textPrimary: "text-[#FDF5F3]",
    textSecondary: "text-[#E5C8C3]",
    textMuted: "text-[#B48E8A]",
    accentBg: "bg-[#DDA096] text-[#1D0D13]",
    accentHoverBg: "hover:bg-[#E7B1A8]",
    accentText: "text-[#E7AEA4]",
    accentBorder: "border-[#DDA096]/40",
    accentSoftBg: "bg-[#DDA096]/15",
    ctaGradient:
      "bg-gradient-to-r from-[#D99B91] via-[#E8B2A9] to-[#C88479] text-[#1B0B11] hover:brightness-105 shadow-lg shadow-[#D99B91]/20",
    pillActive: "bg-[#DDA096] text-[#1D0D13] shadow-sm shadow-[#DDA096]/30",
    pillInactive: "bg-[#2A151E] text-[#E1C4BF] hover:bg-[#371C28] border border-[#492534]",
    headerBg: "bg-gradient-to-r from-[#2B121B] via-[#3A1724] to-[#1D0B12] border-[#4E2535]",
    stickyBg: "bg-[#170B10]/95 backdrop-blur-xl border-[#42212E]",
    inputBg: "bg-[#27131B] border-[#4A2635] text-[#FDF5F3] placeholder:text-[#9A7470]",
    heroFallbackBg: "bg-gradient-to-br from-[#3E1725] via-[#260E17] to-[#12060B]",
    cssVars: {
      "--venue-bg": "#170B10",
      "--venue-surface": "#221118",
      "--venue-accent": "#DDA096",
      "--venue-accent-fg": "#1D0D13",
      "--venue-text": "#FDF5F3",
      "--venue-muted": "#B48E8A",
      "--venue-border": "#4A2635",
    },
  },
  classic_amber: {
    id: "classic_amber",
    label: "Classic Amber",
    isDark: false,
    pageBg: "bg-[#FAF8F5] text-stone-900",
    surface: "bg-white text-stone-900",
    surfaceElevated: "bg-stone-50 text-stone-900",
    surfaceMuted: "bg-stone-100",
    border: "border-stone-200/80",
    textPrimary: "text-stone-900",
    textSecondary: "text-stone-700",
    textMuted: "text-stone-500",
    accentBg: "bg-amber-500 text-white",
    accentHoverBg: "hover:bg-amber-600",
    accentText: "text-amber-600",
    accentBorder: "border-amber-500/35",
    accentSoftBg: "bg-amber-500/10",
    ctaGradient:
      "bg-gradient-to-r from-amber-500 via-orange-500 to-amber-600 hover:from-amber-600 hover:to-orange-600 text-white shadow-lg shadow-orange-900/20",
    pillActive: "bg-amber-500 text-white shadow-sm shadow-amber-500/30",
    pillInactive: "bg-stone-100 text-stone-700 hover:bg-stone-200 border border-stone-200",
    headerBg: "bg-gradient-to-r from-stone-900 via-stone-800 to-black text-white border-stone-800",
    stickyBg: "bg-[#FAF8F5]/95 backdrop-blur-xl border-stone-200",
    inputBg: "bg-white border-stone-200 text-stone-900 placeholder:text-stone-400",
    heroFallbackBg: "bg-gradient-to-b from-stone-900 via-stone-800 to-stone-950",
    cssVars: {
      "--venue-bg": "#FAF8F5",
      "--venue-surface": "#FFFFFF",
      "--venue-accent": "#F59E0B",
      "--venue-accent-fg": "#FFFFFF",
      "--venue-text": "#1C1917",
      "--venue-muted": "#78716C",
      "--venue-border": "#E7E5E4",
    },
  },
};

export function resolveVenueTheme(preset?: string | null): VenueThemeTokens {
  if (preset && preset in VENUE_THEMES) {
    return VENUE_THEMES[preset as ThemePresetId];
  }
  return VENUE_THEMES.classic_amber;
}
