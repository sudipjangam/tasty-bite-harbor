export type GuestLang = "en" | "hi" | "mr";

export const LANGUAGE_LABELS: Record<GuestLang, { short: string; native: string }> = {
  en: { short: "EN", native: "English" },
  hi: { short: "हिं", native: "हिंदी" },
  mr: { short: "म", native: "मराठी" },
};

export interface GuestTranslations {
  welcomeTo: string;
  table: string;
  room: string;
  exploreMenu: string;
  addMoreItems: string;
  skipToMenu: string;
  bookTable: string;
  checkBill: string;
  callWaiter: string;
  runningOrder: string;
  orderSingular: string;
  orderPlural: string;
  viewBill: string;
  trackOrder: string;
  call: string;
  whatsapp: string;
  directions: string;
  review: string;
  website: string;
  saveContact: string;
  contactSaved: string;
  aboutVenue: string;
  gallery: string;
  amenities: string;
  openingHours: string;
  openNow: string;
  closedNow: string;
  today: string;
  closed: string;
  googleReviewTitle: string;
  googleReviewSubtitle: string;
  rateUsOnGoogle: string;
  followInstagram: string;
  instagramSubtitle: string;
  venueInfo: string;
  dineIn: string;
  roomServiceLabel: string;
  waiter: string;
  bill: string;
  menuTypes: {
    all_day: string;
    room_service: string;
    bar: string;
    banquet: string;
  };
  searchPlaceholder: string;
  vegOnly: string;
  all: string;
  veg: string;
  nonVeg: string;
  egg: string;
  bestseller: string;
  spicy: string;
  jain: string;
  glutenFree: string;
  chefSpecial: string;
  noItemsMatch: string;
  menuClosedWindow: string;
  resetFilters: string;
  add: string;
  customisable: string;
  editOptions: string;
  itemsAddedSingular: string;
  itemsAddedPlural: string;
  viewCart: string;
  yourCart: string;
  cartEmptyTitle: string;
  cartEmptySubtitle: string;
  browseMenu: string;
  clearAll: string;
  orderNoteLabel: string;
  orderNotePlaceholder: string;
  itemNoteLabel: string;
  subtotal: string;
  serviceCharge: string;
  total: string;
  proceedCheckout: string;
  checkout: string;
  orderLocation: string;
  yourInfo: string;
  nameLabel: string;
  namePlaceholder: string;
  phoneLabel: string;
  phonePlaceholder: string;
  specialInstructions: string;
  specialInstructionsPlaceholder: string;
  orderSummary: string;
  totalAmount: string;
  payNoticeApproval: string;
  placeOrder: string;
  processing: string;
  liveOrderTracker: string;
  liveUpdates: string;
  stepPendingApproval: string;
  stepPendingApprovalDesc: string;
  stepPreparing: string;
  stepPreparingDesc: string;
  stepReady: string;
  stepReadyDesc: string;
  stepServed: string;
  stepServedDesc: string;
  orderCancelled: string;
  orderCancelledDefault: string;
  rejectionReasonLabel: string;
  cancelOrder: string;
  confirmCancel: string;
  keepOrder: string;
  cancelling: string;
  orderSubmittedTitle: string;
  orderSubmittedPendingDesc: string;
  payAtCounterTitle: string;
  payAtCounterDesc: string;
  addMoreToTable: string;
  viewRunningTab: string;
  choosePortion: string;
  spiceLevel: string;
  addonsExtras: string;
  cookingNoteChef: string;
  cookingNotePlaceholder: string;
  addItem: string;
  updateItem: string;
  base: string;
  deliverTo: string;
  paymentOptionTitle: string;
  addToRoomBillTitle: string;
  addToRoomBillDesc: string;
  recommended: string;
  payNowUpiTitle: string;
  payNowUpiDesc: string;
  placeOrderRoomBill: string;
  roomApprovalNotice: string;
  selectOne: string;
  regularSize: string;
  servingAt: string;
  phoneUpdatesHint: string;
  editSizeNote: string;
  addNote: string;
  removeItem: string;
  completeYourMeal: string;
  sizeLabel: string;
  sizesCount: string;
  fromPrice: string;
  runningTableTab: string;
  payAfterMeal: string;
  payThisOrderUpi: string;
  hideUpiQr: string;
}

const EN: GuestTranslations = {
  welcomeTo: "Welcome to",
  table: "Table",
  room: "Room",
  exploreMenu: "Explore Menu & Order",
  addMoreItems: "Add More Items",
  skipToMenu: "Go Straight to Menu",
  bookTable: "Book a Table",
  checkBill: "Check Bill",
  callWaiter: "Call Waiter",
  runningOrder: "Running Table Order",
  orderSingular: "order",
  orderPlural: "orders",
  viewBill: "View Bill",
  trackOrder: "Track Order",
  call: "Call",
  whatsapp: "WhatsApp",
  directions: "Directions",
  review: "Review",
  website: "Website",
  saveContact: "Save Contact",
  contactSaved: "Contact card downloaded",
  aboutVenue: "About",
  gallery: "Photo Gallery",
  amenities: "Amenities",
  openingHours: "Opening Hours",
  openNow: "Open Now",
  closedNow: "Closed",
  today: "Today",
  closed: "Closed",
  googleReviewTitle: "Loved your experience?",
  googleReviewSubtitle: "Share a quick 5-star review on Google",
  rateUsOnGoogle: "Rate us on Google",
  followInstagram: "Follow us on Instagram",
  instagramSubtitle: "See daily specials, events & stories",
  venueInfo: "Venue",
  dineIn: "Dine-In",
  roomServiceLabel: "Room Service",
  waiter: "Waiter",
  bill: "Bill",
  menuTypes: {
    all_day: "All-Day Dining",
    room_service: "Room Service",
    bar: "Bar",
    banquet: "Banquet",
  },
  searchPlaceholder: "Search dishes, drinks, desserts...",
  vegOnly: "Veg Only",
  all: "All",
  veg: "Veg",
  nonVeg: "Non-Veg",
  egg: "Egg",
  bestseller: "Bestseller",
  spicy: "Spicy",
  jain: "Jain",
  glutenFree: "Gluten-Free",
  chefSpecial: "Chef Special",
  noItemsMatch: "No items match your filters",
  menuClosedWindow: "This menu is currently outside its serving hours.",
  resetFilters: "Reset filters",
  add: "ADD",
  customisable: "Customisable",
  editOptions: "Edit options & note",
  itemsAddedSingular: "Item Added",
  itemsAddedPlural: "Items Added",
  viewCart: "View Cart",
  yourCart: "Your Cart",
  cartEmptyTitle: "Your cart is empty",
  cartEmptySubtitle: "Add delicious items from our menu to get started.",
  browseMenu: "Browse Menu",
  clearAll: "Clear All Items",
  orderNoteLabel: "Order-Level Note for Kitchen",
  orderNotePlaceholder: "e.g. Serve starters first, allergies, table preference...",
  itemNoteLabel: "Note",
  subtotal: "Subtotal",
  serviceCharge: "Service Charge",
  total: "Total",
  proceedCheckout: "Proceed to Checkout",
  checkout: "Checkout",
  orderLocation: "Order Location",
  yourInfo: "Your Details",
  nameLabel: "Name *",
  namePlaceholder: "Enter your name",
  phoneLabel: "Phone Number *",
  phonePlaceholder: "10-digit mobile number",
  specialInstructions: "Order Note / Special Instructions (Optional)",
  specialInstructionsPlaceholder: "Dietary preferences, spice requests, or serving notes...",
  orderSummary: "Order Summary",
  totalAmount: "Total Amount",
  payNoticeApproval:
    "Your order will be confirmed by our staff at your table before preparation begins.",
  placeOrder: "Place Order",
  processing: "Sending Order...",
  liveOrderTracker: "Live Order Status",
  liveUpdates: "Live",
  stepPendingApproval: "Waiting for Staff Confirmation",
  stepPendingApprovalDesc: "Our server is reviewing and confirming your order",
  stepPreparing: "Preparing",
  stepPreparingDesc: "Kitchen has accepted and is preparing your food",
  stepReady: "Ready",
  stepReadyDesc: "Your order is freshly plated and coming to you!",
  stepServed: "Served / Completed",
  stepServedDesc: "Served at your table. Enjoy your meal!",
  orderCancelled: "Order Cancelled",
  orderCancelledDefault:
    "This order was cancelled. Please speak with our staff if you need help.",
  rejectionReasonLabel: "Reason",
  cancelOrder: "Cancel Order",
  confirmCancel: "Confirm Cancel",
  keepOrder: "Keep Order",
  cancelling: "Cancelling...",
  orderSubmittedTitle: "Order Received!",
  orderSubmittedPendingDesc: "Sent to staff for confirmation at",
  payAtCounterTitle: "Pay at Counter / Table",
  payAtCounterDesc: "Settle your bill anytime with your server or at the counter.",
  addMoreToTable: "Add More Items",
  viewRunningTab: "View Running Tab",
  choosePortion: "Choose Portion",
  spiceLevel: "Spice Level",
  addonsExtras: "Add-ons / Extras",
  cookingNoteChef: "Item Note for Chef",
  cookingNotePlaceholder: "e.g. Less oil, extra crispy, no garlic...",
  addItem: "Add Item",
  updateItem: "Update Item",
  base: "Base",
  deliverTo: "Deliver to",
  paymentOptionTitle: "Payment Option",
  addToRoomBillTitle: "Add to Room Bill (Pay at Checkout)",
  addToRoomBillDesc: "Linked directly to your stay folio.",
  recommended: "Recommended",
  payNowUpiTitle: "Pay Now via UPI (GPay / PhonePe / Paytm)",
  payNowUpiDesc: "Instant settlement via QR code after confirmation.",
  placeOrderRoomBill: "Place Order & Add to Room Bill",
  roomApprovalNotice: "Your order will be confirmed by our front desk before preparation begins.",
  selectOne: "Select one",
  regularSize: "Regular",
  servingAt: "Serving at",
  phoneUpdatesHint: "Live order updates & digital bill link are sent here.",
  editSizeNote: "Edit size / note",
  addNote: "Add note",
  removeItem: "Remove",
  completeYourMeal: "Complete Your Meal",
  sizeLabel: "Size",
  sizesCount: "sizes",
  fromPrice: "From",
  runningTableTab: "Running Table Tab",
  payAfterMeal: "Pay after meal",
  payThisOrderUpi: "Pay This Order via UPI (Optional)",
  hideUpiQr: "Hide UPI QR",
};

const HI: GuestTranslations = {
  ...EN,
  welcomeTo: "आपका स्वागत है",
  table: "टेबल",
  room: "कमरा",
  exploreMenu: "मेनू देखें और ऑर्डर करें",
  addMoreItems: "और आइटम जोड़ें",
  skipToMenu: "सीधे मेनू पर जाएं",
  bookTable: "टेबल बुक करें",
  checkBill: "बिल देखें",
  callWaiter: "वेटर बुलाएं",
  runningOrder: "चल रहा टेबल ऑर्डर",
  orderSingular: "ऑर्डर",
  orderPlural: "ऑर्डर",
  viewBill: "बिल देखें",
  trackOrder: "ऑर्डर ट्रैक करें",
  call: "कॉल",
  whatsapp: "व्हाट्सएप",
  directions: "दिशा-निर्देश",
  review: "रिव्यू",
  website: "वेबसाइट",
  saveContact: "संपर्क सेव करें",
  contactSaved: "संपर्क कार्ड डाउनलोड हुआ",
  aboutVenue: "हमारे बारे में",
  gallery: "फोटो गैलरी",
  amenities: "सुविधाएं",
  openingHours: "खुलने का समय",
  openNow: "अभी खुला है",
  closedNow: "बंद है",
  today: "आज",
  closed: "बंद",
  googleReviewTitle: "क्या आपको हमारा अनुभव पसंद आया?",
  googleReviewSubtitle: "Google पर 5-स्टार रिव्यू साझा करें",
  rateUsOnGoogle: "Google पर रेटिंग दें",
  followInstagram: "Instagram पर फॉलो करें",
  instagramSubtitle: "दैनिक स्पेशल और ऑफर्स देखें",
  venueInfo: "वेन्यू",
  dineIn: "डाइन-इन",
  roomServiceLabel: "रूम सर्विस",
  waiter: "वेटर",
  bill: "बिल",
  menuTypes: {
    all_day: "ऑल-डे डाइनिंग",
    room_service: "रूम सर्विस",
    bar: "बार",
    banquet: "बैंक्वेट",
  },
  searchPlaceholder: "व्यंजन, पेय या मिठाई खोजें...",
  vegOnly: "केवल वेज",
  all: "सभी",
  veg: "वेज",
  nonVeg: "नॉन-वेज",
  egg: "अंडा",
  bestseller: "बेस्टसेलर",
  spicy: "तीखा",
  jain: "जैन",
  glutenFree: "ग्लूटेन-फ्री",
  chefSpecial: "शेफ स्पेशल",
  noItemsMatch: "कोई आइटम नहीं मिला",
  menuClosedWindow: "यह मेनू अभी सेवा समय के बाहर है।",
  resetFilters: "फ़िल्टर रीसेट करें",
  add: "जोड़ें",
  customisable: "कस्टमाइज़ करें",
  editOptions: "नोट और विकल्प बदलें",
  itemsAddedSingular: "आइटम जोड़ा",
  itemsAddedPlural: "आइटम जोड़े",
  viewCart: "कार्ट देखें",
  yourCart: "आपका कार्ट",
  cartEmptyTitle: "आपका कार्ट खाली है",
  cartEmptySubtitle: "शुरू करने के लिए मेनू से स्वादिष्ट व्यंजन जोड़ें।",
  browseMenu: "मेनू देखें",
  clearAll: "सब हटाएं",
  orderNoteLabel: "किचन के लिए ऑर्डर नोट",
  orderNotePlaceholder: "जैसे: स्टार्टर पहले लाएं, एलर्जी या विशेष निर्देश...",
  itemNoteLabel: "नोट",
  subtotal: "उप-योग",
  serviceCharge: "सर्विस चार्ज",
  total: "कुल राशि",
  proceedCheckout: "चेकआउट पर जाएं",
  checkout: "चेकआउट",
  orderLocation: "ऑर्डर स्थान",
  yourInfo: "आपका विवरण",
  nameLabel: "नाम *",
  namePlaceholder: "अपना नाम दर्ज करें",
  phoneLabel: "फ़ोन नंबर *",
  phonePlaceholder: "10 अंकों का मोबाइल नंबर",
  specialInstructions: "ऑर्डर नोट / विशेष निर्देश (वैकल्पिक)",
  specialInstructionsPlaceholder: "स्वाद या परोसने संबंधी निर्देश...",
  orderSummary: "ऑर्डर सारांश",
  totalAmount: "कुल देय राशि",
  payNoticeApproval: "तैयारी शुरू होने से पहले हमारा स्टाफ आपके ऑर्डर की पुष्टि करेगा।",
  placeOrder: "ऑर्डर करें",
  processing: "ऑर्डर भेजा जा रहा है...",
  liveOrderTracker: "लाइव ऑर्डर स्थिति",
  liveUpdates: "लाइव",
  stepPendingApproval: "स्टाफ की पुष्टि की प्रतीक्षा",
  stepPendingApprovalDesc: "हमारा स्टाफ आपके ऑर्डर की जांच कर रहा है",
  stepPreparing: "तैयार हो रहा है",
  stepPreparingDesc: "किचन में आपका भोजन तैयार किया जा रहा है",
  stepReady: "तैयार है",
  stepReadyDesc: "आपका ऑर्डर तैयार है और जल्द परोसा जाएगा!",
  stepServed: "परोसा गया / पूर्ण",
  stepServedDesc: "भोजन का आनंद लें!",
  orderCancelled: "ऑर्डर रद्द किया गया",
  orderCancelledDefault: "यह ऑर्डर रद्द कर दिया गया है। सहायता के लिए स्टाफ से संपर्क करें।",
  rejectionReasonLabel: "कारण",
  cancelOrder: "ऑर्डर रद्द करें",
  confirmCancel: "रद्द करने की पुष्टि करें",
  keepOrder: "ऑर्डर रखें",
  cancelling: "रद्द हो रहा है...",
  orderSubmittedTitle: "ऑर्डर प्राप्त हुआ!",
  orderSubmittedPendingDesc: "पुष्टि के लिए स्टाफ को भेजा गया:",
  payAtCounterTitle: "काउंटर / टेबल पर भुगतान",
  payAtCounterDesc: "आप सर्वर या काउंटर पर बिल का भुगतान कर सकते हैं।",
  addMoreToTable: "और आइटम जोड़ें",
  viewRunningTab: "चलता बिल देखें",
  choosePortion: "मात्रा चुनें",
  spiceLevel: "तीखापन",
  addonsExtras: "एक्स्ट्रा / ऐड-ऑन",
  cookingNoteChef: "शेफ के लिए आइटम नोट",
  cookingNotePlaceholder: "जैसे: कम तेल, क्रिस्पी, बिना लहसुन...",
  addItem: "आइटम जोड़ें",
  updateItem: "आइटम अपडेट करें",
  base: "सामान्य",
  deliverTo: "यहाँ पहुँचाएं",
  paymentOptionTitle: "भुगतान का विकल्प",
  addToRoomBillTitle: "रूम बिल में जोड़ें (चेकआउट पर भुगतान)",
  addToRoomBillDesc: "सीधे आपके स्टे फोलियो से जुड़ेगा।",
  recommended: "अनुशंसित",
  payNowUpiTitle: "अभी UPI से भुगतान करें (GPay / PhonePe / Paytm)",
  payNowUpiDesc: "पुष्टि के बाद QR कोड से तुरंत भुगतान करें।",
  placeOrderRoomBill: "ऑर्डर करें और रूम बिल में जोड़ें",
  roomApprovalNotice: "तैयारी शुरू होने से पहले फ्रंट डेस्क आपके ऑर्डर की पुष्टि करेगा।",
  selectOne: "एक चुनें",
  regularSize: "रेगुलर",
  servingAt: "सर्विस स्थान",
  phoneUpdatesHint: "लाइव ऑर्डर अपडेट और डिजिटल बिल लिंक यहाँ भेजे जाते हैं।",
  editSizeNote: "साइज़ / नोट बदलें",
  addNote: "नोट जोड़ें",
  removeItem: "हटाएं",
  completeYourMeal: "अपना भोजन पूरा करें",
  sizeLabel: "साइज़",
  sizesCount: "साइज़",
  fromPrice: "शुरू",
  runningTableTab: "चल रहा टेबल बिल",
  payAfterMeal: "खाने के बाद भुगतान करें",
  payThisOrderUpi: "इस ऑर्डर का UPI भुगतान (वैकल्पिक)",
  hideUpiQr: "UPI QR छुपाएं",
};

const MR: GuestTranslations = {
  ...EN,
  welcomeTo: "आपले स्वागत आहे",
  table: "टेबल",
  room: "रूम",
  exploreMenu: "मेनू पहा आणि ऑर्डर करा",
  addMoreItems: "आणखी पदार्थ जोडा",
  skipToMenu: "थेट मेनूवर जा",
  bookTable: "टेबल बुक करा",
  checkBill: "बिल पहा",
  callWaiter: "वेटर बोलवा",
  runningOrder: "सुरू असलेली टेबल ऑर्डर",
  orderSingular: "ऑर्डर",
  orderPlural: "ऑर्डर",
  viewBill: "बिल पहा",
  trackOrder: "ऑर्डर ट्रॅक करा",
  call: "कॉल",
  whatsapp: "व्हॉट्सॲप",
  directions: "दिशा",
  review: "रिव्ह्यू",
  website: "वेबसाइट",
  saveContact: "संपर्क सेव्ह करा",
  contactSaved: "संपर्क कार्ड डाउनलोड झाले",
  aboutVenue: "माहिती",
  gallery: "फोटो गॅलरी",
  amenities: "सुविधा",
  openingHours: "उघडण्याची वेळ",
  openNow: "सध्या सुरू आहे",
  closedNow: "बंद आहे",
  today: "आज",
  closed: "बंद",
  googleReviewTitle: "आमची सेवा आवडली का?",
  googleReviewSubtitle: "Google वर 5-स्टार रिव्ह्यू द्या",
  rateUsOnGoogle: "Google वर रेटिंग द्या",
  followInstagram: "Instagram वर फॉलो करा",
  instagramSubtitle: "दररोजचे स्पेशल आणि ऑफर्स पहा",
  venueInfo: "माहिती",
  dineIn: "डाइन-इन",
  roomServiceLabel: "रूम सर्व्हिस",
  waiter: "वेटर",
  bill: "बिल",
  menuTypes: {
    all_day: "ऑल-डे डायनिंग",
    room_service: "रूम सर्व्हिस",
    bar: "बार",
    banquet: "बँक्वेट",
  },
  searchPlaceholder: "पदार्थ, पेये किंवा मिठाई शोधा...",
  vegOnly: "फक्त व्हेज",
  all: "सर्व",
  veg: "व्हेज",
  nonVeg: "नॉन-व्हेज",
  egg: "अंडे",
  bestseller: "बेस्टसेलर",
  spicy: "तिखट",
  jain: "जैन",
  glutenFree: "ग्लूटेन-फ्री",
  chefSpecial: "शेफ स्पेशल",
  noItemsMatch: "कोणतेही पदार्थ सापडले नाहीत",
  menuClosedWindow: "हा मेनू सध्या सेवा वेळेबाहेर आहे.",
  resetFilters: "फिल्टर रीसेट करा",
  add: "जोडा",
  customisable: "बदल करा",
  editOptions: "टीप व पर्याय बदला",
  itemsAddedSingular: "पदार्थ जोडला",
  itemsAddedPlural: "पदार्थ जोडले",
  viewCart: "कार्ट पहा",
  yourCart: "तुमचे कार्ट",
  cartEmptyTitle: "तुमचे कार्ट रिकामे आहे",
  cartEmptySubtitle: "सुरू करण्यासाठी मेनूमधून चविष्ट पदार्थ जोडा.",
  browseMenu: "मेनू पहा",
  clearAll: "सर्व काढा",
  orderNoteLabel: "किचनसाठी ऑर्डर टीप",
  orderNotePlaceholder: "उदा. स्टार्टर आधी आणा, ॲलर्जी किंवा विशेष सूचना...",
  itemNoteLabel: "टीप",
  subtotal: "उप-एकूण",
  serviceCharge: "सर्व्हिस चार्ज",
  total: "एकूण रक्कम",
  proceedCheckout: "चेकआउट करा",
  checkout: "चेकआउट",
  orderLocation: "ऑर्डर ठिकाण",
  yourInfo: "तुमची माहिती",
  nameLabel: "नाव *",
  namePlaceholder: "तुमचे नाव लिहा",
  phoneLabel: "फोन नंबर *",
  phonePlaceholder: "10 अंकी मोबाईल नंबर",
  specialInstructions: "ऑर्डर टीप / विशेष सूचना (ऐच्छिक)",
  specialInstructionsPlaceholder: "चव किंवा सर्व्हिंगबद्दल सूचना...",
  orderSummary: "ऑर्डर सारांश",
  totalAmount: "एकूण रक्कम",
  payNoticeApproval: "जेवण तयार करण्यापूर्वी आमचा स्टाफ तुमच्या ऑर्डरची खात्री करेल.",
  placeOrder: "ऑर्डर द्या",
  processing: "ऑर्डर पाठवत आहे...",
  liveOrderTracker: "लाइव्ह ऑर्डर स्थिती",
  liveUpdates: "लाइव्ह",
  stepPendingApproval: "स्टाफच्या पुष्टीची प्रतीक्षा",
  stepPendingApprovalDesc: "आमचा स्टाफ तुमची ऑर्डर तपासत आहे",
  stepPreparing: "तयार होत आहे",
  stepPreparingDesc: "किचनमध्ये तुमचे जेवण तयार केले जात आहे",
  stepReady: "तयार आहे",
  stepReadyDesc: "तुमची ऑर्डर तयार असून लवकरच येईल!",
  stepServed: "वाढले / पूर्ण",
  stepServedDesc: "जेवणाचा आनंद घ्या!",
  orderCancelled: "ऑर्डर रद्द झाली",
  orderCancelledDefault: "ही ऑर्डर रद्द करण्यात आली आहे. मदतीसाठी स्टाफशी संपर्क साधा.",
  rejectionReasonLabel: "कारण",
  cancelOrder: "ऑर्डर रद्द करा",
  confirmCancel: "रद्द करण्याची खात्री करा",
  keepOrder: "ऑर्डर ठेवा",
  cancelling: "रद्द होत आहे...",
  orderSubmittedTitle: "ऑर्डर मिळाली!",
  orderSubmittedPendingDesc: "पुष्टीसाठी स्टाफकडे पाठवली:",
  payAtCounterTitle: "काउंटर / टेबलवर पैसे द्या",
  payAtCounterDesc: "तुम्ही वेटरकडे किंवा काउंटरवर बिल भरू शकता.",
  addMoreToTable: "आणखी पदार्थ जोडा",
  viewRunningTab: "चालू बिल पहा",
  choosePortion: "प्रमाण निवडा",
  spiceLevel: "तिखटपणा",
  addonsExtras: "अतिरिक्त पर्याय",
  cookingNoteChef: "शेफसाठी पदार्थ टीप",
  cookingNotePlaceholder: "उदा. कमी तेल, कुरकुरीत, लसूण नको...",
  addItem: "पदार्थ जोडा",
  updateItem: "अपडेट करा",
  base: "सामान्य",
  deliverTo: "येथे पोहोचवा",
  paymentOptionTitle: "पेमेंट पर्याय",
  addToRoomBillTitle: "रूम बिलामध्ये जोडा (चेकआउटवेळी भरा)",
  addToRoomBillDesc: "थेट तुमच्या स्टे फोलिओशी जोडले जाईल.",
  recommended: "शिफारस केलेले",
  payNowUpiTitle: "आता UPI ने पैसे भरा (GPay / PhonePe / Paytm)",
  payNowUpiDesc: "खात्री झाल्यानंतर QR कोडद्वारे त्वरित पेमेंट.",
  placeOrderRoomBill: "ऑर्डर करा आणि रूम बिलात जोडा",
  roomApprovalNotice: "जेवण तयार करण्यापूर्वी फ्रंट डेस्क तुमच्या ऑर्डरची खात्री करेल.",
  selectOne: "एक निवडा",
  regularSize: "रेग्युलर",
  servingAt: "सर्व्हिंग ठिकाण",
  phoneUpdatesHint: "लाइव्ह ऑर्डर अपडेट आणि डिजिटल बिल लिंक येथे पाठवले जातात.",
  editSizeNote: "साइझ / टीप बदला",
  addNote: "टीप जोडा",
  removeItem: "काढा",
  completeYourMeal: "तुमचे जेवण पूर्ण करा",
  sizeLabel: "साइझ",
  sizesCount: "साइझ",
  fromPrice: "पासून",
  runningTableTab: "चालू टेबल बिल",
  payAfterMeal: "जेवणानंतर पैसे द्या",
  payThisOrderUpi: "या ऑर्डरचे UPI पेमेंट (ऐच्छिक)",
  hideUpiQr: "UPI QR लपवा",
};

const DICTIONARY: Record<GuestLang, GuestTranslations> = {
  en: EN,
  hi: HI,
  mr: MR,
};

export function getGuestTranslations(lang: GuestLang): GuestTranslations {
  return DICTIONARY[lang] || EN;
}

export interface TranslatableMenuItem {
  name: string;
  description?: string | null;
  translations?: Record<string, { name?: string; description?: string }> | null;
}

export function getLocalizedItemText(
  item: TranslatableMenuItem,
  lang: GuestLang,
): { name: string; description: string } {
  if (lang !== "en" && item.translations && typeof item.translations === "object") {
    const entry = item.translations[lang];
    if (entry) {
      return {
        name: entry.name?.trim() || item.name,
        description: entry.description?.trim() || item.description || "",
      };
    }
  }
  return {
    name: item.name,
    description: item.description || "",
  };
}
