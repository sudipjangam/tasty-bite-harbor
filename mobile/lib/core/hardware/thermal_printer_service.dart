import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import '../../features/financial/data/financial_models.dart'
    show
        GstRegistrationMode,
        compositionDeclaration,
        getDocumentTitle,
        isMeaningfulGstin;

enum PrinterTransport { lan, bluetooth }

class BluetoothDeviceInfo {
  final String name;
  final String address;
  const BluetoothDeviceInfo({required this.name, required this.address});

  factory BluetoothDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return BluetoothDeviceInfo(
      name: map['name']?.toString() ?? 'Unknown Device',
      address: map['address']?.toString() ?? '',
    );
  }
}

class ThermalPrinterService {
  static final ThermalPrinterService _instance =
      ThermalPrinterService._internal();
  factory ThermalPrinterService() => _instance;
  ThermalPrinterService._internal();

  static const MethodChannel _btChannel = MethodChannel(
    'com.swadeshisolutions.app/bluetooth_printer',
  );

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  bool get isBluetoothSupported => !kIsWeb && Platform.isAndroid;

  PrinterTransport activeTransport = PrinterTransport.lan;
  String? configuredLanIp = '192.168.1.100';
  bool autoConnectEnabled = true;

  // Paper width: 32 columns for 58mm (2-inch), 48 columns for 80mm (3-inch)
  int paperWidth = 32;

  bool _prefsInitialized = false;
  Future<void>? _initFuture;
  bool _paperWidthOverridden = false;
  String? _connectedBtAddress;
  String? _connectedBtName;
  bool _intentionalDisconnect = false;
  Future<bool>? _inFlightReconnect;
  int _connectionGeneration = 0;

  String? get connectedBtAddress => _connectedBtAddress;
  String? get connectedBtName => _connectedBtName;

  /// Load persisted printer settings and previous Bluetooth printer (cached after first run)
  Future<void> initPreferences({bool forceRefresh = false}) {
    if (_prefsInitialized && !forceRefresh) return Future.value();
    if (_initFuture != null && !forceRefresh) return _initFuture!;
    final future = _doInitPreferences();
    _initFuture = future;
    future.whenComplete(() {
      if (identical(_initFuture, future)) _initFuture = null;
    });
    return future;
  }

  Future<void> _doInitPreferences() async {
    try {
      final results = await Future.wait([
        _storage.read(key: 'printer_paper_width'),
        _storage.read(key: 'printer_auto_connect'),
        _storage.read(key: 'printer_transport'),
        _storage.read(key: 'printer_lan_ip'),
        _storage.read(key: 'last_bt_address'),
        _storage.read(key: 'last_bt_name'),
      ]);
      final savedWidth = results[0];
      if (savedWidth != null && !_paperWidthOverridden) {
        paperWidth = int.tryParse(savedWidth) == 48 ? 48 : 32;
      }
      final savedAuto = results[1];
      if (savedAuto != null) {
        autoConnectEnabled = savedAuto != 'false';
      }
      final savedTransport = results[2];
      if (savedTransport == 'bluetooth' && isBluetoothSupported) {
        activeTransport = PrinterTransport.bluetooth;
      } else if (savedTransport == 'lan') {
        activeTransport = PrinterTransport.lan;
      }
      final savedLanIp = results[3];
      if (savedLanIp != null && savedLanIp.isNotEmpty) {
        configuredLanIp = savedLanIp;
      }
      final savedAddr = results[4];
      final savedName = results[5];
      if (savedAddr != null && savedAddr.isNotEmpty) {
        _connectedBtAddress = savedAddr;
        _connectedBtName = savedName;
        if (savedTransport == null && isBluetoothSupported) {
          activeTransport = PrinterTransport.bluetooth;
        }
      }
      _prefsInitialized = true;
    } catch (e) {
      debugPrint('[ThermalPrinter] initPreferences error: $e');
    }
  }

  /// Change and persist paper width (32 for 58mm, 48 for 80mm)
  Future<void> setPaperWidth(int width) async {
    _paperWidthOverridden = true;
    paperWidth = (width == 48) ? 48 : 32;
    await _storage.write(
      key: 'printer_paper_width',
      value: paperWidth.toString(),
    );
  }

  /// Toggle and persist automatic Bluetooth printer reconnect on launch/resume.
  Future<void> setAutoConnectEnabled(bool enabled) async {
    autoConnectEnabled = enabled;
    await _storage.write(
      key: 'printer_auto_connect',
      value: enabled ? 'true' : 'false',
    );
  }

  /// Set and persist preferred active transport (Bluetooth or LAN).
  Future<void> setActiveTransport(PrinterTransport transport) async {
    activeTransport = transport;
    await _storage.write(key: 'printer_transport', value: transport.name);
  }

  /// Save and persist LAN printer IP address.
  Future<void> setConfiguredLanIp(String ip) async {
    final trimmed = ip.trim();
    if (trimmed.isEmpty) return;
    configuredLanIp = trimmed;
    await _storage.write(key: 'printer_lan_ip', value: trimmed);
  }

  /// Opens OS Bluetooth Settings on Android so staff can pair a new thermal printer.
  Future<bool> openBluetoothSettings() async {
    if (!isBluetoothSupported) return false;
    try {
      final ok = await _btChannel.invokeMethod<bool>('openBluetoothSettings');
      return ok == true;
    } catch (e) {
      debugPrint('[ThermalPrinter] openBluetoothSettings error: $e');
      return false;
    }
  }

  // ─── Bluetooth Permissions & Discovery ─────────────────────────────────────

  /// Explicitly requests BLUETOOTH_CONNECT and BLUETOOTH_SCAN on Android 12+ (API 31+)
  Future<bool> requestBluetoothPermissions() async {
    if (!isBluetoothSupported) return false;
    try {
      final bool? granted = await _btChannel.invokeMethod<bool>(
        'requestBluetoothPermissions',
      );
      return granted == true;
    } catch (e) {
      debugPrint('[ThermalPrinter] requestBluetoothPermissions error: $e');
      return false;
    }
  }

  /// Get list of paired / bonded Bluetooth devices on Android
  Future<List<BluetoothDeviceInfo>> getBondedBluetoothDevices({
    bool requestPermission = true,
  }) async {
    if (!isBluetoothSupported) return [];
    try {
      if (requestPermission) {
        await requestBluetoothPermissions();
      }

      final List<dynamic>? list = await _btChannel.invokeListMethod(
        'getBondedDevices',
      );
      if (list == null) return [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => BluetoothDeviceInfo.fromMap(m))
          .toList();
    } catch (e) {
      debugPrint('[ThermalPrinter] getBondedBluetoothDevices failed: $e');
      return [];
    }
  }

  /// Connect to Bluetooth printer by MAC address
  Future<bool> connectBluetooth(String address, {String? deviceName}) async {
    if (!isBluetoothSupported) return false;
    final int generation = ++_connectionGeneration;
    try {
      final bool? success = await _btChannel.invokeMethod<bool>('connect', {
        'address': address,
      });

      // Cancellation check: if user called disconnect or a newer connect was triggered while in flight
      if (generation != _connectionGeneration || _intentionalDisconnect) {
        try {
          await _btChannel.invokeMethod('disconnect');
        } catch (_) {}
        return false;
      }

      if (success == true) {
        _connectedBtAddress = address;
        _connectedBtName = deviceName ?? address;
        _intentionalDisconnect = false;
        activeTransport = PrinterTransport.bluetooth;
        try {
          await _storage.write(key: 'printer_transport', value: 'bluetooth');
          await _storage.write(key: 'last_bt_address', value: address);
          if (deviceName != null) {
            await _storage.write(key: 'last_bt_name', value: deviceName);
          }
        } catch (_) {}
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[ThermalPrinter] connectBluetooth failed: $e');
      return false;
    }
  }

  /// Disconnect Bluetooth printer and reset transport to LAN
  Future<bool> disconnectBluetooth() async {
    _connectionGeneration++;
    _intentionalDisconnect = true;
    _connectedBtAddress = null;
    _connectedBtName = null;
    activeTransport = PrinterTransport.lan;
    if (!isBluetoothSupported) return true;
    try {
      await _btChannel.invokeMethod('disconnect');
      try {
        await _storage.delete(key: 'last_bt_address');
        await _storage.delete(key: 'last_bt_name');
        await _storage.write(key: 'printer_transport', value: 'lan');
      } catch (_) {}
      return true;
    } catch (e) {
      debugPrint('[ThermalPrinter] disconnectBluetooth failed: $e');
      return false;
    }
  }

  /// Check if Bluetooth printer is actively connected
  Future<bool> isBluetoothConnected() async {
    if (!isBluetoothSupported) return false;
    try {
      final bool? connected = await _btChannel.invokeMethod<bool>(
        'isConnected',
      );
      return connected == true;
    } catch (e) {
      return false;
    }
  }

  /// Silently auto-reconnects to the last used printer in background (shared in-flight Future)
  Future<bool> autoReconnect() {
    if (!autoConnectEnabled || !isBluetoothSupported) {
      return Future.value(false);
    }
    if (_inFlightReconnect != null) return _inFlightReconnect!;
    _inFlightReconnect = _doAutoReconnect().whenComplete(() {
      _inFlightReconnect = null;
    });
    return _inFlightReconnect!;
  }

  Future<bool> _doAutoReconnect() async {
    if (!autoConnectEnabled || _intentionalDisconnect || !isBluetoothSupported) {
      return false;
    }
    try {
      final isConn = await isBluetoothConnected();
      if (isConn) return true;
      return await autoConnectPairedPrinter(requestPermission: false);
    } catch (e) {
      debugPrint('[ThermalPrinter] autoReconnect error: $e');
      return false;
    }
  }

  /// Print ESC/POS byte buffer to Bluetooth printer
  Future<bool> printOverBluetooth(Uint8List bytes) async {
    if (!isBluetoothSupported) return false;
    try {
      final bool? success = await _btChannel.invokeMethod<bool>('printBytes', {
        'bytes': bytes,
      });
      return success == true;
    } catch (e) {
      debugPrint('[ThermalPrinter] printOverBluetooth failed: $e');
      return false;
    }
  }

  /// Attempts to auto-connect to an already-paired printer
  Future<bool> autoConnectPairedPrinter({bool requestPermission = false}) async {
    if (_intentionalDisconnect || !isBluetoothSupported) return false;
    try {
      final devices = await getBondedBluetoothDevices(
        requestPermission: requestPermission,
      );
      if (devices.isEmpty) return false;

      // 1. Check saved printer from secure storage or memory
      final savedAddr = _connectedBtAddress ?? await _storage.read(key: 'last_bt_address');
      if (savedAddr != null && savedAddr.isNotEmpty) {
        final match = devices.firstWhere(
          (d) => d.address == savedAddr,
          orElse: () => const BluetoothDeviceInfo(name: '', address: ''),
        );
        if (match.address.isNotEmpty) {
          return await connectBluetooth(match.address, deviceName: match.name);
        }
      }

      // 2. Look for printer names matching common thermal printer models
      // Narrowed heuristic: specific prefixes, excluding generic "pos" and "bluetooth"
      final printerMatch = devices.firstWhere((d) {
        final name = d.name.toLowerCase();
        return name.startsWith('kpc') ||
            name.startsWith('cn8') ||
            name.contains('print') ||
            name.contains('mpt') ||
            name.contains('rpp') ||
            name.contains('thermal');
      }, orElse: () => const BluetoothDeviceInfo(name: '', address: ''));

      if (printerMatch.address.isNotEmpty) {
        debugPrint(
          '[ThermalPrinter] Auto-connecting to identified printer: ${printerMatch.name}',
        );
        return await connectBluetooth(
          printerMatch.address,
          deviceName: printerMatch.name,
        );
      }
      return false;
    } catch (e) {
      debugPrint('[ThermalPrinter] Auto-connect error: $e');
      return false;
    }
  }

  // ─── LAN / WiFi TCP Socket Printing ──────────────────────────────────────────

  /// Test connectivity to a LAN/WiFi thermal printer on port 9100
  Future<bool> testLanPrinter(String ip, {int port = 9100}) async {
    try {
      final socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(seconds: 2),
      );
      socket.destroy();
      return true;
    } catch (e) {
      debugPrint('[ThermalPrinter] Ping failed: $e');
      return false;
    }
  }

  /// Print ESC/POS byte buffer to LAN/WiFi printer
  Future<bool> printOverLan({
    required String ip,
    int port = 9100,
    required Uint8List bytes,
  }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 2500),
      );
      socket.add(bytes);
      await socket.flush();
      await Future.delayed(const Duration(milliseconds: 80));
      socket.destroy();
      return true;
    } catch (e) {
      debugPrint('[ThermalPrinter] Print failed: $e');
      socket?.destroy();
      return false;
    }
  }

  // ─── Unified Printing Method ───────────────────────────────────────────────

  /// Non-blocking fire-and-forget print so offline/sleeping printers never stall checkout UI.
  void printBufferBackground({
    required Uint8List bytes,
    String? lanIp,
    int lanPort = 9100,
    void Function(bool ok)? onDone,
  }) {
    unawaited(
      printBuffer(bytes: bytes, lanIp: lanIp, lanPort: lanPort)
          .then((ok) {
            onDone?.call(ok);
            return ok;
          })
          .catchError((Object e) {
            debugPrint('[ThermalPrinter] bg print failed: $e');
            onDone?.call(false);
            return false;
          }),
    );
  }

  /// Print bytes over currently active transport (Bluetooth or LAN)
  Future<bool> printBuffer({
    required Uint8List bytes,
    String? lanIp,
    int lanPort = 9100,
  }) async {
    if (activeTransport == PrinterTransport.bluetooth) {
      var isConn = await isBluetoothConnected();
      if (!isConn) {
        // Transparent auto-reconnect before sending bytes (bounded so UI never hangs)
        isConn = await autoReconnect().timeout(
          const Duration(seconds: 3),
          onTimeout: () => false,
        );
        if (!isConn) {
          isConn = await isBluetoothConnected();
        }
      }
      if (!isConn) {
        debugPrint('[ThermalPrinter] Bluetooth printer not connected after auto-reconnect');
        return false;
      }
      return printOverBluetooth(bytes);
    } else {
      final targetIp = (lanIp != null && lanIp.isNotEmpty)
          ? lanIp
          : configuredLanIp;
      if (targetIp == null || targetIp.isEmpty) return false;
      return printOverLan(ip: targetIp, port: lanPort, bytes: bytes);
    }
  }

  // ─── Text & ESC/POS Formatting ─────────────────────────────────────────────

  /// Encode text safely for ESC/POS receipt printers without throwing
  List<int> _encodeText(String text) {
    final sanitized = text
        .replaceAll('₹', 'Rs.')
        .replaceAll('•', '-')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('★', '*')
        .replaceAll('⚡', '!')
        .replaceAll('🥦', '')
        .replaceAll('🍗', '');

    // Replace any remaining non-Latin-1 character with '?'
    final buffer = StringBuffer();
    for (int i = 0; i < sanitized.length; i++) {
      final code = sanitized.codeUnitAt(i);
      if (code <= 0xFF) {
        buffer.writeCharCode(code);
      } else {
        buffer.write('?');
      }
    }
    return latin1.encode(buffer.toString());
  }

  /// Generate ESC/POS invoice receipt matching web app / Image 8 1:1.
  /// All new parameters are optional for full backward compatibility.
  Uint8List buildReceiptBytes({
    required String restaurantName,
    String? restaurantAddress,
    String? restaurantPhone,
    String? restaurantGstin,
    required String orderNumber,
    String? tableName,
    String? customerName,
    String? customerMobile,
    String? serverName,
    DateTime? orderDate,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    double discount = 0.0,
    double promoDiscount = 0.0,
    double manualDiscount = 0.0,
    double loyaltyDiscount = 0.0,
    double tax = 0.0,
    double cgst = 0.0,
    double sgst = 0.0,
    double tipAmount = 0.0,
    double roundOff = 0.0,
    double customAdjustment = 0.0,
    String? paymentMethod,
    required double total,
    String? upiId,
    int? customWidth,
    String? documentTitle,
    String? gstRegistrationType,
    String? buyerGstin,
    double? gstRate,
  }) {
    final W = customWidth ?? paperWidth; // 32 for 58mm, 48 for 80mm
    final sep = '${'-' * W}\n';

    final rawReg = (gstRegistrationType ?? '').trim().toLowerCase();
    final GstRegistrationMode resolvedMode;
    if (rawReg == 'none' || rawReg == 'composition' || rawReg == 'regular') {
      resolvedMode = GstRegistrationMode.fromDb(rawReg);
    } else if (isMeaningfulGstin(restaurantGstin) &&
        ((cgst + sgst) > 0 || tax > 0)) {
      resolvedMode = GstRegistrationMode.regular;
    } else {
      resolvedMode = GstRegistrationMode.none;
    }
    final resolvedTitle =
        (documentTitle != null && documentTitle.trim().isNotEmpty)
            ? documentTitle.trim().toUpperCase()
            : getDocumentTitle(resolvedMode);
    final showRestaurantGstin = resolvedMode != GstRegistrationMode.none &&
        isMeaningfulGstin(restaurantGstin);
    final cleanedBuyerGstin = (buyerGstin ?? '').trim().toUpperCase();
    final showBuyerGstin = resolvedMode == GstRegistrationMode.regular &&
        cleanedBuyerGstin.isNotEmpty;

    List<String> wrapLines(String text, int maxWidth) {
      final words = text.trim().split(RegExp(r'\s+'));
      final lines = <String>[];
      var current = '';
      for (final word in words) {
        if (current.isEmpty) {
          current = word;
        } else if (current.length + 1 + word.length <= maxWidth) {
          current = '$current $word';
        } else {
          lines.add(current);
          current = word;
        }
      }
      if (current.isNotEmpty) lines.add(current);
      return lines;
    }

    String row2(String left, String right) {
      final pad = (W - left.length - right.length).clamp(1, W);
      return '$left${' ' * pad}$right\n';
    }

    String formatItemRow(String name, String qty, String rate, String amt) {
      final qLen = W == 32 ? 3 : 4;
      final rLen = W == 32 ? 5 : 7;
      final aLen = W == 32 ? 6 : 8;
      final restLen = 1 + qLen + 1 + rLen + 1 + aLen;
      final nameLen = W - restLen;

      final n = (name.length > nameLen ? name.substring(0, nameLen) : name)
          .padRight(nameLen);
      final q = (qty.length > qLen ? qty.substring(0, qLen) : qty)
          .padLeft(qLen);
      final r = (rate.length > rLen ? rate.substring(0, rLen) : rate)
          .padLeft(rLen);
      final a = (amt.length > aLen ? amt.substring(0, aLen) : amt)
          .padLeft(aLen);

      return '$n $q $r $a\n';
    }

    final List<int> bytes = [];

    // ESC @: Initialize printer
    bytes.addAll([0x1B, 0x40]);

    // 1. Header (centered)
    bytes.addAll([0x1B, 0x61, 0x01]);
    bytes.addAll([0x1D, 0x21, 0x01]); // Double height
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold on
    bytes.addAll(_encodeText('$restaurantName\n'));
    bytes.addAll([0x1D, 0x21, 0x00]); // Normal text
    bytes.addAll([0x1B, 0x45, 0x00]); // Bold off

    if (restaurantAddress != null && restaurantAddress.isNotEmpty) {
      bytes.addAll(_encodeText('$restaurantAddress\n'));
    }
    if (restaurantPhone != null && restaurantPhone.isNotEmpty) {
      bytes.addAll(_encodeText('Ph: $restaurantPhone\n'));
    }
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold on
    bytes.addAll(_encodeText('$resolvedTitle\n'));
    bytes.addAll([0x1B, 0x45, 0x00]); // Bold off
    if (showRestaurantGstin) {
      bytes.addAll(_encodeText('GSTIN: ${restaurantGstin!.trim()}\n'));
    }
    if (resolvedMode == GstRegistrationMode.composition) {
      for (final line in wrapLines(compositionDeclaration, W)) {
        bytes.addAll(_encodeText('$line\n'));
      }
    }

    bytes.addAll(_encodeText(sep));

    // 2. Metadata (left aligned)
    bytes.addAll([0x1B, 0x61, 0x00]);
    final displayTable = (tableName != null && tableName.isNotEmpty)
        ? (tableName.toLowerCase().startsWith('table')
            ? tableName
            : 'Table $tableName')
        : (customerName != null && customerName.isNotEmpty
            ? customerName
            : 'POS');

    final leftBill = 'Bill#: #$orderNumber';
    final rightTarget = 'To: $displayTable';
    if (leftBill.length + rightTarget.length + 1 <= W) {
      bytes.addAll(_encodeText(row2(leftBill, rightTarget)));
    } else {
      bytes.addAll(_encodeText('$leftBill\n$rightTarget\n'));
    }

    final now = orderDate ?? DateTime.now();
    final dateStr = 'Date: ${DateFormat('dd MMM yyyy').format(now)}';
    final timeStr = 'Time: ${DateFormat('hh:mm a').format(now).toLowerCase()}';
    if (dateStr.length + timeStr.length + 1 <= W) {
      bytes.addAll(_encodeText(row2(dateStr, timeStr)));
    } else {
      bytes.addAll(_encodeText('$dateStr  $timeStr\n'));
    }

    final sLine =
        (serverName != null && serverName.isNotEmpty) ? 'Server: $serverName' : '';
    final mLine = (customerMobile != null && customerMobile.isNotEmpty)
        ? 'Ph: $customerMobile'
        : '';
    if (sLine.isNotEmpty && mLine.isNotEmpty && sLine.length + mLine.length + 1 <= W) {
      bytes.addAll(_encodeText(row2(sLine, mLine)));
    } else {
      if (sLine.isNotEmpty) bytes.addAll(_encodeText('$sLine\n'));
      if (mLine.isNotEmpty) bytes.addAll(_encodeText('$mLine\n'));
    }

    if (customerName != null &&
        customerName.isNotEmpty &&
        customerName != displayTable &&
        !displayTable.contains(customerName)) {
      bytes.addAll(_encodeText('Guest: $customerName\n'));
    }
    if (showBuyerGstin) {
      bytes.addAll(_encodeText('Buyer GSTIN: $cleanedBuyerGstin\n'));
    }

    bytes.addAll(_encodeText(sep));

    // 3. Items table header
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold on
    bytes.addAll(_encodeText(formatItemRow('Item', 'Qty', 'Rate', 'Amt')));
    bytes.addAll([0x1B, 0x45, 0x00]); // Bold off
    bytes.addAll(_encodeText(sep));

    // 4. Items
    for (final item in items) {
      final isComp = item['is_complimentary'] == true ||
          item['isComplimentary'] == true;
      final baseName = item['name']?.toString() ?? 'Item';
      final name = isComp ? '$baseName [COMP]' : baseName;
      final qtyRaw = item['qty'] ?? item['quantity'] ?? 1;
      final qtyNum =
          qtyRaw is num ? qtyRaw.toDouble() : (double.tryParse(qtyRaw.toString()) ?? 1.0);
      final qty = qtyNum == qtyNum.roundToDouble()
          ? qtyNum.toInt().toString()
          : qtyNum.toStringAsFixed(1);
      final rateRaw = isComp
          ? 0.0
          : (item['custom_price'] ??
              item['customPrice'] ??
              item['rate'] ??
              item['price'] ??
              0.0);
      final rateVal = rateRaw is num
          ? rateRaw.toDouble()
          : (double.tryParse(rateRaw.toString()) ?? 0.0);
      final rate = rateVal.toStringAsFixed(0);
      final amtRaw = isComp
          ? 0.0
          : (item['amount'] ?? (rateVal * qtyNum));
      final amtVal = amtRaw is num
          ? amtRaw.toDouble()
          : (double.tryParse(amtRaw.toString()) ?? 0.0);
      final amt = amtVal.toStringAsFixed(0);

      bytes.addAll(_encodeText(formatItemRow(name, qty, rate, amt)));

      final notes = item['notes']?.toString().trim() ?? '';
      if (notes.isNotEmpty) {
        bytes.addAll(_encodeText('  * $notes\n'));
      }
    }

    bytes.addAll(_encodeText(sep));

    // 5. Totals breakdown
    bytes.addAll(_encodeText(row2('Sub Total:', subtotal.toStringAsFixed(2))));

    final hasSplitDiscounts =
        promoDiscount > 0 || manualDiscount > 0 || loyaltyDiscount > 0;
    if (hasSplitDiscounts) {
      if (promoDiscount > 0) {
        bytes.addAll(
          _encodeText(row2('Promo Discount:', '-${promoDiscount.toStringAsFixed(2)}')),
        );
      }
      if (manualDiscount > 0) {
        bytes.addAll(
          _encodeText(row2('Manual Discount:', '-${manualDiscount.toStringAsFixed(2)}')),
        );
      }
      if (loyaltyDiscount > 0) {
        bytes.addAll(
          _encodeText(row2('Loyalty Discount:', '-${loyaltyDiscount.toStringAsFixed(2)}')),
        );
      }
    } else if (discount > 0) {
      bytes.addAll(
        _encodeText(row2('Discount:', '-${discount.toStringAsFixed(2)}')),
      );
    }

    if (resolvedMode == GstRegistrationMode.regular) {
      final hasRate = gstRate != null && gstRate > 0;
      String fmtHalf(double r) {
        final h = r / 2.0;
        return h == h.roundToDouble()
            ? '${h.toInt()}%'
            : '${h.toStringAsFixed(1)}%';
      }

      final cgstLabel = hasRate ? 'CGST (${fmtHalf(gstRate)}):' : 'CGST:';
      final sgstLabel = hasRate ? 'SGST (${fmtHalf(gstRate)}):' : 'SGST:';
      if (cgst > 0) {
        bytes.addAll(_encodeText(row2(cgstLabel, cgst.toStringAsFixed(2))));
      }
      if (sgst > 0) {
        bytes.addAll(_encodeText(row2(sgstLabel, sgst.toStringAsFixed(2))));
      } else if (cgst <= 0 && tax > 0) {
        final halfTax = tax / 2.0;
        bytes.addAll(_encodeText(row2(cgstLabel, halfTax.toStringAsFixed(2))));
        bytes.addAll(
          _encodeText(row2(sgstLabel, (tax - halfTax).toStringAsFixed(2))),
        );
      }
    }

    if (tipAmount > 0) {
      bytes.addAll(_encodeText(row2('Tip / Gratuity:', tipAmount.toStringAsFixed(2))));
    }
    if (roundOff.abs() >= 0.005) {
      final sign = roundOff >= 0 ? '+' : '';
      bytes.addAll(_encodeText(row2('Round Off:', '$sign${roundOff.toStringAsFixed(2)}')));
    }
    if (customAdjustment.abs() >= 0.005) {
      final sign = customAdjustment >= 0 ? '+' : '';
      bytes.addAll(
        _encodeText(row2('Custom Adjustment:', '$sign${customAdjustment.toStringAsFixed(2)}')),
      );
    }
    if (paymentMethod != null && paymentMethod.trim().isNotEmpty) {
      bytes.addAll(_encodeText(row2('Payment:', paymentMethod.trim().toUpperCase())));
    }

    bytes.addAll(_encodeText(sep));

    // 6. Bold double-height Net Amount
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold on
    bytes.addAll([0x1D, 0x21, 0x01]); // Double height
    bytes.addAll(_encodeText(row2('Net Amount:', 'Rs.${total.toStringAsFixed(2)}')));
    bytes.addAll([0x1D, 0x21, 0x00]); // Normal text
    bytes.addAll([0x1B, 0x45, 0x00]); // Bold off
    bytes.addAll(_encodeText(sep));

    // 7. Optional ESC/POS GS ( k UPI QR Code
    final cleanUpi = upiId?.trim() ?? '';
    if (cleanUpi.isNotEmpty && total > 0) {
      final upiUrl =
          'upi://pay?pa=$cleanUpi&pn=${Uri.encodeComponent(restaurantName)}&am=${total.toStringAsFixed(2)}&cu=INR';
      bytes.addAll([0x1B, 0x61, 0x01]); // Center
      bytes.addAll(_encodeText('Scan QR to pay\n'));

      final upiBytes = _encodeText(upiUrl);
      final dataLen = upiBytes.length + 3;
      final lenL = dataLen & 0xFF;
      final lenH = (dataLen >> 8) & 0xFF;

      // Module size 4
      bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x04]);
      // Error correction level M
      bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]);
      // Store QR data
      bytes.addAll([0x1D, 0x28, 0x6B, lenL, lenH, 0x31, 0x50, 0x30, ...upiBytes]);
      // Print QR
      bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);
      bytes.addAll(_encodeText('\n'));
      bytes.addAll(_encodeText(sep));
    }

    // 8. Footer + partial cut
    bytes.addAll([0x1B, 0x61, 0x01]); // Center
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold
    bytes.addAll(_encodeText('Thank You! Please visit again\n\n\n'));
    bytes.addAll([0x1B, 0x45, 0x00]); // Bold off

    // GS V A 3: Partial cut with feed
    bytes.addAll([0x1D, 0x56, 0x41, 0x03]);

    return Uint8List.fromList(bytes);
  }

  /// Generate ESC/POS Kitchen Order Ticket (KOT)
  Uint8List buildKOTBytes({
    required String tableName,
    required String serverName,
    required String orderType,
    required int roundNumber,
    required List<Map<String, dynamic>> items,
    bool isAddition = false,
    int? customWidth,
  }) {
    final W = customWidth ?? paperWidth;
    final List<int> bytes = [];

    // ESC @: Initialize printer
    bytes.addAll([0x1B, 0x40]);

    // ESC a 1: Center alignment
    bytes.addAll([0x1B, 0x61, 0x01]);

    // Double height & width text
    bytes.addAll([0x1D, 0x21, 0x11]);
    bytes.addAll(_encodeText(isAddition || roundNumber > 1
        ? '*** ADDITION ***\n'
        : '*** KITCHEN ORDER ***\n'));

    // Normal text
    bytes.addAll([0x1D, 0x21, 0x00]);
    bytes.addAll(_encodeText('Table: $tableName | Round: #$roundNumber\n'));
    bytes.addAll(
      _encodeText('Type: ${orderType.toUpperCase()} | Server: $serverName\n'),
    );
    bytes.addAll(
      _encodeText(
        'Time: ${DateTime.now().toLocal().toString().substring(11, 16)}\n',
      ),
    );
    final sep = '${'=' * W}\n';
    bytes.addAll(_encodeText(sep));

    // ESC a 0: Left alignment
    bytes.addAll([0x1B, 0x61, 0x00]);

    // Bold large items
    int totalCount = 0;
    for (final item in items) {
      final name = item['name']?.toString() ?? 'Item';
      final qty = item['quantity'] ?? item['qty'] ?? 1;
      final notes = item['notes']?.toString();
      final priority = (item['priority'] ?? 'normal').toString().toLowerCase();
      final isHalf = item['is_half'] == true || item['isHalf'] == true;
      final isComp =
          item['is_complimentary'] == true || item['isComplimentary'] == true;
      totalCount += (qty is int ? qty : int.tryParse(qty.toString()) ?? 1);

      final tags = <String>[];
      if (priority == 'first') tags.add('1ST');
      if (priority == 'last') tags.add('LAST');
      if (isHalf) tags.add('1/2');
      if (isComp) tags.add('COMP');
      final tagPrefix = tags.isEmpty ? '' : '[${tags.join('/')}] ';

      bytes.addAll([0x1D, 0x21, 0x01]); // Double height
      bytes.addAll(_encodeText('$qty x $tagPrefix$name\n'));
      bytes.addAll([0x1D, 0x21, 0x00]); // Normal

      if (notes != null && notes.isNotEmpty) {
        bytes.addAll(_encodeText('   * Note: $notes\n'));
      }
    }

    bytes.addAll(_encodeText(sep));
    if (isAddition || roundNumber > 1) {
      bytes.addAll([0x1B, 0x61, 0x01]); // Center
      bytes.addAll(_encodeText('** ADDITION ONLY ($totalCount items) **\n'));
    }
    bytes.addAll(_encodeText('\n\n\n'));

    // GS V A 3: Partial paper cut
    bytes.addAll([0x1D, 0x56, 0x41, 0x03]);

    return Uint8List.fromList(bytes);
  }

  /// Build ESC/POS runner/kitchen slip for table shift, merge, or swap.
  Uint8List buildTableShiftSlipBytes({
    required String fromTable,
    required String toTable,
    String mode = 'shift',
    String? serverName,
    String? reason,
    int? itemsCount,
    int? customWidth,
  }) {
    final W = customWidth ?? paperWidth;
    final sep = '${'-' * W}\n';
    final verb = mode == 'merge'
        ? 'TABLE MERGE'
        : mode == 'swap'
            ? 'TABLE SWAP'
            : 'TABLE SHIFT';
    final now = DateTime.now();
    final dateStr = DateFormat('dd MMM yyyy').format(now);
    final timeStr = DateFormat('hh:mm a').format(now);

    final List<int> bytes = [];
    bytes.addAll([0x1B, 0x40]); // ESC @
    bytes.addAll([0x1B, 0x61, 0x01]); // Center
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold
    bytes.addAll(_encodeText('*** $verb ***\n'));
    bytes.addAll([0x1B, 0x45, 0x00]);
    bytes.addAll(_encodeText(sep));
    bytes.addAll([0x1B, 0x61, 0x00]); // Left
    bytes.addAll([0x1B, 0x45, 0x01]);
    bytes.addAll(_encodeText('FROM: $fromTable\n'));
    bytes.addAll(_encodeText('TO:   $toTable\n'));
    bytes.addAll([0x1B, 0x45, 0x00]);
    bytes.addAll(_encodeText(sep));
    bytes.addAll(_encodeText('By: ${serverName ?? "Staff"}\n'));
    bytes.addAll(_encodeText('$dateStr $timeStr\n'));
    if (itemsCount != null) {
      bytes.addAll(_encodeText('Active Items: $itemsCount\n'));
    }
    if (reason != null && reason.trim().isNotEmpty) {
      bytes.addAll(_encodeText('Reason: ${reason.trim()}\n'));
    }
    bytes.addAll(_encodeText('\n\n\n'));
    bytes.addAll([0x1D, 0x56, 0x41, 0x03]); // Partial cut
    return Uint8List.fromList(bytes);
  }

  /// Print a compact runner/kitchen slip when a table is shifted, merged, or swapped.
  Future<bool> printTableShiftSlip({
    required String fromTable,
    required String toTable,
    String mode = 'shift',
    String? serverName,
    String? reason,
    int? itemsCount,
    int? customWidth,
  }) async {
    try {
      final bytes = buildTableShiftSlipBytes(
        fromTable: fromTable,
        toTable: toTable,
        mode: mode,
        serverName: serverName,
        reason: reason,
        itemsCount: itemsCount,
        customWidth: customWidth,
      );
      return await printBuffer(bytes: bytes);
    } catch (e) {
      debugPrint('[ThermalPrinter] printTableShiftSlip error: $e');
      return false;
    }
  }

  /// Generate ESC/POS Daily Summary / Analytics Summary Report
  Uint8List buildDailySummaryReceiptBytes({
    required String restaurantName,
    String? restaurantAddress,
    String title = 'DAILY SUMMARY (Z-REPORT)',
    required String periodLabel,
    required int totalOrders,
    int ncOrders = 0,
    required double grossSales,
    double discountTotal = 0.0,
    required double netRevenue,
    double cashTotal = 0.0,
    double upiTotal = 0.0,
    double cardTotal = 0.0,
    double otherTotal = 0.0,
    List<Map<String, dynamic>> topItems = const [],
    int? customWidth,
  }) {
    final w = customWidth ?? paperWidth;
    final sep = '${'-' * w}\n';
    final dSep = '${'=' * w}\n';

    String row2(String left, String right) {
      final pad = (w - left.length - right.length).clamp(1, w);
      return '$left${' ' * pad}$right\n';
    }

    final List<int> bytes = [];
    bytes.addAll([0x1B, 0x40]); // ESC @
    bytes.addAll([0x1B, 0x61, 0x01]); // Center
    bytes.addAll([0x1D, 0x21, 0x01]); // Double height
    bytes.addAll([0x1B, 0x45, 0x01]); // Bold
    bytes.addAll(_encodeText('$restaurantName\n'));
    bytes.addAll([0x1D, 0x21, 0x00]);
    if (restaurantAddress != null && restaurantAddress.isNotEmpty) {
      bytes.addAll(_encodeText('$restaurantAddress\n'));
    }
    bytes.addAll(_encodeText('$title\n'));
    bytes.addAll([0x1B, 0x45, 0x00]);
    bytes.addAll(_encodeText('$periodLabel\n'));
    bytes.addAll(_encodeText(dSep));

    bytes.addAll([0x1B, 0x61, 0x00]); // Left
    bytes.addAll(_encodeText(row2('Total Orders:', '$totalOrders')));
    if (ncOrders > 0) {
      bytes.addAll(_encodeText(row2('NC / Complimentary:', '$ncOrders')));
    }
    bytes.addAll(_encodeText(row2('Gross Sales:', 'Rs.${grossSales.toStringAsFixed(2)}')));
    if (discountTotal > 0) {
      bytes.addAll(_encodeText(row2('Discounts:', '-Rs.${discountTotal.toStringAsFixed(2)}')));
    }
    bytes.addAll([0x1B, 0x45, 0x01]);
    bytes.addAll(_encodeText(row2('Net Revenue:', 'Rs.${netRevenue.toStringAsFixed(2)}')));
    bytes.addAll([0x1B, 0x45, 0x00]);
    bytes.addAll(_encodeText(sep));

    bytes.addAll([0x1B, 0x45, 0x01]);
    bytes.addAll(_encodeText('PAYMENT BREAKDOWN\n'));
    bytes.addAll([0x1B, 0x45, 0x00]);
    bytes.addAll(_encodeText(row2('Cash:', 'Rs.${cashTotal.toStringAsFixed(2)}')));
    bytes.addAll(_encodeText(row2('UPI / QR:', 'Rs.${upiTotal.toStringAsFixed(2)}')));
    bytes.addAll(_encodeText(row2('Card:', 'Rs.${cardTotal.toStringAsFixed(2)}')));
    if (otherTotal > 0) {
      bytes.addAll(_encodeText(row2('Other / Split:', 'Rs.${otherTotal.toStringAsFixed(2)}')));
    }

    if (topItems.isNotEmpty) {
      bytes.addAll(_encodeText(sep));
      bytes.addAll([0x1B, 0x45, 0x01]);
      bytes.addAll(_encodeText('TOP SELLING ITEMS\n'));
      bytes.addAll([0x1B, 0x45, 0x00]);
      for (final item in topItems.take(8)) {
        final name = (item['name']?.toString() ?? 'Item');
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        final rev = (item['revenue'] as num?)?.toDouble() ?? 0.0;
        final left = '${qty}x $name';
        final right = 'Rs.${rev.toStringAsFixed(0)}';
        final maxLeft = (w - right.length - 1).clamp(8, w);
        final clipped = left.length > maxLeft ? left.substring(0, maxLeft) : left;
        bytes.addAll(_encodeText(row2(clipped, right)));
      }
    }

    bytes.addAll(_encodeText(dSep));
    bytes.addAll([0x1B, 0x61, 0x01]); // Center
    bytes.addAll(_encodeText(
      'Printed: ${DateFormat('dd MMM yyyy hh:mm a').format(DateTime.now())}\n\n\n',
    ));
    bytes.addAll([0x1D, 0x56, 0x00]);
    return Uint8List.fromList(bytes);
  }
}
