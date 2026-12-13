import { supabase } from "@/integrations/supabase/client";
import type { VenueRestaurantInfo } from "./venueTheme";

export type VenueTrafficSource = "nfc" | "qr";
export type VenueEventType = "page_view" | "menu_view" | "button_click";

export function detectTrafficSource(): VenueTrafficSource {
  if (typeof window === "undefined") return "qr";
  const src = new URLSearchParams(window.location.search).get("src");
  return src?.toLowerCase() === "nfc" ? "nfc" : "qr";
}

const sessionFiredEvents = new Set<string>();

export function fireVenueEvent(params: {
  restaurantId: string;
  entityType: string;
  entityId: string;
  qrCodeId?: string;
  eventType: VenueEventType;
  target?: string;
  onceKey?: string;
}) {
  if (!params.restaurantId || !params.entityId) return;

  if (params.onceKey) {
    const memKey = `${params.restaurantId}:${params.entityId}:${params.onceKey}`;
    if (sessionFiredEvents.has(memKey)) return;
    try {
      if (typeof window !== "undefined" && sessionStorage.getItem(`ve_${memKey}`)) {
        sessionFiredEvents.add(memKey);
        return;
      }
      sessionFiredEvents.add(memKey);
      if (typeof window !== "undefined") {
        sessionStorage.setItem(`ve_${memKey}`, "1");
      }
    } catch {
      sessionFiredEvents.add(memKey);
    }
  }

  const source = detectTrafficSource();
  supabase.functions
    .invoke("track-venue-event", {
      body: {
        restaurantId: params.restaurantId,
        restaurant_id: params.restaurantId,
        qrCodeId: params.qrCodeId || undefined,
        qr_code_id: params.qrCodeId || undefined,
        entityType: params.entityType,
        entity_type: params.entityType,
        entityId: params.entityId,
        entity_id: params.entityId,
        source,
        eventType: params.eventType,
        event_type: params.eventType,
        target: params.target || undefined,
      },
    })
    .catch(() => {
      // Non-blocking analytics ping; ignore failures
    });
}

export function normalizeExternalUrl(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (/^https?:\/\//i.test(trimmed)) return trimmed;
  return `https://${trimmed}`;
}

export function formatWhatsAppUrl(phone?: string | null): string | null {
  if (!phone) return null;
  const digits = phone.replace(/\D/g, "");
  if (!digits) return null;
  const normalized = digits.length === 10 ? `91${digits}` : digits;
  return `https://wa.me/${normalized}`;
}

export function formatDirectionsUrl(
  locationLink?: string | null,
  address?: string | null,
  name?: string | null,
): string | null {
  const link = normalizeExternalUrl(locationLink);
  if (link) return link;
  const query = [name, address].filter(Boolean).join(", ").trim();
  if (!query) return null;
  return `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(query)}`;
}

function escapeVCardValue(val: string): string {
  return val
    .replace(/\\/g, "\\\\")
    .replace(/\n/g, "\\n")
    .replace(/;/g, "\\;")
    .replace(/,/g, "\\,");
}

export function downloadVCard(restaurant: VenueRestaurantInfo): boolean {
  if (typeof window === "undefined") return false;
  try {
    const lines = [
      "BEGIN:VCARD",
      "VERSION:3.0",
      `FN:${escapeVCardValue(restaurant.name)}`,
      `ORG:${escapeVCardValue(restaurant.name)}`,
    ];

    const primaryPhone = restaurant.phone || restaurant.whatsapp_phone_number;
    if (primaryPhone) {
      lines.push(`TEL;TYPE=WORK,VOICE:${primaryPhone.trim()}`);
    }
    if (
      restaurant.whatsapp_phone_number &&
      restaurant.whatsapp_phone_number !== restaurant.phone
    ) {
      lines.push(`TEL;TYPE=CELL:${restaurant.whatsapp_phone_number.trim()}`);
    }
    if (restaurant.address) {
      lines.push(`ADR;TYPE=WORK:;;${escapeVCardValue(restaurant.address)};;;;`);
    }
    const site = normalizeExternalUrl(restaurant.website);
    if (site) {
      lines.push(`URL:${site}`);
    }
    if (restaurant.description) {
      lines.push(`NOTE:${escapeVCardValue(restaurant.description.slice(0, 200))}`);
    }
    lines.push("END:VCARD");

    const vcard = lines.join("\r\n");
    const blob = new Blob([vcard], { type: "text/vcard;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const safeName = (restaurant.name || "venue")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "-")
      .replace(/^-|-$/g, "");
    const a = document.createElement("a");
    a.href = url;
    a.download = `${safeName || "venue"}-contact.vcf`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    setTimeout(() => URL.revokeObjectURL(url), 1000);
    return true;
  } catch {
    return false;
  }
}
