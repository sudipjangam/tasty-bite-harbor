import { OrderItem } from './orders';

/**
 * QR Code entity types
 */
export type QREntityType = 'table' | 'room';

/**
 * Payment status for customer order sessions
 */
export type PaymentStatus = 'pending' | 'processing' | 'completed' | 'failed';

/**
 * QR order lifecycle status including staff approval
 */
export type QROrderStatus =
  | 'pending_approval'
  | 'confirmed'
  | 'pending'
  | 'preparing'
  | 'ready'
  | 'completed'
  | 'cancelled'
  | 'held';

/**
 * QR Code interface for tables and rooms
 */
export interface QRCode {
  id: string;
  restaurant_id: string;
  entity_type: QREntityType;
  entity_id: string; // References restaurant_tables.id or rooms.id
  qr_code_data: string; // Encrypted data containing entity info and token
  qr_code_url?: string; // Base64 image or URL to QR code image
  is_active: boolean;
  qr_scan_count?: number;
  nfc_tap_count?: number;
  created_at: string;
  updated_at: string;
}

/**
 * Customer Order Session for managing cart and payment before order placement
 */
export interface CustomerOrderSession {
  id: string;
  qr_code_id?: string;
  restaurant_id: string;
  entity_type: QREntityType;
  entity_id: string;
  session_token: string;
  cart_items: OrderItem[];
  customer_name?: string;
  customer_phone?: string;
  special_instructions?: string;
  payment_status: PaymentStatus;
  payment_intent_id?: string;
  payment_amount?: number;
  created_at: string;
  updated_at: string;
  expires_at: string;
}

/**
 * QR Ordering Settings for restaurants
 */
export interface QROrderSettings {
  qr_ordering_enabled: boolean;
  qr_service_charge_percent: number;
  qr_payment_required: boolean;
}

/**
 * Venue Microsite configuration stored on restaurant_settings.venue_config
 */
export interface VenueConfig {
  hero_image_url?: string | null;
  tagline?: string | null;
  gallery_urls?: string[];
  amenities?: string[];
  booking_url?: string | null;
  theme_preset?: string | null;
  enabled_languages?: string[];
  venue_landing_first?: boolean;
}

/**
 * Scheduled Menu Category
 */
export interface ScheduledCategory {
  id: string;
  name: string;
  menu_type: string;
  active_start_time: string | null;
  active_end_time: string | null;
}

/**
 * Multi-language translation map for menu items
 */
export type MenuItemTranslations = Record<
  string,
  {
    name?: string;
    description?: string;
    category?: string;
  }
>;

/**
 * Decoded QR Code Data
 */
export interface DecodedQRData {
  restaurantId: string;
  entityType: QREntityType;
  entityId: string;
  entityName: string; // Table number or room number
  token: string;
  timestamp: number;
}

/**
 * Customer Menu Item (simplified for public display)
 */
export interface CustomerMenuItem {
  id: string;
  name: string;
  description?: string | null;
  price: number;
  category: string;
  image_url?: string | null;
  is_vegetarian?: boolean;
  is_veg?: boolean | null;
  is_special?: boolean | null;
  dietary_tags?: string[] | null;
  translations?: MenuItemTranslations | null;
  is_available: boolean;
}

/**
 * Restaurant Info for Customer (public info only)
 */
export interface CustomerRestaurantInfo {
  id: string;
  name: string;
  slug?: string | null;
  logo_url?: string | null;
  description?: string | null;
  phone?: string | null;
  whatsapp_phone_number?: string | null;
  address?: string | null;
  website?: string | null;
  current_location_link?: string | null;
  operating_hours?: Record<string, unknown> | null;
  weekly_schedule?: Record<string, unknown> | null;
  social_media?: {
    google_review_url?: string;
    instagram_url?: string;
    [key: string]: unknown;
  } | null;
  cuisine_types?: string[] | null;
  rating?: number | null;
  total_reviews?: number | null;
  qr_ordering_enabled: boolean;
  qr_service_charge_percent: number;
  qr_payment_required?: boolean;
  payment_required?: boolean;
  upi_id?: string;
  upi_name?: string;
}

/**
 * Response from customer-menu-api edge function
 */
export interface CustomerMenuApiResponse {
  success: boolean;
  restaurant: CustomerRestaurantInfo;
  venue_config: VenueConfig;
  timezone?: string | null;
  entity: {
    type: QREntityType;
    id: string;
    name: string;
    qr_code_id?: string | null;
  } | null;
  payment: {
    upi_id: string | null;
    upi_name: string | null;
    is_available: boolean;
  };
  categories: ScheduledCategory[];
  menu: {
    categories: string[];
    categoryDetails: ScheduledCategory[];
    items: CustomerMenuItem[];
  };
}

/**
 * QR Order Placement Request
 */
export interface QROrderRequest {
  session_id: string;
  customer_name?: string;
  customer_phone?: string;
  special_instructions?: string;
  payment_intent_id: string;
}

/**
 * QR Order Response
 */
export interface QROrderResponse {
  success: boolean;
  order_id?: string;
  orderId?: string;
  order_number?: string;
  orderNumber?: string;
  status?: QROrderStatus;
  kitchen_status?: string;
  sessionId?: string;
  tracking_token?: string;
  message?: string;
  error?: string;
}

/**
 * Manage QR Order request/response (manage-qr-order edge function)
 */
export type ManageQROrderAction = 'accept' | 'reject' | 'mark_served' | 'cancel';

export interface ManageQROrderEditedItem {
  menuItemId?: string;
  id?: string;
  name?: string;
  quantity: number;
  price?: number;
  modifiers?: string[];
  specialInstructions?: string;
}

export interface ManageQROrderRequest {
  action: ManageQROrderAction;
  orderId: string;
  sessionId?: string;
  reason?: string;
  rejectedReason?: string;
  notes?: string;
  items?: ManageQROrderEditedItem[];
}

export interface ManageQROrderResponse {
  success: boolean;
  order?: {
    id: string;
    status: string;
    kitchen_status?: string | null;
    total: number;
    items: string[];
    approved_by?: string | null;
    approved_at?: string | null;
    rejected_reason?: string | null;
  };
  kitchenOrder?: Record<string, unknown> | null;
  message?: string;
  error?: string;
}

/**
 * Venue analytics event tracking (track-venue-event edge function)
 */
export interface TrackVenueEventRequest {
  restaurantId?: string;
  slug?: string;
  qrCodeId?: string;
  entityType?: QREntityType | string;
  entityId?: string;
  source?: 'qr' | 'nfc' | 'direct' | 'microsite' | string;
  eventType: string;
  target?: string;
}

export interface TrackVenueEventResponse {
  success: boolean;
  eventId?: string;
  qrCodeId?: string | null;
  error?: string;
}

/**
 * Generate QR Code edge function response
 */
export interface GenerateQRCodeResponse {
  success: boolean;
  qrCode: {
    id: string;
    entityType: QREntityType;
    entityId: string;
    qrCodeUrl: string;
    scanUrl: string;
    nfcUrl: string;
    qrScanCount?: number;
    nfcTapCount?: number;
  };
}

/**
 * Staff device session & PIN unlock RPC response
 */
export interface StaffDeviceSession {
  id: string;
  restaurant_id: string;
  profile_id: string;
  role: string | null;
  device_label: string | null;
  session_token_hash: string;
  signed_in_at: string;
  last_seen_at: string;
  revoked_at: string | null;
}

export interface VerifyStaffPinSessionResponse {
  valid: boolean;
  session_id?: string;
  session_token?: string;
  restaurant_id?: string;
  profile_id?: string;
  staff_name?: string | null;
  role?: string | null;
  device_label?: string | null;
  signed_in_at?: string;
  error?: string;
}
