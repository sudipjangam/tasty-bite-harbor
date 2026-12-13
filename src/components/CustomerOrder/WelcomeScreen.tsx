import React, { useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent } from "@/components/ui/card";
import {
  Dialog,
  DialogContent,
  DialogTitle,
} from "@/components/ui/dialog";
import {
  Utensils,
  Receipt,
  BellRing,
  ArrowRight,
  Clock,
  Phone,
  MessageCircle,
  MapPin,
  Star,
  Globe,
  UserPlus,
  CalendarCheck,
  Instagram,
  ChevronDown,
  ChevronUp,
  ChevronLeft,
  ChevronRight,
  Wifi,
  Car,
  Music,
  Wind,
  Sparkles,
  Check,
  ExternalLink,
  Image as ImageIcon,
} from "lucide-react";
import {
  VenueConfig,
  VenueRestaurantInfo,
  VenueThemeTokens,
  DayScheduleEntry,
} from "./venueTheme";
import {
  GuestLang,
  LANGUAGE_LABELS,
  getGuestTranslations,
} from "./venueI18n";
import {
  downloadVCard,
  formatDirectionsUrl,
  formatWhatsAppUrl,
  normalizeExternalUrl,
} from "./venueAnalytics";

interface WelcomeScreenProps {
  restaurant: VenueRestaurantInfo;
  venueConfig: VenueConfig;
  theme: VenueThemeTokens;
  lang: GuestLang;
  enabledLanguages: GuestLang[];
  onChangeLang: (lang: GuestLang) => void;
  tableName: string;
  entityType?: "table" | "room";
  activeOrdersCount: number;
  runningTotal: number;
  hasActiveTracker?: boolean;
  onStartOrder: () => void;
  onViewBill: () => void;
  onCallWaiter: () => void;
  onTrackLatestOrder?: () => void;
  onTrackClick?: (target: string) => void;
}

const WEEKDAYS = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

function getAmenityIcon(label: string) {
  const lower = label.toLowerCase();
  if (lower.includes("wifi") || lower.includes("wi-fi")) return Wifi;
  if (lower.includes("park") || lower.includes("valet")) return Car;
  if (lower.includes("music") || lower.includes("live")) return Music;
  if (lower.includes("ac") || lower.includes("air") || lower.includes("cool"))
    return Wind;
  return Sparkles;
}

function parseTimeToMinutes(raw?: string): number | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  const match = trimmed.match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/i);
  if (!match) return null;
  let hours = parseInt(match[1], 10);
  const mins = parseInt(match[2], 10);
  const meridiem = match[3]?.toUpperCase();
  if (meridiem === "PM" && hours < 12) hours += 12;
  if (meridiem === "AM" && hours === 12) hours = 0;
  return hours * 60 + mins;
}

function formatTime12h(raw?: string): string {
  if (!raw) return "";
  const mins = parseTimeToMinutes(raw);
  if (mins === null) return raw;
  const h24 = Math.floor(mins / 60) % 24;
  const m = mins % 60;
  const suffix = h24 >= 12 ? "PM" : "AM";
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return `${h12}:${String(m).padStart(2, "0")} ${suffix}`;
}

export const WelcomeScreen: React.FC<WelcomeScreenProps> = ({
  restaurant,
  venueConfig,
  theme,
  lang,
  enabledLanguages,
  onChangeLang,
  tableName,
  entityType = "table",
  activeOrdersCount,
  runningTotal,
  hasActiveTracker = false,
  onStartOrder,
  onViewBill,
  onCallWaiter,
  onTrackLatestOrder,
  onTrackClick,
}) => {
  const t = getGuestTranslations(lang);
  const isRunningOrder = activeOrdersCount > 0;
  const [hoursExpanded, setHoursExpanded] = useState(false);
  const [contactSaved, setContactSaved] = useState(false);
  const [lightboxIndex, setLightboxIndex] = useState<number | null>(null);
  const [heroImgFailed, setHeroImgFailed] = useState(false);

  const social = restaurant.social_media || {};
  const googleReviewUrl = normalizeExternalUrl(social.google_review_url);
  const instagramUrl = normalizeExternalUrl(social.instagram_url);
  const websiteUrl = normalizeExternalUrl(restaurant.website);
  const whatsappUrl = formatWhatsAppUrl(
    restaurant.whatsapp_phone_number || restaurant.phone,
  );
  const directionsUrl = formatDirectionsUrl(
    restaurant.current_location_link,
    restaurant.address,
    restaurant.name,
  );
  const bookingUrl = normalizeExternalUrl(venueConfig.booking_url);
  const phoneHref = restaurant.phone
    ? `tel:${restaurant.phone.replace(/\s+/g, "")}`
    : null;

  const galleryUrls = useMemo(
    () =>
      (venueConfig.gallery_urls || []).filter(
        (u): u is string => typeof u === "string" && u.trim().length > 0,
      ),
    [venueConfig.gallery_urls],
  );

  const amenities = useMemo(
    () =>
      (venueConfig.amenities || []).filter(
        (a): a is string => typeof a === "string" && a.trim().length > 0,
      ),
    [venueConfig.amenities],
  );

  // Resolve opening hours from weekly_schedule or operating_hours
  const hoursInfo = useMemo(() => {
    const now = new Date();
    const todayName = WEEKDAYS[(now.getDay() + 6) % 7];
    const nowMinutes = now.getHours() * 60 + now.getMinutes();

    const rows: { day: string; label: string; isToday: boolean; isOpenNow?: boolean }[] = [];

    if (
      restaurant.weekly_schedule &&
      typeof restaurant.weekly_schedule === "object" &&
      Object.keys(restaurant.weekly_schedule).length > 0
    ) {
      for (const day of WEEKDAYS) {
        const entry = (restaurant.weekly_schedule as Record<string, DayScheduleEntry>)[day] ||
          (restaurant.weekly_schedule as Record<string, DayScheduleEntry>)[day.toLowerCase()];
        const isToday = day === todayName;
        if (!entry || entry.closed) {
          rows.push({ day, label: t.closed, isToday, isOpenNow: isToday ? false : undefined });
          continue;
        }
        const start = entry.startTime || entry.open;
        const end = entry.endTime || entry.close;
        if (start && end) {
          const sMin = parseTimeToMinutes(start);
          const eMin = parseTimeToMinutes(end);
          let openNow: boolean | undefined;
          if (isToday && sMin !== null && eMin !== null) {
            openNow =
              sMin <= eMin
                ? nowMinutes >= sMin && nowMinutes <= eMin
                : nowMinutes >= sMin || nowMinutes <= eMin;
          }
          rows.push({
            day,
            label: `${formatTime12h(start)} – ${formatTime12h(end)}`,
            isToday,
            isOpenNow: openNow,
          });
        }
      }
    } else if (restaurant.operating_hours) {
      if (typeof restaurant.operating_hours === "string") {
        return {
          summary: restaurant.operating_hours,
          rows: [],
          isOpenNow: undefined as boolean | undefined,
        };
      }
      if (typeof restaurant.operating_hours === "object") {
        const oh = restaurant.operating_hours as Record<string, unknown>;
        if (typeof oh.open === "string" && typeof oh.close === "string") {
          const sMin = parseTimeToMinutes(oh.open);
          const eMin = parseTimeToMinutes(oh.close);
          const openNow =
            sMin !== null && eMin !== null
              ? sMin <= eMin
                ? nowMinutes >= sMin && nowMinutes <= eMin
                : nowMinutes >= sMin || nowMinutes <= eMin
              : undefined;
          return {
            summary: `${formatTime12h(oh.open)} – ${formatTime12h(oh.close)}`,
            rows: [],
            isOpenNow: openNow,
          };
        }
        for (const day of WEEKDAYS) {
          const val = oh[day] ?? oh[day.toLowerCase()] ?? oh[day.slice(0, 3).toLowerCase()];
          if (typeof val === "string" && val.trim()) {
            rows.push({ day, label: val, isToday: day === todayName });
          } else if (val && typeof val === "object") {
            const dVal = val as DayScheduleEntry;
            const start = dVal.startTime || dVal.open;
            const end = dVal.endTime || dVal.close;
            rows.push({
              day,
              label:
                dVal.closed || !start || !end
                  ? t.closed
                  : `${formatTime12h(start)} – ${formatTime12h(end)}`,
              isToday: day === todayName,
            });
          }
        }
      }
    }

    const todayRow = rows.find((r) => r.isToday);
    return {
      summary: todayRow?.label || rows[0]?.label || "",
      rows,
      isOpenNow: todayRow?.isOpenNow,
    };
  }, [restaurant.weekly_schedule, restaurant.operating_hours, t.closed]);

  const handleSaveContact = () => {
    onTrackClick?.("save_contact");
    const ok = downloadVCard(restaurant);
    if (ok) {
      setContactSaved(true);
      setTimeout(() => setContactSaved(false), 2500);
    }
  };

  const quickActions = [
    phoneHref && {
      key: "call",
      label: t.call,
      href: phoneHref,
      icon: Phone,
      external: false,
    },
    whatsappUrl && {
      key: "whatsapp",
      label: t.whatsapp,
      href: whatsappUrl,
      icon: MessageCircle,
      external: true,
    },
    directionsUrl && {
      key: "directions",
      label: t.directions,
      href: directionsUrl,
      icon: MapPin,
      external: true,
    },
    googleReviewUrl && {
      key: "google_review",
      label: t.review,
      href: googleReviewUrl,
      icon: Star,
      external: true,
    },
    websiteUrl && {
      key: "website",
      label: t.website,
      href: websiteUrl,
      icon: Globe,
      external: true,
    },
  ].filter(Boolean) as {
    key: string;
    label: string;
    href: string;
    icon: React.FC<{ className?: string }>;
    external: boolean;
  }[];

  const hasHeroImage = Boolean(venueConfig.hero_image_url && !heroImgFailed);

  return (
    <div
      className={`min-h-screen ${theme.pageBg} flex flex-col pb-[calc(1.5rem+env(safe-area-inset-bottom))]`}
      style={theme.cssVars as React.CSSProperties}
    >
      {/* Hero Banner */}
      <div className={`relative w-full overflow-hidden ${theme.heroFallbackBg}`}>
        {hasHeroImage && (
          <img
            src={venueConfig.hero_image_url!}
            alt={restaurant.name}
            onError={() => setHeroImgFailed(true)}
            className="absolute inset-0 w-full h-full object-cover"
          />
        )}
        <div
          className={`absolute inset-0 ${
            hasHeroImage
              ? "bg-gradient-to-b from-black/65 via-black/45 to-black/85"
              : "bg-gradient-to-b from-black/25 via-transparent to-black/55"
          }`}
        />

        <div className="relative z-10 max-w-2xl mx-auto px-4 pt-[calc(0.85rem+env(safe-area-inset-top))] pb-7 text-white space-y-6">
          {/* Top Utility Bar: Table Pill + Language Switcher */}
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <Badge className="bg-emerald-500/20 text-emerald-200 border border-emerald-400/40 px-3 py-1.5 rounded-full flex items-center gap-1.5 backdrop-blur-md">
              <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse" />
              <span className="text-xs font-bold">
                {entityType === "room" ? t.room : t.table} {tableName}
              </span>
            </Badge>

            {enabledLanguages.length > 1 && (
              <div className="inline-flex items-center rounded-full bg-black/45 backdrop-blur-md p-0.5 border border-white/15">
                {enabledLanguages.map((code) => {
                  const active = lang === code;
                  return (
                    <button
                      key={code}
                      type="button"
                      onClick={() => onChangeLang(code)}
                      className={`px-2.5 py-1 rounded-full text-[11px] font-bold transition-all ${
                        active
                          ? "bg-white text-stone-900 shadow-sm"
                          : "text-white/80 hover:text-white"
                      }`}
                    >
                      {LANGUAGE_LABELS[code]?.short || code.toUpperCase()}
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          {/* Venue Identity */}
          <div className="flex items-end gap-3.5 pt-2">
            {restaurant.logo_url ? (
              <img
                src={restaurant.logo_url}
                alt={restaurant.name}
                className="w-16 h-16 sm:w-20 sm:h-20 rounded-2xl object-cover border-2 border-white/30 shadow-xl shrink-0 bg-white/10"
              />
            ) : (
              <div
                className={`w-16 h-16 sm:w-20 sm:h-20 rounded-2xl ${theme.ctaGradient} flex items-center justify-center font-black text-2xl shadow-xl shrink-0 border border-white/20`}
              >
                {restaurant.name.charAt(0) || "V"}
              </div>
            )}

            <div className="min-w-0 flex-1 space-y-1">
              <p className="text-[11px] font-bold uppercase tracking-widest text-white/75">
                {t.welcomeTo}
              </p>
              <h1 className="text-2xl sm:text-3xl font-black tracking-tight text-white leading-tight break-words">
                {restaurant.name}
              </h1>
              {(venueConfig.tagline || (restaurant.cuisine_types && restaurant.cuisine_types.length > 0)) && (
                <p className="text-xs sm:text-sm text-white/85 font-medium line-clamp-2">
                  {venueConfig.tagline || restaurant.cuisine_types?.join(" • ")}
                </p>
              )}
              {restaurant.address && (
                <p className="text-[11px] text-white/70 flex items-center gap-1 pt-0.5 line-clamp-1">
                  <MapPin className="w-3 h-3 shrink-0" />
                  <span className="truncate">{restaurant.address}</span>
                </p>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Main Content Container */}
      <div className="max-w-2xl mx-auto w-full px-4 -mt-3 relative z-20 space-y-4">
        {/* Primary Action Card */}
        <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-xl overflow-hidden`}>
          <CardContent className="p-4 sm:p-5 space-y-3">
            {/* Running Order Banner */}
            {isRunningOrder && (
              <div className={`rounded-2xl p-3.5 border ${theme.accentBorder} ${theme.accentSoftBg} flex items-center justify-between gap-3`}>
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <Clock className={`w-3.5 h-3.5 ${theme.accentText} shrink-0`} />
                    <span className={`text-[11px] font-extrabold uppercase tracking-wider ${theme.accentText}`}>
                      {t.runningOrder}
                    </span>
                  </div>
                  <p className={`text-xs ${theme.textSecondary} mt-0.5`}>
                    {activeOrdersCount}{" "}
                    {activeOrdersCount === 1 ? t.orderSingular : t.orderPlural} •{" "}
                    <span className={`font-black ${theme.textPrimary}`}>
                      ₹{runningTotal.toFixed(2)}
                    </span>
                  </p>
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  {hasActiveTracker && onTrackLatestOrder && (
                    <Button
                      size="sm"
                      variant="outline"
                      onClick={onTrackLatestOrder}
                      className={`h-8 px-2.5 rounded-xl text-[11px] font-bold ${theme.border} ${theme.surface}`}
                    >
                      {t.trackOrder}
                    </Button>
                  )}
                  <Button
                    size="sm"
                    onClick={onViewBill}
                    className={`h-8 px-3 rounded-xl text-[11px] font-bold ${theme.accentBg} ${theme.accentHoverBg}`}
                  >
                    <Receipt className="w-3.5 h-3.5 mr-1" />
                    {t.viewBill}
                  </Button>
                </div>
              </div>
            )}

            {/* Main CTA */}
            <Button
              onClick={() => {
                onTrackClick?.("order_food");
                onStartOrder();
              }}
              size="lg"
              className={`w-full ${theme.ctaGradient} font-extrabold text-sm sm:text-base py-6 rounded-2xl flex items-center justify-between px-5 transition-transform active:scale-[0.99]`}
            >
              <span className="flex items-center gap-2.5">
                <Utensils className="w-5 h-5" />
                <span>{isRunningOrder ? t.addMoreItems : t.exploreMenu}</span>
              </span>
              <span className="w-8 h-8 rounded-xl bg-black/15 flex items-center justify-center">
                <ArrowRight className="w-4 h-4" />
              </span>
            </Button>

            {/* Optional Table Booking CTA + In-House Actions */}
            <div className="grid grid-cols-2 gap-2.5">
              <Button
                variant="outline"
                onClick={() => {
                  onTrackClick?.("check_bill");
                  onViewBill();
                }}
                className={`w-full rounded-2xl py-5 text-xs font-bold border ${theme.border} ${theme.surfaceElevated} hover:opacity-90 flex items-center justify-center gap-1.5`}
              >
                <Receipt className={`w-4 h-4 ${theme.accentText}`} />
                {t.checkBill}
              </Button>

              <Button
                variant="outline"
                onClick={() => {
                  onTrackClick?.("call_waiter");
                  onCallWaiter();
                }}
                className={`w-full rounded-2xl py-5 text-xs font-bold border ${theme.border} ${theme.surfaceElevated} hover:opacity-90 flex items-center justify-center gap-1.5`}
              >
                <BellRing className="w-4 h-4 text-emerald-500" />
                {t.callWaiter}
              </Button>
            </div>

            {bookingUrl && (
              <a
                href={bookingUrl}
                target="_blank"
                rel="noopener noreferrer"
                onClick={() => onTrackClick?.("booking")}
                className={`w-full rounded-2xl py-3 px-4 border ${theme.accentBorder} ${theme.accentSoftBg} ${theme.accentText} text-xs font-bold flex items-center justify-center gap-2 hover:opacity-90 transition-opacity`}
              >
                <CalendarCheck className="w-4 h-4" />
                <span>{t.bookTable}</span>
                <ExternalLink className="w-3.5 h-3.5" />
              </a>
            )}
          </CardContent>
        </Card>

        {/* Quick Actions Row + Save Contact */}
        {(quickActions.length > 0 || restaurant.name) && (
          <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
            <CardContent className="p-3.5">
              <div className="flex items-stretch gap-2 overflow-x-auto scrollbar-hide">
                {quickActions.map((act) => {
                  const Icon = act.icon;
                  return (
                    <a
                      key={act.key}
                      href={act.href}
                      target={act.external ? "_blank" : undefined}
                      rel={act.external ? "noopener noreferrer" : undefined}
                      onClick={() => onTrackClick?.(act.key)}
                      className={`flex-1 min-w-[72px] rounded-2xl py-2.5 px-2 border ${theme.border} ${theme.surfaceElevated} flex flex-col items-center justify-center gap-1.5 text-center transition-transform active:scale-95`}
                    >
                      <div className={`w-8 h-8 rounded-xl ${theme.accentSoftBg} ${theme.accentText} flex items-center justify-center`}>
                        <Icon className="w-4 h-4" />
                      </div>
                      <span className={`text-[11px] font-bold ${theme.textSecondary} leading-tight`}>
                        {act.label}
                      </span>
                    </a>
                  );
                })}

                <button
                  type="button"
                  onClick={handleSaveContact}
                  className={`flex-1 min-w-[82px] rounded-2xl py-2.5 px-2 border ${theme.border} ${theme.surfaceElevated} flex flex-col items-center justify-center gap-1.5 text-center transition-transform active:scale-95`}
                >
                  <div
                    className={`w-8 h-8 rounded-xl flex items-center justify-center ${
                      contactSaved
                        ? "bg-emerald-500/20 text-emerald-500"
                        : `${theme.accentSoftBg} ${theme.accentText}`
                    }`}
                  >
                    {contactSaved ? (
                      <Check className="w-4 h-4" />
                    ) : (
                      <UserPlus className="w-4 h-4" />
                    )}
                  </div>
                  <span className={`text-[11px] font-bold ${theme.textSecondary} leading-tight`}>
                    {contactSaved ? t.contactSaved : t.saveContact}
                  </span>
                </button>
              </div>
            </CardContent>
          </Card>
        )}

        {/* About Description */}
        {restaurant.description && (
          <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
            <CardContent className="p-4 space-y-1.5">
              <h2 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted}`}>
                {t.aboutVenue}
              </h2>
              <p className={`text-xs sm:text-sm leading-relaxed ${theme.textSecondary}`}>
                {restaurant.description}
              </p>
            </CardContent>
          </Card>
        )}

        {/* Photo Gallery */}
        {galleryUrls.length > 0 && (
          <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm overflow-hidden`}>
            <CardContent className="p-4 space-y-3">
              <div className="flex items-center justify-between">
                <h2 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted} flex items-center gap-1.5`}>
                  <ImageIcon className={`w-3.5 h-3.5 ${theme.accentText}`} />
                  {t.gallery}
                </h2>
                <span className={`text-[11px] font-semibold ${theme.textMuted}`}>
                  {galleryUrls.length}
                </span>
              </div>

              <div className="flex gap-2.5 overflow-x-auto scrollbar-hide snap-x snap-mandatory pb-1">
                {galleryUrls.map((url, idx) => (
                  <button
                    key={`${url}-${idx}`}
                    type="button"
                    onClick={() => setLightboxIndex(idx)}
                    className="snap-start shrink-0 w-44 sm:w-52 aspect-[4/3] rounded-2xl overflow-hidden border border-black/10 focus:outline-none focus:ring-2 focus:ring-amber-500"
                  >
                    <img
                      src={url}
                      alt={`${restaurant.name} ${idx + 1}`}
                      loading="lazy"
                      className="w-full h-full object-cover hover:scale-105 transition-transform duration-300"
                    />
                  </button>
                ))}
              </div>
            </CardContent>
          </Card>
        )}

        {/* Amenities Chips */}
        {amenities.length > 0 && (
          <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
            <CardContent className="p-4 space-y-2.5">
              <h2 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted}`}>
                {t.amenities}
              </h2>
              <div className="flex flex-wrap gap-2">
                {amenities.map((amenity) => {
                  const Icon = getAmenityIcon(amenity);
                  return (
                    <span
                      key={amenity}
                      className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-semibold border ${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`}
                    >
                      <Icon className={`w-3.5 h-3.5 ${theme.accentText}`} />
                      {amenity}
                    </span>
                  );
                })}
              </div>
            </CardContent>
          </Card>
        )}

        {/* Opening Hours */}
        {(hoursInfo.summary || hoursInfo.rows.length > 0) && (
          <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
            <CardContent className="p-4 space-y-2">
              <button
                type="button"
                onClick={() => hoursInfo.rows.length > 0 && setHoursExpanded((v) => !v)}
                className="w-full flex items-center justify-between gap-2 text-left"
              >
                <div className="flex items-center gap-2.5 min-w-0">
                  <div className={`w-8 h-8 rounded-xl ${theme.accentSoftBg} ${theme.accentText} flex items-center justify-center shrink-0`}>
                    <Clock className="w-4 h-4" />
                  </div>
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <h2 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted}`}>
                        {t.openingHours}
                      </h2>
                      {hoursInfo.isOpenNow !== undefined && (
                        <span
                          className={`text-[10px] font-extrabold px-2 py-0.5 rounded-full ${
                            hoursInfo.isOpenNow
                              ? "bg-emerald-500/15 text-emerald-500"
                              : "bg-rose-500/15 text-rose-500"
                          }`}
                        >
                          {hoursInfo.isOpenNow ? t.openNow : t.closedNow}
                        </span>
                      )}
                    </div>
                    {hoursInfo.summary && (
                      <p className={`text-xs font-bold ${theme.textPrimary} truncate mt-0.5`}>
                        {hoursInfo.rows.length > 0 ? `${t.today}: ` : ""}
                        {hoursInfo.summary}
                      </p>
                    )}
                  </div>
                </div>

                {hoursInfo.rows.length > 0 && (
                  <span className={theme.textMuted}>
                    {hoursExpanded ? (
                      <ChevronUp className="w-4 h-4" />
                    ) : (
                      <ChevronDown className="w-4 h-4" />
                    )}
                  </span>
                )}
              </button>

              {hoursExpanded && hoursInfo.rows.length > 0 && (
                <div className={`pt-2 mt-2 border-t ${theme.border} space-y-1.5`}>
                  {hoursInfo.rows.map((row) => (
                    <div
                      key={row.day}
                      className={`flex items-center justify-between text-xs py-0.5 ${
                        row.isToday ? `font-extrabold ${theme.accentText}` : theme.textSecondary
                      }`}
                    >
                      <span>{row.day}</span>
                      <span>{row.label}</span>
                    </div>
                  ))}
                </div>
              )}
            </CardContent>
          </Card>
        )}

        {/* 5-Star Google Review Card */}
        {googleReviewUrl && (
          <Card className={`${theme.surface} border ${theme.accentBorder} rounded-3xl shadow-sm overflow-hidden`}>
            <CardContent className="p-4 flex items-center justify-between gap-3">
              <div className="space-y-1 min-w-0">
                <div className="flex items-center gap-1">
                  {[1, 2, 3, 4, 5].map((s) => (
                    <Star
                      key={s}
                      className="w-4 h-4 fill-amber-400 text-amber-400"
                    />
                  ))}
                  {restaurant.rating ? (
                    <span className={`ml-1.5 text-xs font-black ${theme.textPrimary}`}>
                      {Number(restaurant.rating).toFixed(1)}
                      {restaurant.total_reviews ? ` (${restaurant.total_reviews})` : ""}
                    </span>
                  ) : null}
                </div>
                <h3 className={`text-sm font-black ${theme.textPrimary}`}>
                  {t.googleReviewTitle}
                </h3>
                <p className={`text-xs ${theme.textMuted}`}>
                  {t.googleReviewSubtitle}
                </p>
              </div>

              <a
                href={googleReviewUrl}
                target="_blank"
                rel="noopener noreferrer"
                onClick={() => onTrackClick?.("google_review")}
                className={`shrink-0 px-3.5 py-2.5 rounded-2xl text-xs font-extrabold ${theme.ctaGradient} flex items-center gap-1.5`}
              >
                <span>{t.rateUsOnGoogle}</span>
                <ExternalLink className="w-3.5 h-3.5" />
              </a>
            </CardContent>
          </Card>
        )}

        {/* Instagram Follow Card */}
        {instagramUrl && (
          <a
            href={instagramUrl}
            target="_blank"
            rel="noopener noreferrer"
            onClick={() => onTrackClick?.("instagram")}
            className={`block rounded-3xl border ${theme.border} ${theme.surface} p-4 shadow-sm hover:opacity-95 transition-opacity`}
          >
            <div className="flex items-center justify-between gap-3">
              <div className="flex items-center gap-3 min-w-0">
                <div className="w-10 h-10 rounded-2xl bg-gradient-to-tr from-amber-500 via-pink-500 to-purple-600 text-white flex items-center justify-center shrink-0 shadow-sm">
                  <Instagram className="w-5 h-5" />
                </div>
                <div className="min-w-0">
                  <p className={`text-sm font-black ${theme.textPrimary} truncate`}>
                    {t.followInstagram}
                  </p>
                  <p className={`text-xs ${theme.textMuted} truncate`}>
                    {t.instagramSubtitle}
                  </p>
                </div>
              </div>
              <ExternalLink className={`w-4 h-4 ${theme.textMuted} shrink-0`} />
            </div>
          </a>
        )}
      </div>

      {/* Gallery Lightbox Dialog */}
      <Dialog
        open={lightboxIndex !== null}
        onOpenChange={(open) => !open && setLightboxIndex(null)}
      >
        <DialogContent className="max-w-lg p-2 bg-black/95 border border-white/15 text-white rounded-3xl">
          <DialogTitle className="sr-only">{t.gallery}</DialogTitle>
          {lightboxIndex !== null && galleryUrls[lightboxIndex] && (
            <div className="relative">
              <img
                src={galleryUrls[lightboxIndex]}
                alt={`${restaurant.name} ${lightboxIndex + 1}`}
                className="w-full max-h-[70vh] object-contain rounded-2xl"
              />
              {galleryUrls.length > 1 && (
                <div className="flex items-center justify-between mt-2 px-2 pb-1">
                  <Button
                    size="icon"
                    variant="ghost"
                    className="text-white hover:bg-white/15 rounded-full"
                    onClick={() =>
                      setLightboxIndex(
                        (lightboxIndex - 1 + galleryUrls.length) % galleryUrls.length,
                      )
                    }
                  >
                    <ChevronLeft className="w-5 h-5" />
                  </Button>
                  <span className="text-xs font-bold text-white/80">
                    {lightboxIndex + 1} / {galleryUrls.length}
                  </span>
                  <Button
                    size="icon"
                    variant="ghost"
                    className="text-white hover:bg-white/15 rounded-full"
                    onClick={() =>
                      setLightboxIndex((lightboxIndex + 1) % galleryUrls.length)
                    }
                  >
                    <ChevronRight className="w-5 h-5" />
                  </Button>
                </div>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>
    </div>
  );
};
