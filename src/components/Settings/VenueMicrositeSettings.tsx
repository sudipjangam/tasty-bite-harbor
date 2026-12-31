import React, { useEffect, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useToast } from "@/hooks/use-toast";
import { uploadImage } from "@/utils/imageUpload";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Badge } from "@/components/ui/badge";
import {
  Sparkles,
  ImagePlus,
  Trash2,
  Plus,
  Loader2,
  Save,
  Palette,
  Languages,
  CalendarCheck,
  ExternalLink,
  Star,
  Instagram,
  Check,
  Globe,
  MapPin,
  Phone,
} from "lucide-react";

export type VenueThemePreset =
  | "noir_brass"
  | "ivory_olive"
  | "terracotta"
  | "coastal_blue"
  | "wine_rosegold"
  | "classic_amber";

export type VenueLanguageCode = "en" | "hi" | "mr";

export interface VenueConfig {
  hero_image_url: string;
  tagline: string;
  gallery_urls: string[];
  amenities: string[];
  booking_url: string;
  theme_preset: VenueThemePreset;
  enabled_languages: VenueLanguageCode[];
  venue_landing_first: boolean;
}

const DEFAULT_VENUE_CONFIG: VenueConfig = {
  hero_image_url: "",
  tagline: "",
  gallery_urls: [],
  amenities: [],
  booking_url: "",
  theme_preset: "classic_amber",
  enabled_languages: ["en"],
  venue_landing_first: true,
};

const THEME_PRESETS: Array<{
  id: VenueThemePreset;
  name: string;
  subtitle: string;
  bg: string;
  accent: string;
  text: string;
}> = [
  {
    id: "noir_brass",
    name: "Noir & Brass",
    subtitle: "Fine dining dark luxury",
    bg: "#141414",
    accent: "#D4AF37",
    text: "#F5F0E6",
  },
  {
    id: "ivory_olive",
    name: "Ivory & Olive",
    subtitle: "Organic & botanical",
    bg: "#FBF9F2",
    accent: "#556B2F",
    text: "#242B18",
  },
  {
    id: "terracotta",
    name: "Terracotta",
    subtitle: "Warm artisan & rustic",
    bg: "#FAF3EE",
    accent: "#C85A32",
    text: "#3B1E14",
  },
  {
    id: "coastal_blue",
    name: "Coastal Blue",
    subtitle: "Breezy cafe & lounge",
    bg: "#F2F7FB",
    accent: "#1D6FA5",
    text: "#122B3D",
  },
  {
    id: "wine_rosegold",
    name: "Wine & Rose Gold",
    subtitle: "Evening bar & bistro",
    bg: "#26121A",
    accent: "#E09F9D",
    text: "#FCEFF2",
  },
  {
    id: "classic_amber",
    name: "Classic Amber",
    subtitle: "Warm hospitality gold",
    bg: "#FFFBF4",
    accent: "#D97706",
    text: "#291D0A",
  },
];

const LANGUAGE_OPTIONS: Array<{ code: VenueLanguageCode; label: string; native: string }> = [
  { code: "en", label: "English", native: "EN" },
  { code: "hi", label: "Hindi", native: "हिंदी" },
  { code: "mr", label: "Marathi", native: "मराठी" },
];

const SUGGESTED_AMENITIES = [
  "Free Wi-Fi",
  "Valet Parking",
  "Outdoor Seating",
  "Live Music",
  "AC Dining",
  "Family Friendly",
  "Pure Veg Kitchen",
  "Jain Friendly",
  "Bar & Lounge",
  "Rooftop View",
  "Pet Friendly",
  "Wheelchair Accessible",
];

const VenueMicrositeSettings: React.FC = () => {
  const { toast } = useToast();
  const { restaurantId } = useRestaurantId();
  const queryClient = useQueryClient();

  const heroFileRef = useRef<HTMLInputElement>(null);
  const galleryFileRef = useRef<HTMLInputElement>(null);

  const [config, setConfig] = useState<VenueConfig>(DEFAULT_VENUE_CONFIG);
  const [newGalleryUrl, setNewGalleryUrl] = useState("");
  const [newAmenity, setNewAmenity] = useState("");
  const [isUploadingHero, setIsUploadingHero] = useState(false);
  const [isUploadingGallery, setIsUploadingGallery] = useState(false);

  // Fetch venue_config from restaurant_settings + profile/social links from restaurants
  const { data: settingsData, isLoading } = useQuery({
    queryKey: ["venue-microsite-settings", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      const [{ data: settingsRow, error: settingsError }, { data: restaurantRow, error: restaurantError }] =
        await Promise.all([
          supabase
            .from("restaurant_settings")
            .select("*")
            .eq("restaurant_id", restaurantId)
            .maybeSingle(),
          supabase
            .from("restaurants")
            .select(
              "name, phone, whatsapp_phone_number, address, website, current_location_link, operating_hours, social_media",
            )
            .eq("id", restaurantId)
            .maybeSingle(),
        ]);

      if (settingsError) throw settingsError;
      if (restaurantError) throw restaurantError;

      return {
        venueConfig: ((settingsRow as any)?.venue_config || {}) as Partial<VenueConfig>,
        restaurant: restaurantRow as any,
      };
    },
  });

  useEffect(() => {
    if (!settingsData) return;
    const vc = settingsData.venueConfig || {};
    const validTheme = THEME_PRESETS.some((t) => t.id === vc.theme_preset)
      ? (vc.theme_preset as VenueThemePreset)
      : "classic_amber";
    const validLangs = Array.isArray(vc.enabled_languages)
      ? (vc.enabled_languages.filter((l): l is VenueLanguageCode =>
          ["en", "hi", "mr"].includes(l),
        ) as VenueLanguageCode[])
      : [];

    setConfig({
      hero_image_url: vc.hero_image_url || "",
      tagline: vc.tagline || "",
      gallery_urls: Array.isArray(vc.gallery_urls) ? vc.gallery_urls.filter(Boolean) : [],
      amenities: Array.isArray(vc.amenities) ? vc.amenities.filter(Boolean) : [],
      booking_url: vc.booking_url || "",
      theme_preset: validTheme,
      enabled_languages: validLangs.length > 0 ? validLangs : ["en"],
      venue_landing_first: vc.venue_landing_first !== false,
    });
  }, [settingsData]);

  const saveMutation = useMutation({
    mutationFn: async (nextConfig: VenueConfig) => {
      if (!restaurantId) throw new Error("Restaurant ID not found");
      const sanitized: VenueConfig = {
        ...nextConfig,
        hero_image_url: nextConfig.hero_image_url.trim(),
        tagline: nextConfig.tagline.trim(),
        booking_url: nextConfig.booking_url.trim(),
        gallery_urls: nextConfig.gallery_urls.map((u) => u.trim()).filter(Boolean),
        amenities: nextConfig.amenities.map((a) => a.trim()).filter(Boolean),
        enabled_languages:
          nextConfig.enabled_languages.length > 0 ? nextConfig.enabled_languages : ["en"],
      };

      const { error } = await supabase
        .from("restaurant_settings")
        .upsert(
          {
            restaurant_id: restaurantId,
            venue_config: sanitized,
          } as any,
          { onConflict: "restaurant_id" },
        );

      if (error) throw error;
      return sanitized;
    },
    onSuccess: (saved) => {
      setConfig(saved);
      queryClient.invalidateQueries({
        queryKey: ["venue-microsite-settings", restaurantId],
      });
      toast({
        title: "Venue Microsite Saved",
        description: "Your guest landing experience has been updated.",
      });
    },
    onError: (error: Error) => {
      toast({
        title: "Save Failed",
        description: error.message,
        variant: "destructive",
      });
    },
  });

  const handleHeroUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setIsUploadingHero(true);
    try {
      const url = await uploadImage(file, { resize: false });
      setConfig((prev) => ({ ...prev, hero_image_url: url }));
      toast({ title: "Hero image uploaded" });
    } catch (err: any) {
      toast({
        title: "Upload failed",
        description: err?.message || "Could not upload hero image",
        variant: "destructive",
      });
    } finally {
      setIsUploadingHero(false);
      if (heroFileRef.current) heroFileRef.current.value = "";
    }
  };

  const handleGalleryUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setIsUploadingGallery(true);
    try {
      const url = await uploadImage(file, { resize: false });
      setConfig((prev) => ({
        ...prev,
        gallery_urls: prev.gallery_urls.includes(url)
          ? prev.gallery_urls
          : [...prev.gallery_urls, url],
      }));
      toast({ title: "Gallery photo added" });
    } catch (err: any) {
      toast({
        title: "Upload failed",
        description: err?.message || "Could not upload gallery photo",
        variant: "destructive",
      });
    } finally {
      setIsUploadingGallery(false);
      if (galleryFileRef.current) galleryFileRef.current.value = "";
    }
  };

  const addGalleryUrl = () => {
    const trimmed = newGalleryUrl.trim();
    if (!trimmed) return;
    if (config.gallery_urls.includes(trimmed)) {
      setNewGalleryUrl("");
      return;
    }
    setConfig((prev) => ({
      ...prev,
      gallery_urls: [...prev.gallery_urls, trimmed],
    }));
    setNewGalleryUrl("");
  };

  const removeGalleryUrl = (idx: number) => {
    setConfig((prev) => ({
      ...prev,
      gallery_urls: prev.gallery_urls.filter((_, i) => i !== idx),
    }));
  };

  const toggleAmenity = (amenity: string) => {
    setConfig((prev) => {
      const exists = prev.amenities.includes(amenity);
      return {
        ...prev,
        amenities: exists
          ? prev.amenities.filter((a) => a !== amenity)
          : [...prev.amenities, amenity],
      };
    });
  };

  const addCustomAmenity = () => {
    const trimmed = newAmenity.trim();
    if (!trimmed) return;
    if (!config.amenities.some((a) => a.toLowerCase() === trimmed.toLowerCase())) {
      setConfig((prev) => ({
        ...prev,
        amenities: [...prev.amenities, trimmed],
      }));
    }
    setNewAmenity("");
  };

  const toggleLanguage = (code: VenueLanguageCode) => {
    setConfig((prev) => {
      const exists = prev.enabled_languages.includes(code);
      if (exists && prev.enabled_languages.length === 1) {
        toast({
          title: "At least one language required",
          description: "Keep at least one guest menu language active.",
        });
        return prev;
      }
      return {
        ...prev,
        enabled_languages: exists
          ? prev.enabled_languages.filter((l) => l !== code)
          : [...prev.enabled_languages, code],
      };
    });
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center p-8">
        <Loader2 className="w-7 h-7 animate-spin text-purple-600" />
      </div>
    );
  }

  const socialMedia = (settingsData?.restaurant?.social_media || {}) as {
    google_review_url?: string;
    instagram_url?: string;
  };
  const restProfile = settingsData?.restaurant || {};

  return (
    <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-2xl">
      <CardHeader className="pb-4 border-b border-gray-100 dark:border-gray-700">
        <CardTitle className="text-2xl font-bold text-gray-900 dark:text-white flex items-center gap-3">
          <div className="p-3 bg-gradient-to-r from-amber-500 to-rose-500 rounded-xl shadow-lg">
            <Sparkles className="h-6 w-6 text-white" />
          </div>
          Venue Microsite & NFC Landing
        </CardTitle>
        <CardDescription className="text-gray-600 dark:text-gray-400 mt-2 text-base">
          Customize the mobile venue hub guests see when they tap an NFC stand or scan a QR code
        </CardDescription>
      </CardHeader>

      <CardContent className="p-4 sm:p-6 md:p-8 space-y-6 sm:space-y-8">
        {/* Venue-First Toggle */}
        <div className="p-4 sm:p-5 bg-gradient-to-br from-amber-50 to-orange-50 dark:from-amber-950/30 dark:to-orange-950/30 rounded-2xl border border-amber-200/80 dark:border-amber-800/60">
          <div className="flex items-start sm:items-center justify-between gap-3 sm:gap-4">
            <div className="min-w-0 flex-1">
              <Label
                htmlFor="venue-landing-first"
                className="text-base font-semibold text-amber-950 dark:text-amber-100"
              >
                Venue-First Welcome Experience
              </Label>
              <p className="text-sm text-amber-800/80 dark:text-amber-300/80 mt-1">
                Show the branded venue microsite (actions, gallery, reviews, hours) before opening the food menu. Turn off to jump straight to the menu.
              </p>
            </div>
            <Switch
              id="venue-landing-first"
              checked={config.venue_landing_first}
              onCheckedChange={(checked) =>
                setConfig((prev) => ({ ...prev, venue_landing_first: checked }))
              }
            />
          </div>
        </div>

        {/* Hero Image & Tagline */}
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
          <div className="space-y-3">
            <Label className="text-sm font-semibold">Hero Banner Image</Label>
            <input
              ref={heroFileRef}
              type="file"
              accept="image/*"
              onChange={handleHeroUpload}
              className="hidden"
            />
            {config.hero_image_url ? (
              <div className="relative rounded-2xl overflow-hidden border border-gray-200 dark:border-gray-700 h-44 bg-gray-100 dark:bg-gray-900">
                <img
                  src={config.hero_image_url}
                  alt="Venue hero preview"
                  className="w-full h-full object-cover"
                />
                <Button
                  type="button"
                  size="sm"
                  variant="destructive"
                  onClick={() => setConfig((prev) => ({ ...prev, hero_image_url: "" }))}
                  className="absolute top-2 right-2 h-8 w-8 p-0 rounded-full"
                >
                  <Trash2 className="w-4 h-4" />
                </Button>
              </div>
            ) : (
              <div
                onClick={() => heroFileRef.current?.click()}
                className="h-44 rounded-2xl border-2 border-dashed border-gray-300 dark:border-gray-700 flex flex-col items-center justify-center gap-2 cursor-pointer hover:border-amber-400 transition-colors bg-gray-50/50 dark:bg-gray-900/40"
              >
                {isUploadingHero ? (
                  <Loader2 className="w-6 h-6 animate-spin text-amber-500" />
                ) : (
                  <ImagePlus className="w-7 h-7 text-gray-400" />
                )}
                <p className="text-xs font-medium text-gray-600 dark:text-gray-400">
                  {isUploadingHero ? "Uploading..." : "Click to upload venue hero photo"}
                </p>
              </div>
            )}
            <div className="flex gap-2">
              <Input
                type="url"
                placeholder="Or paste hero image URL (https://...)"
                value={config.hero_image_url}
                onChange={(e) =>
                  setConfig((prev) => ({ ...prev, hero_image_url: e.target.value }))
                }
              />
              <Button
                type="button"
                variant="outline"
                onClick={() => heroFileRef.current?.click()}
                disabled={isUploadingHero}
              >
                Upload
              </Button>
            </div>
          </div>

          <div className="space-y-4">
            <div className="space-y-2">
              <Label htmlFor="venue-tagline" className="text-sm font-semibold">
                Venue Tagline
              </Label>
              <Input
                id="venue-tagline"
                placeholder="e.g., Wood-fired craft kitchen & rooftop cocktails"
                value={config.tagline}
                onChange={(e) =>
                  setConfig((prev) => ({ ...prev, tagline: e.target.value }))
                }
              />
              <p className="text-xs text-muted-foreground">
                Shown directly beneath your restaurant name on the guest welcome card.
              </p>
            </div>

            <div className="space-y-2">
              <Label
                htmlFor="venue-booking-url"
                className="text-sm font-semibold flex items-center gap-1.5"
              >
                <CalendarCheck className="w-4 h-4 text-emerald-600" />
                Table Booking / Reservation URL (Optional)
              </Label>
              <Input
                id="venue-booking-url"
                type="url"
                placeholder="https://book.yourrestaurant.com"
                value={config.booking_url}
                onChange={(e) =>
                  setConfig((prev) => ({ ...prev, booking_url: e.target.value }))
                }
              />
              <p className="text-xs text-muted-foreground">
                Displays a quick &ldquo;Book a Table&rdquo; action button on the microsite.
              </p>
            </div>
          </div>
        </div>

        {/* 6 Theme Presets */}
        <div className="space-y-3">
          <Label className="text-sm font-semibold flex items-center gap-2">
            <Palette className="w-4 h-4 text-purple-600" />
            Microsite Theme Preset
          </Label>
          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-6 gap-3">
            {THEME_PRESETS.map((preset) => {
              const selected = config.theme_preset === preset.id;
              return (
                <button
                  key={preset.id}
                  type="button"
                  onClick={() =>
                    setConfig((prev) => ({ ...prev, theme_preset: preset.id }))
                  }
                  className={`text-left rounded-2xl p-3 border-2 transition-all ${
                    selected
                      ? "border-purple-600 ring-2 ring-purple-500/20 shadow-md"
                      : "border-gray-200 dark:border-gray-700 hover:border-gray-300"
                  }`}
                >
                  <div
                    className="h-12 rounded-xl mb-2.5 p-2 flex items-end justify-between border border-black/10"
                    style={{ backgroundColor: preset.bg, color: preset.text }}
                  >
                    <span
                      className="inline-block w-5 h-5 rounded-full border border-white/40 shadow-sm"
                      style={{ backgroundColor: preset.accent }}
                    />
                    {selected && (
                      <span className="w-5 h-5 rounded-full bg-purple-600 text-white flex items-center justify-center">
                        <Check className="w-3 h-3" />
                      </span>
                    )}
                  </div>
                  <p className="text-xs font-bold text-gray-900 dark:text-white leading-tight">
                    {preset.name}
                  </p>
                  <p className="text-[11px] text-gray-500 dark:text-gray-400 mt-0.5 leading-tight">
                    {preset.subtitle}
                  </p>
                </button>
              );
            })}
          </div>
        </div>

        {/* Enabled Languages */}
        <div className="space-y-3">
          <Label className="text-sm font-semibold flex items-center gap-2">
            <Languages className="w-4 h-4 text-blue-600" />
            Guest Microsite & Menu Languages
          </Label>
          <div className="flex flex-wrap gap-2.5">
            {LANGUAGE_OPTIONS.map((lang) => {
              const active = config.enabled_languages.includes(lang.code);
              return (
                <button
                  key={lang.code}
                  type="button"
                  onClick={() => toggleLanguage(lang.code)}
                  className={`px-4 py-2 rounded-xl text-sm font-semibold border transition-all flex items-center gap-2 ${
                    active
                      ? "bg-blue-600 text-white border-blue-600 shadow-sm"
                      : "bg-white dark:bg-gray-900 text-gray-700 dark:text-gray-300 border-gray-200 dark:border-gray-700 hover:bg-gray-50"
                  }`}
                >
                  <span>{lang.native}</span>
                  <span className="text-xs opacity-80">({lang.label})</span>
                </button>
              );
            })}
          </div>
          <p className="text-xs text-muted-foreground">
            Guests can switch between enabled languages on their phone. Dish translations are configured in Menu Management.
          </p>
        </div>

        {/* Photo Gallery */}
        <div className="space-y-3">
          <div className="flex items-center justify-between">
            <Label className="text-sm font-semibold">
              Venue Photo Gallery ({config.gallery_urls.length})
            </Label>
            <input
              ref={galleryFileRef}
              type="file"
              accept="image/*"
              onChange={handleGalleryUpload}
              className="hidden"
            />
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => galleryFileRef.current?.click()}
              disabled={isUploadingGallery}
            >
              {isUploadingGallery ? (
                <Loader2 className="w-3.5 h-3.5 mr-1.5 animate-spin" />
              ) : (
                <ImagePlus className="w-3.5 h-3.5 mr-1.5" />
              )}
              Upload Photo
            </Button>
          </div>

          <div className="flex gap-2">
            <Input
              type="url"
              placeholder="Add gallery image URL (https://...)"
              value={newGalleryUrl}
              onChange={(e) => setNewGalleryUrl(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  addGalleryUrl();
                }
              }}
            />
            <Button type="button" variant="secondary" onClick={addGalleryUrl}>
              <Plus className="w-4 h-4 mr-1" />
              Add URL
            </Button>
          </div>

          {config.gallery_urls.length > 0 && (
            <div className="grid grid-cols-2 sm:grid-cols-4 md:grid-cols-5 gap-3 pt-1">
              {config.gallery_urls.map((url, idx) => (
                <div
                  key={`${url}-${idx}`}
                  className="relative group rounded-xl overflow-hidden border border-gray-200 dark:border-gray-700 aspect-video bg-gray-100 dark:bg-gray-900"
                >
                  <img
                    src={url}
                    alt={`Gallery ${idx + 1}`}
                    className="w-full h-full object-cover"
                  />
                  <Button
                    type="button"
                    size="sm"
                    variant="destructive"
                    onClick={() => removeGalleryUrl(idx)}
                    className="absolute top-1.5 right-1.5 h-6 w-6 p-0 rounded-full opacity-90 sm:opacity-0 sm:group-hover:opacity-100 transition-opacity"
                  >
                    <Trash2 className="w-3 h-3" />
                  </Button>
                </div>
              ))}
            </div>
          )}
        </div>

        {/* Amenities Tags */}
        <div className="space-y-3">
          <Label className="text-sm font-semibold">Amenities & Highlights</Label>
          <div className="flex flex-wrap gap-2">
            {SUGGESTED_AMENITIES.map((amenity) => {
              const selected = config.amenities.includes(amenity);
              return (
                <button
                  key={amenity}
                  type="button"
                  onClick={() => toggleAmenity(amenity)}
                  className={`px-3 py-1.5 rounded-full text-xs font-medium border transition-colors ${
                    selected
                      ? "bg-emerald-600 text-white border-emerald-600"
                      : "bg-gray-50 dark:bg-gray-900 text-gray-700 dark:text-gray-300 border-gray-200 dark:border-gray-700 hover:border-emerald-400"
                  }`}
                >
                  {selected ? "✓ " : "+ "}
                  {amenity}
                </button>
              );
            })}
          </div>

          {/* Custom amenities */}
          {config.amenities.filter((a) => !SUGGESTED_AMENITIES.includes(a)).length > 0 && (
            <div className="flex flex-wrap gap-2 pt-1">
              {config.amenities
                .filter((a) => !SUGGESTED_AMENITIES.includes(a))
                .map((custom) => (
                  <Badge
                    key={custom}
                    variant="secondary"
                    className="px-3 py-1 rounded-full gap-1.5"
                  >
                    {custom}
                    <button
                      type="button"
                      onClick={() => toggleAmenity(custom)}
                      className="hover:text-destructive"
                    >
                      ×
                    </button>
                  </Badge>
                ))}
            </div>
          )}

          <div className="flex gap-2 max-w-md">
            <Input
              placeholder="Add custom amenity (e.g., Craft Cocktails)"
              value={newAmenity}
              onChange={(e) => setNewAmenity(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  addCustomAmenity();
                }
              }}
            />
            <Button type="button" variant="outline" onClick={addCustomAmenity}>
              Add
            </Button>
          </div>
        </div>

        {/* Linked Restaurant Social & Profile Details (Read-only mirror to avoid duplicating SystemConfigurationTab inputs) */}
        <div className="p-5 rounded-2xl bg-slate-50 dark:bg-gray-900/60 border border-slate-200 dark:border-gray-700 space-y-3">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
            <div>
              <p className="text-sm font-bold text-gray-900 dark:text-white">
                Linked Social, Review & Contact Links
              </p>
              <p className="text-xs text-muted-foreground">
                Automatically shown on your Venue Microsite. Edit Google Review & Instagram links in{" "}
                <strong>Settings → System → Social & Review Links</strong>.
              </p>
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs">
            <div className="flex items-center justify-between gap-2 p-3 rounded-xl bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700">
              <div className="flex items-center gap-2 min-w-0">
                <Star className="w-4 h-4 text-yellow-500 shrink-0" />
                <div className="min-w-0">
                  <p className="font-semibold">Google Review URL</p>
                  <p className="text-muted-foreground truncate">
                    {socialMedia.google_review_url || "Not configured yet"}
                  </p>
                </div>
              </div>
              {socialMedia.google_review_url ? (
                <a
                  href={socialMedia.google_review_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-blue-600 hover:underline inline-flex items-center gap-1 shrink-0 font-medium"
                >
                  Open <ExternalLink className="w-3 h-3" />
                </a>
              ) : (
                <Badge variant="outline">Unset</Badge>
              )}
            </div>

            <div className="flex items-center justify-between gap-2 p-3 rounded-xl bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700">
              <div className="flex items-center gap-2 min-w-0">
                <Instagram className="w-4 h-4 text-pink-500 shrink-0" />
                <div className="min-w-0">
                  <p className="font-semibold">Instagram URL</p>
                  <p className="text-muted-foreground truncate">
                    {socialMedia.instagram_url || "Not configured yet"}
                  </p>
                </div>
              </div>
              {socialMedia.instagram_url ? (
                <a
                  href={socialMedia.instagram_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-blue-600 hover:underline inline-flex items-center gap-1 shrink-0 font-medium"
                >
                  Open <ExternalLink className="w-3 h-3" />
                </a>
              ) : (
                <Badge variant="outline">Unset</Badge>
              )}
            </div>
          </div>

          <div className="flex flex-wrap gap-3 text-xs text-muted-foreground pt-1">
            <span className="inline-flex items-center gap-1">
              <Phone className="w-3.5 h-3.5" />
              Phone: {restProfile.phone || "Not set"}
            </span>
            <span className="inline-flex items-center gap-1">
              <MapPin className="w-3.5 h-3.5" />
              Directions: {restProfile.current_location_link ? "Configured" : "Not set (Location tab)"}
            </span>
            <span className="inline-flex items-center gap-1">
              <Globe className="w-3.5 h-3.5" />
              Website: {restProfile.website || "Not set"}
            </span>
          </div>
        </div>

        {/* Save Button */}
        <div className="flex justify-end pt-2">
          <Button
            type="button"
            onClick={() => saveMutation.mutate(config)}
            disabled={saveMutation.isPending}
            className="bg-gradient-to-r from-amber-500 to-rose-600 hover:from-amber-600 hover:to-rose-700 text-white"
          >
            {saveMutation.isPending ? (
              <Loader2 className="w-4 h-4 mr-2 animate-spin" />
            ) : (
              <Save className="w-4 h-4 mr-2" />
            )}
            Save Venue Microsite
          </Button>
        </div>
      </CardContent>
    </Card>
  );
};

export default VenueMicrositeSettings;
