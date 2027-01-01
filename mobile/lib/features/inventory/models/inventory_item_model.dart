class InventoryLotSummary {
  final String? expiryDate;
  final double quantityRemaining;

  const InventoryLotSummary({
    this.expiryDate,
    required this.quantityRemaining,
  });

  factory InventoryLotSummary.fromJson(Map<String, dynamic> json) {
    return InventoryLotSummary(
      expiryDate: json['expiry_date']?.toString(),
      quantityRemaining: (json['quantity_remaining'] as num?)?.toDouble() ?? 0,
    );
  }
}

class InventoryItem {
  final String id;
  final String name;
  final String category;
  final double quantity;
  final String unit;
  final double? reorderLevel;
  final double costPerUnit;
  final String restaurantId;
  final String? barcode;
  final bool isProduced;
  final bool notificationSent;
  final String? storageLocationId;
  final List<InventoryLotSummary> lotSummaries;
  final DateTime? lastRestocked;

  const InventoryItem({
    required this.id,
    required this.name,
    required this.category,
    required this.quantity,
    required this.unit,
    this.reorderLevel,
    required this.costPerUnit,
    required this.restaurantId,
    this.barcode,
    this.isProduced = false,
    this.notificationSent = false,
    this.storageLocationId,
    this.lotSummaries = const [],
    this.lastRestocked,
  });

  bool get isOutOfStock => quantity <= 0;

  bool get isLowStock =>
      reorderLevel != null && quantity <= reorderLevel!;

  double get totalValuation => quantity * costPerUnit;

  bool get hasExpiredLot {
    final now = DateTime.now();
    for (final l in lotSummaries) {
      if (l.quantityRemaining <= 0 || l.expiryDate == null) continue;
      final dt = DateTime.tryParse(l.expiryDate!);
      if (dt != null && dt.isBefore(now)) return true;
    }
    return false;
  }

  bool get hasExpiringSoonLot {
    final now = DateTime.now();
    final week = now.add(const Duration(days: 7));
    for (final l in lotSummaries) {
      if (l.quantityRemaining <= 0 || l.expiryDate == null) continue;
      final dt = DateTime.tryParse(l.expiryDate!);
      if (dt != null && !dt.isBefore(now) && dt.isBefore(week)) return true;
    }
    return false;
  }

  InventoryItem copyWith({
    String? id,
    String? name,
    String? category,
    double? quantity,
    String? unit,
    double? reorderLevel,
    double? costPerUnit,
    String? restaurantId,
    String? barcode,
    bool? isProduced,
    bool? notificationSent,
    String? storageLocationId,
    List<InventoryLotSummary>? lotSummaries,
    DateTime? lastRestocked,
    bool clearReorderLevel = false,
    bool clearBarcode = false,
  }) {
    return InventoryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      reorderLevel:
          clearReorderLevel ? null : (reorderLevel ?? this.reorderLevel),
      costPerUnit: costPerUnit ?? this.costPerUnit,
      restaurantId: restaurantId ?? this.restaurantId,
      barcode: clearBarcode ? null : (barcode ?? this.barcode),
      isProduced: isProduced ?? this.isProduced,
      notificationSent: notificationSent ?? this.notificationSent,
      storageLocationId: storageLocationId ?? this.storageLocationId,
      lotSummaries: lotSummaries ?? this.lotSummaries,
      lastRestocked: lastRestocked ?? this.lastRestocked,
    );
  }

  factory InventoryItem.fromJson(Map<String, dynamic> json) {
    final rawLots = json['inventory_lots'];
    final summaries = <InventoryLotSummary>[];
    if (rawLots is List) {
      for (final e in rawLots) {
        if (e is Map) {
          summaries.add(
            InventoryLotSummary.fromJson(Map<String, dynamic>.from(e)),
          );
        }
      }
    }
    return InventoryItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Item',
      category: (json['category']?.toString().trim().isNotEmpty == true)
          ? json['category'].toString().trim()
          : 'Other',
      quantity: (json['quantity'] as num?)?.toDouble() ??
          double.tryParse(json['quantity']?.toString() ?? '0') ??
          0.0,
      unit: (json['unit']?.toString().trim().isNotEmpty == true)
          ? json['unit'].toString().trim()
          : 'kg',
      reorderLevel: json['reorder_level'] != null
          ? (json['reorder_level'] as num?)?.toDouble() ??
              double.tryParse(json['reorder_level'].toString())
          : null,
      costPerUnit: (json['cost_per_unit'] as num?)?.toDouble() ??
          double.tryParse(json['cost_per_unit']?.toString() ?? '0') ??
          0.0,
      restaurantId: json['restaurant_id']?.toString() ?? '',
      barcode: json['barcode']?.toString(),
      isProduced: json['is_produced'] == true,
      notificationSent: json['notification_sent'] == true,
      storageLocationId: json['storage_location_id']?.toString(),
      lotSummaries: summaries,
      lastRestocked: json['last_restocked'] != null
          ? DateTime.tryParse(json['last_restocked'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'quantity': quantity,
      'unit': unit,
      'reorder_level': reorderLevel,
      'cost_per_unit': costPerUnit,
      'restaurant_id': restaurantId,
      if (barcode != null && barcode!.trim().isNotEmpty)
        'barcode': barcode!.trim(),
      'is_produced': isProduced,
      'notification_sent': notificationSent,
      'storage_location_id': storageLocationId,
      'inventory_lots': lotSummaries
          .map((l) => {
                'expiry_date': l.expiryDate,
                'quantity_remaining': l.quantityRemaining,
              })
          .toList(),
    };
  }

  /// Valid Supabase `inventory_items` columns (`barcode` only included when set).
  Map<String, dynamic> toRemoteJson({bool includeBarcode = false}) {
    return {
      'restaurant_id': restaurantId,
      'name': name.trim().toLowerCase(),
      'category': category,
      'quantity': quantity,
      'unit': unit,
      'reorder_level': reorderLevel,
      'cost_per_unit': costPerUnit,
      'is_produced': isProduced,
      if (includeBarcode)
        'barcode': (barcode != null && barcode!.trim().isNotEmpty)
            ? barcode!.trim()
            : null,
      if (storageLocationId != null) 'storage_location_id': storageLocationId,
    };
  }
}

class InventoryLotModel {
  final String id;
  final String restaurantId;
  final String inventoryItemId;
  final String? itemName;
  final String? itemUnit;
  final String? lotNumber;
  final String purchaseDate;
  final double quantityPurchased;
  final double quantityRemaining;
  final double unitCost;
  final String? expiryDate;
  final String? notes;
  final String? supplierId;
  final String? createdAt;

  const InventoryLotModel({
    required this.id,
    required this.restaurantId,
    required this.inventoryItemId,
    this.itemName,
    this.itemUnit,
    this.lotNumber,
    required this.purchaseDate,
    required this.quantityPurchased,
    required this.quantityRemaining,
    required this.unitCost,
    this.expiryDate,
    this.notes,
    this.supplierId,
    this.createdAt,
  });

  bool get isDepleted => quantityRemaining <= 0;

  bool get isExpired {
    if (isDepleted || expiryDate == null || expiryDate!.isEmpty) return false;
    final dt = DateTime.tryParse(expiryDate!);
    return dt != null && dt.isBefore(DateTime.now());
  }

  bool get isExpiringSoon {
    if (isDepleted || isExpired || expiryDate == null || expiryDate!.isEmpty) {
      return false;
    }
    final dt = DateTime.tryParse(expiryDate!);
    return dt != null && dt.difference(DateTime.now()).inDays <= 7;
  }

  factory InventoryLotModel.fromJson(Map<String, dynamic> json) {
    final item = json['inventory_items'] ?? json['inventory_item'];
    String? iName;
    String? iUnit;
    if (item is Map) {
      iName = item['name']?.toString();
      iUnit = item['unit']?.toString();
    }
    return InventoryLotModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      inventoryItemId: json['inventory_item_id']?.toString() ?? '',
      itemName: iName,
      itemUnit: iUnit,
      lotNumber: json['lot_number']?.toString(),
      purchaseDate: json['purchase_date']?.toString() ?? '',
      quantityPurchased: (json['quantity_purchased'] as num?)?.toDouble() ?? 0,
      quantityRemaining: (json['quantity_remaining'] as num?)?.toDouble() ?? 0,
      unitCost: (json['unit_cost'] as num?)?.toDouble() ?? 0,
      expiryDate: json['expiry_date']?.toString(),
      notes: json['notes']?.toString(),
      supplierId: json['supplier_id']?.toString(),
      createdAt: json['created_at']?.toString(),
    );
  }
}

class InventoryTransactionModel {
  final String id;
  final String restaurantId;
  final String inventoryItemId;
  final String? itemName;
  final String? itemUnit;
  final String transactionType;
  final double quantityChange;
  final double unitCostAtTime;
  final double totalCost;
  final String? lotId;
  final String? notes;
  final String createdAt;

  const InventoryTransactionModel({
    required this.id,
    required this.restaurantId,
    required this.inventoryItemId,
    this.itemName,
    this.itemUnit,
    required this.transactionType,
    required this.quantityChange,
    required this.unitCostAtTime,
    required this.totalCost,
    this.lotId,
    this.notes,
    required this.createdAt,
  });

  factory InventoryTransactionModel.fromJson(Map<String, dynamic> json) {
    final item = json['inventory_items'] ?? json['inventory_item'];
    String? iName;
    String? iUnit;
    if (item is Map) {
      iName = item['name']?.toString();
      iUnit = item['unit']?.toString();
    }
    return InventoryTransactionModel(
      id: json['id']?.toString() ?? '',
      restaurantId: json['restaurant_id']?.toString() ?? '',
      inventoryItemId: json['inventory_item_id']?.toString() ?? '',
      itemName: iName,
      itemUnit: iUnit,
      transactionType: json['transaction_type']?.toString() ?? 'adjustment',
      quantityChange: (json['quantity_change'] as num?)?.toDouble() ?? 0,
      unitCostAtTime: (json['unit_cost_at_time'] as num?)?.toDouble() ?? 0,
      totalCost: (json['total_cost'] as num?)?.toDouble() ?? 0,
      lotId: json['lot_id']?.toString(),
      notes: json['notes']?.toString(),
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class InventoryAlertModel {
  final String id;
  final String alertType;
  final String message;
  final bool isRead;
  final String createdAt;
  final String itemName;
  final double itemQuantity;
  final String itemUnit;
  final double? reorderLevel;

  const InventoryAlertModel({
    required this.id,
    required this.alertType,
    required this.message,
    required this.isRead,
    required this.createdAt,
    required this.itemName,
    required this.itemQuantity,
    required this.itemUnit,
    this.reorderLevel,
  });

  factory InventoryAlertModel.fromJson(Map<String, dynamic> json) {
    final item = json['inventory_item'];
    return InventoryAlertModel(
      id: json['id']?.toString() ?? '',
      alertType: json['alert_type']?.toString() ?? 'low_stock',
      message: json['message']?.toString() ?? '',
      isRead: json['is_read'] == true,
      createdAt: json['created_at']?.toString() ?? '',
      itemName: item is Map ? (item['name']?.toString() ?? 'Unknown Item') : 'Unknown Item',
      itemQuantity: item is Map ? ((item['quantity'] as num?)?.toDouble() ?? 0) : 0,
      itemUnit: item is Map ? (item['unit']?.toString() ?? '') : '',
      reorderLevel: item is Map ? (item['reorder_level'] as num?)?.toDouble() : null,
    );
  }
}

class SupplierModel {
  final String id;
  final String name;
  final String? phone;
  final String? contactPerson;

  const SupplierModel({
    required this.id,
    required this.name,
    this.phone,
    this.contactPerson,
  });

  factory SupplierModel.fromJson(Map<String, dynamic> json) {
    return SupplierModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Supplier',
      phone: json['phone']?.toString(),
      contactPerson: json['contact_person']?.toString(),
    );
  }
}

class PurchaseOrderItemModel {
  final String id;
  final String inventoryItemId;
  final String itemName;
  final String itemUnit;
  final double quantity;
  final double unitCost;
  final double totalCost;
  final double receivedQuantity;
  final String? expiryDate;

  const PurchaseOrderItemModel({
    required this.id,
    required this.inventoryItemId,
    required this.itemName,
    required this.itemUnit,
    required this.quantity,
    required this.unitCost,
    required this.totalCost,
    required this.receivedQuantity,
    this.expiryDate,
  });

  factory PurchaseOrderItemModel.fromJson(Map<String, dynamic> json) {
    final item = json['inventory_item'];
    return PurchaseOrderItemModel(
      id: json['id']?.toString() ?? '',
      inventoryItemId: json['inventory_item_id']?.toString() ?? '',
      itemName: item is Map ? (item['name']?.toString() ?? 'Unknown Item') : 'Unknown Item',
      itemUnit: item is Map ? (item['unit']?.toString() ?? 'unit') : 'unit',
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      unitCost: (json['unit_cost'] as num?)?.toDouble() ?? 0,
      totalCost: (json['total_cost'] as num?)?.toDouble() ?? 0,
      receivedQuantity: (json['received_quantity'] as num?)?.toDouble() ?? 0,
      expiryDate: json['expiry_date']?.toString(),
    );
  }
}

class PurchaseOrderModel {
  final String id;
  final String orderNumber;
  final String status;
  final double totalAmount;
  final String orderDate;
  final String? expectedDeliveryDate;
  final String? notes;
  final String? supplierId;
  final String supplierName;
  final String? supplierPhone;
  final List<PurchaseOrderItemModel> items;

  const PurchaseOrderModel({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.totalAmount,
    required this.orderDate,
    this.expectedDeliveryDate,
    this.notes,
    this.supplierId,
    required this.supplierName,
    this.supplierPhone,
    this.items = const [],
  });

  factory PurchaseOrderModel.fromJson(Map<String, dynamic> json) {
    final sup = json['supplier'];
    final rawItems = json['purchase_order_items'];
    final items = <PurchaseOrderItemModel>[];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) {
          items.add(
            PurchaseOrderItemModel.fromJson(Map<String, dynamic>.from(e)),
          );
        }
      }
    }
    return PurchaseOrderModel(
      id: json['id']?.toString() ?? '',
      orderNumber: json['order_number']?.toString() ?? 'PO',
      status: json['status']?.toString().toLowerCase() ?? 'draft',
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
      orderDate: json['order_date']?.toString() ?? '',
      expectedDeliveryDate: json['expected_delivery_date']?.toString(),
      notes: json['notes']?.toString(),
      supplierId: json['supplier_id']?.toString(),
      supplierName: sup is Map ? (sup['name']?.toString() ?? 'Supplier') : 'Supplier',
      supplierPhone: sup is Map ? sup['phone']?.toString() : null,
      items: items,
    );
  }
}

class ExtractedBillItem {
  String itemName;
  String? brand;
  double quantity;
  String unit;
  double rate;
  double amount;
  double? packageSize;
  String? packageUnit;
  double? actualQuantity;
  String? actualUnit;
  String category;
  bool addToInventory;
  String? existingItemId;
  int matchConfidence;
  String? expiryDate;

  ExtractedBillItem({
    required this.itemName,
    this.brand,
    required this.quantity,
    required this.unit,
    required this.rate,
    required this.amount,
    this.packageSize,
    this.packageUnit,
    this.actualQuantity,
    this.actualUnit,
    this.category = 'Other',
    this.addToInventory = true,
    this.existingItemId,
    this.matchConfidence = 0,
    this.expiryDate,
  });

  factory ExtractedBillItem.fromJson(Map<String, dynamic> json) {
    final qty = (json['quantity'] as num?)?.toDouble() ?? 1;
    final rate = (json['rate'] as num?)?.toDouble() ?? 0;
    final amount = (json['amount'] as num?)?.toDouble() ?? (qty * rate);
    return ExtractedBillItem(
      itemName: json['item_name']?.toString() ?? '',
      brand: json['brand']?.toString(),
      quantity: qty,
      unit: json['unit']?.toString() ?? 'kg',
      rate: rate,
      amount: amount,
      packageSize: (json['package_size'] as num?)?.toDouble(),
      packageUnit: json['package_unit']?.toString(),
      actualQuantity: (json['actual_quantity'] as num?)?.toDouble(),
      actualUnit: json['actual_unit']?.toString(),
    );
  }
}

class ExtractedBillData {
  final String? vendorName;
  final String? vendorAddress;
  final String? vendorMobile;
  final String? vendorEmail;
  final String? invoiceNumber;
  final String? invoiceDate;
  final List<ExtractedBillItem> items;
  final double grandTotal;

  const ExtractedBillData({
    this.vendorName,
    this.vendorAddress,
    this.vendorMobile,
    this.vendorEmail,
    this.invoiceNumber,
    this.invoiceDate,
    required this.items,
    required this.grandTotal,
  });

  factory ExtractedBillData.fromJson(Map<String, dynamic> json) {
    final vendor = json['vendor'] is Map ? json['vendor'] as Map : const {};
    final invoice = json['invoice'] is Map ? json['invoice'] as Map : const {};
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    final items = rawItems
        .whereType<Map>()
        .map((e) => ExtractedBillItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final calcTotal = items.fold<double>(0, (s, i) => s + i.amount);
    return ExtractedBillData(
      vendorName: vendor['name']?.toString(),
      vendorAddress: vendor['address']?.toString(),
      vendorMobile: vendor['mobile']?.toString(),
      vendorEmail: vendor['email']?.toString(),
      invoiceNumber: invoice['number']?.toString(),
      invoiceDate: invoice['date']?.toString(),
      items: items,
      grandTotal: (json['grand_total'] as num?)?.toDouble() ?? calcTotal,
    );
  }
}

class HomemadeMaterialInput {
  final String inventoryItemId;
  final String name;
  final String unit;
  final double costPerUnit;
  double quantity;

  HomemadeMaterialInput({
    required this.inventoryItemId,
    required this.name,
    required this.unit,
    required this.costPerUnit,
    required this.quantity,
  });
}

enum InventoryTransactionType { restock, waste, correction, usage }
