import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/access/session_actions.dart';
import '../../../core/hardware/thermal_printer_service.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/app_theme.dart';
import 'widgets/venue_microsite_card.dart';
import '../../../core/theme/theme_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _storage = FlutterSecureStorage();
  final _printerIpController = TextEditingController();
  final _upiVpaController = TextEditingController();

  PrinterTransport _transport = PrinterTransport.lan;
  bool _autoConnect = true;
  int _paperWidth = 32;

  // Bluetooth Printer State
  List<BluetoothDeviceInfo> _pairedBtDevices = [];
  bool _isScanningBt = false;
  String? _connectingAddress;
  bool _isBtConnected = false;
  String? _connectedBtName;
  String? _connectedBtAddress;

  // LAN & Test State
  bool _isTestingLan = false;
  bool? _lanReachable;
  bool _isTestingPrint = false;
  bool _isSavingUpi = false;

  // Biometric State
  bool _biometricSupported = false;
  bool _biometricEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    final service = ThermalPrinterService();
    await service.initPreferences();

    String? savedUpi;
    try {
      savedUpi = await _storage.read(key: 'restaurant_upi_vpa');
    } catch (_) {}
    _upiVpaController.text = AccessController().restaurantUpiVpa ??
        savedUpi ??
        'swadeshisolutions@upi';
    _printerIpController.text = service.configuredLanIp ?? '192.168.1.100';

    var btConn = false;
    List<BluetoothDeviceInfo> devices = [];
    if (service.isBluetoothSupported) {
      btConn = await service.isBluetoothConnected();
      if (!btConn && service.autoConnectEnabled) {
        btConn = await service.autoConnectPairedPrinter(requestPermission: false);
      }
      devices = await service.getBondedBluetoothDevices(requestPermission: false);
    }

    bool bioSupp = false;
    bool bioEnabled = false;
    try {
      final auth = LocalAuthentication();
      bioSupp = await auth.isDeviceSupported();
      bioEnabled = (await _storage.read(key: 'biometric_lock_enabled')) == 'true';
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _transport = service.isBluetoothSupported
          ? service.activeTransport
          : PrinterTransport.lan;
      _autoConnect = service.autoConnectEnabled;
      _paperWidth = service.paperWidth;
      _isBtConnected = btConn;
      _connectedBtAddress = service.connectedBtAddress;
      _connectedBtName = service.connectedBtName;
      _pairedBtDevices = devices;
      _biometricSupported = bioSupp;
      _biometricEnabled = bioEnabled;
    });
  }

  @override
  void dispose() {
    _printerIpController.dispose();
    _upiVpaController.dispose();
    super.dispose();
  }

  void _showMessage(String text, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color),
    );
  }

  Future<void> _selectTransport(PrinterTransport t) async {
    setState(() => _transport = t);
    await ThermalPrinterService().setActiveTransport(t);
  }

  Future<void> _toggleAutoConnect(bool value) async {
    setState(() => _autoConnect = value);
    await ThermalPrinterService().setAutoConnectEnabled(value);
    _showMessage(
      value
          ? 'Auto-connect enabled for printer on startup & resume'
          : 'Auto-connect disabled',
    );
  }

  Future<void> _scanBluetoothDevices() async {
    setState(() => _isScanningBt = true);
    final service = ThermalPrinterService();
    final connected =
        await service.autoConnectPairedPrinter(requestPermission: true);
    final list = await service.getBondedBluetoothDevices(requestPermission: true);
    if (!mounted) return;
    setState(() {
      _pairedBtDevices = list;
      _isBtConnected = connected || _isBtConnected;
      _connectedBtAddress = service.connectedBtAddress;
      _connectedBtName = service.connectedBtName;
      _isScanningBt = false;
    });

    if (list.isEmpty) {
      _showMessage(
        'No paired printers found. Tap "Pair New Printer" to pair in Bluetooth settings.',
        color: AppColors.occupied,
      );
    } else if (connected) {
      _showMessage(
        'Auto-connected to ${_connectedBtName ?? "Printer"}',
        color: AppColors.available,
      );
    }
  }

  Future<void> _connectBtDevice(BluetoothDeviceInfo device) async {
    final service = ThermalPrinterService();
    final isThisConnected =
        _isBtConnected && _connectedBtAddress == device.address;

    setState(() => _connectingAddress = device.address);
    if (isThisConnected) {
      await service.disconnectBluetooth();
      if (!mounted) return;
      setState(() {
        _isBtConnected = false;
        _connectedBtAddress = null;
        _connectedBtName = null;
        _connectingAddress = null;
      });
      _showMessage('Printer disconnected');
    } else {
      final ok = await service.connectBluetooth(
        device.address,
        deviceName: device.name,
      );
      if (!mounted) return;
      setState(() {
        _isBtConnected = ok;
        if (ok) {
          _transport = PrinterTransport.bluetooth;
          _connectedBtAddress = device.address;
          _connectedBtName = device.name;
        }
        _connectingAddress = null;
      });
      _showMessage(
        ok
            ? 'Connected to ${device.name}'
            : 'Could not connect. Make sure printer is powered ON and in range.',
        color: ok ? AppColors.available : AppColors.destructive,
      );
    }
  }

  Future<void> _saveAndTestLanPrinter() async {
    final ip = _printerIpController.text.trim();
    if (ip.isEmpty) {
      _showMessage('Enter printer IP address', color: AppColors.occupied);
      return;
    }
    setState(() => _isTestingLan = true);
    final service = ThermalPrinterService();
    await service.setConfiguredLanIp(ip);
    await service.setActiveTransport(PrinterTransport.lan);
    final isOnline = await service.testLanPrinter(ip);
    if (!mounted) return;
    setState(() {
      _transport = PrinterTransport.lan;
      _lanReachable = isOnline;
      _isTestingLan = false;
    });
    _showMessage(
      isOnline
          ? 'Printer at $ip is ONLINE'
          : 'Printer at $ip unreachable. Check Wi-Fi network.',
      color: isOnline ? AppColors.available : AppColors.destructive,
    );
  }

  Future<void> _sendTestPrint() async {
    setState(() => _isTestingPrint = true);
    final service = ThermalPrinterService();
    if (_transport == PrinterTransport.lan) {
      await service.setConfiguredLanIp(_printerIpController.text.trim());
    }
    await service.setActiveTransport(_transport);

    final bytes = service.buildReceiptBytes(
      restaurantName: AccessController().restaurantName ?? 'Tasty Bite Harbor',
      orderNumber: 'TEST-001',
      tableName: _paperWidth == 48 ? '80mm (48 cols)' : '58mm (32 cols)',
      items: const [
        {'name': 'Test Receipt Alignment', 'qty': 1, 'price': 100.0},
        {'name': 'Thermal Printer OK', 'qty': 1, 'price': 0.0},
      ],
      subtotal: 100.0,
      tax: 5.0,
      total: 105.0,
    );

    final ok = await service.printBuffer(
      bytes: bytes,
      lanIp: _printerIpController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isTestingPrint = false);
    _showMessage(
      ok
          ? 'Test receipt sent to printer'
          : 'Print failed. Connect Bluetooth printer or verify LAN IP first.',
      color: ok ? AppColors.available : AppColors.destructive,
    );
  }

  Future<void> _saveUpi() async {
    final vpa = _upiVpaController.text.trim();
    if (vpa.isEmpty) {
      _showMessage('Enter a valid UPI ID', color: AppColors.occupied);
      return;
    }
    setState(() => _isSavingUpi = true);
    AccessController().updateRestaurantDetails(upiVpa: vpa);
    try {
      await _storage.write(key: 'restaurant_upi_vpa', value: vpa);
      final rid = AccessController().restaurantId;
      if (rid != null && rid.isNotEmpty && AccessController().isAdmin) {
        await SupabaseConfig.client
            .from('restaurants')
            .update({'upi_vpa': vpa}).eq('id', rid);
      }
    } catch (e) {
      debugPrint('[Settings] UPI DB sync note: $e');
    }
    if (!mounted) return;
    setState(() => _isSavingUpi = false);
    _showMessage('UPI VPA saved', color: AppColors.available);
  }

  Future<void> _toggleBiometric(bool enabled) async {
    if (enabled) {
      try {
        final auth = LocalAuthentication();
        final ok = await auth.authenticate(
          localizedReason: 'Verify identity to enable terminal biometric lock',
          options: const AuthenticationOptions(biometricOnly: false),
        );
        if (!ok) return;
      } catch (e) {
        _showMessage('Biometric setup failed: $e', color: AppColors.destructive);
        return;
      }
    }
    await _storage.write(
      key: 'biometric_lock_enabled',
      value: enabled ? 'true' : 'false',
    );
    if (!mounted) return;
    setState(() => _biometricEnabled = enabled);
    _showMessage(enabled ? 'Biometric lock enabled' : 'Biometric lock disabled');
  }

  @override
  Widget build(BuildContext context) {
    final access = AccessController();
    final user = SupabaseConfig.currentUserOrNull;
    final email = user?.email ?? 'Terminal User (${access.userId ?? "Demo"})';
    final role = access.isAdmin ? 'Administrator / Owner' : 'Staff Member';
    final restaurant = access.restaurantName ?? 'Tasty Bite Harbor';
    final isBtActive = _transport == PrinterTransport.bluetooth;
    final printerReady = isBtActive ? _isBtConnected : (_lanReachable == true);

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Text(
          'Terminal Settings',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(LucideIcons.logOut, color: AppColors.destructive),
            onPressed: () => confirmAndSignOut(context),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ResponsiveConstrainedBox(
          maxWidth: 760,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ─── 1. Profile & Terminal Card ──────────────────────────────
              _SettingsCard(
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: AppGradients.webHeader,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        LucideIcons.store,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            restaurant,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.available.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              role,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.available,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ─── 2. Theme / Appearance (Default Light + Dark Toggle) ──────
              _SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionHeader(
                      icon: LucideIcons.sun,
                      gradient: const [Color(0xFF8B5CF6), Color(0xFF6366F1)],
                      title: 'Appearance & Theme',
                      subtitle: 'Light mode is default; switch anytime',
                    ),
                    const SizedBox(height: 14),
                    ListenableBuilder(
                      listenable: ThemeController(),
                      builder: (ctx, _) {
                        final mode = ThemeController().themeMode;
                        return Row(
                          children: [
                            Expanded(
                              child: _ThemeOptionButton(
                                label: 'Light',
                                icon: LucideIcons.sun,
                                selected: mode == ThemeMode.light,
                                onTap: () => ThemeController()
                                    .setThemeMode(ThemeMode.light),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ThemeOptionButton(
                                label: 'Dark',
                                icon: LucideIcons.moon,
                                selected: mode == ThemeMode.dark,
                                onTap: () => ThemeController()
                                    .setThemeMode(ThemeMode.dark),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ThemeOptionButton(
                                label: 'System',
                                icon: LucideIcons.smartphone,
                                selected: mode == ThemeMode.system,
                                onTap: () => ThemeController()
                                    .setThemeMode(ThemeMode.system),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ─── 3. Simple Thermal Printer & Page Setup ──────────────────
              _SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SectionHeader(
                            icon: LucideIcons.printer,
                            gradient: const [
                              Color(0xFF3B82F6),
                              Color(0xFF4F46E5),
                            ],
                            title: 'Receipt & KOT Printer',
                            subtitle: isBtActive && _connectedBtName != null
                                ? 'Active: $_connectedBtName'
                                : 'Connect via Bluetooth or Wi-Fi/LAN',
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusPill(
                          connected: printerReady,
                          label: isBtActive
                              ? (_isBtConnected ? 'Connected' : 'Disconnected')
                              : (_lanReachable == true
                                  ? 'Online'
                                  : 'LAN Mode'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Transport Segmented Pill (Bluetooth | LAN)
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _TransportTabButton(
                              icon: LucideIcons.bluetooth,
                              label: 'Bluetooth',
                              selected: isBtActive,
                              onTap: () =>
                                  _selectTransport(PrinterTransport.bluetooth),
                            ),
                          ),
                          Expanded(
                            child: _TransportTabButton(
                              icon: LucideIcons.wifi,
                              label: 'LAN / Wi-Fi',
                              selected: !isBtActive,
                              onTap: () => _selectTransport(PrinterTransport.lan),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Auto-Connect Toggle
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _autoConnect,
                      onChanged: _toggleAutoConnect,
                      activeTrackColor: AppColors.primary,
                      title: Text(
                        'Auto-connect printer on launch',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.textColor,
                        ),
                      ),
                      subtitle: Text(
                        'Reconnects to last paired thermal printer automatically',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ),
                    const Divider(height: 20),

                    // Transport Specific Controls
                    if (isBtActive)
                      _buildBluetoothPanel()
                    else
                      _buildLanPanel(),

                    const Divider(height: 24),

                    // Page Setup: 58mm vs 80mm
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Paper Width Setup',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                _paperWidth == 32
                                    ? '58mm roll • 32 chars/line'
                                    : '80mm roll • 48 chars/line',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: context.surfaceMutedColor,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: context.borderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PaperSizePill(
                                label: '58mm',
                                selected: _paperWidth == 32,
                                onTap: () {
                                  setState(() => _paperWidth = 32);
                                  ThermalPrinterService().setPaperWidth(32);
                                  _showMessage('Paper set to 58mm (2-inch)');
                                },
                              ),
                              _PaperSizePill(
                                label: '80mm',
                                selected: _paperWidth == 48,
                                onTap: () {
                                  setState(() => _paperWidth = 48);
                                  ThermalPrinterService().setPaperWidth(48);
                                  _showMessage('Paper set to 80mm (3-inch)');
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Live Receipt Column Preview
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.surfaceMutedColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Text(
                        _paperWidth == 32
                            ? 'Item             Qty  Rate   Amt\nPaneer Roll       2   140    280'
                            : 'Item                      Qty   Rate      Amt\nPaneer Roll                2     140      280',
                        style: GoogleFonts.robotoMono(
                          fontSize: 11,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Unified Test Print Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isTestingPrint ? null : _sendTestPrint,
                        icon: _isTestingPrint
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.printer, size: 17),
                        label: Text(
                          _isTestingPrint
                              ? 'Sending Test Slip...'
                              : 'Send Test Print (${_paperWidth == 32 ? "58mm" : "80mm"})',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ─── 4. UPI Payment QR ───────────────────────────────────────
              _SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionHeader(
                      icon: LucideIcons.qrCode,
                      gradient: const [Color(0xFF10B981), Color(0xFF059669)],
                      title: 'UPI Payment QR',
                      subtitle: 'Dynamic QR payee address on POS checkout',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _upiVpaController,
                            decoration: const InputDecoration(
                              hintText: 'merchant@bankupi',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _isSavingUpi ? null : _saveUpi,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                          ),
                          child: Text(_isSavingUpi ? '...' : 'Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ─── 5. Offline Mode & Sync Queue ────────────────────────────
              ListenableBuilder(
                listenable: Listenable.merge([
                  ConnectivityService().isOnline,
                  OfflineSyncManager().pendingCount,
                  OfflineSyncManager().deadLetterCount,
                  OfflineSyncManager().isSyncing,
                ]),
                builder: (ctx, _) {
                  final conn = ConnectivityService();
                  final sync = OfflineSyncManager();
                  final online = conn.isOnline.value;
                  final pending = sync.pendingCount.value;
                  final failed = sync.deadLetterCount.value;
                  final syncing = sync.isSyncing.value;

                  return _SettingsCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _SectionHeader(
                                icon: online
                                    ? LucideIcons.cloud
                                    : LucideIcons.wifiOff,
                                gradient: online
                                    ? const [
                                        Color(0xFF0EA5E9),
                                        Color(0xFF2563EB),
                                      ]
                                    : const [
                                        Color(0xFFF59E0B),
                                        Color(0xFFD97706),
                                      ],
                                title: 'Offline Sync & Cache',
                                subtitle: online
                                    ? 'Connected • Auto-sync active'
                                    : 'Offline • Orders saved locally',
                              ),
                            ),
                            const SizedBox(width: 8),
                            _StatusPill(
                              connected: online,
                              label: online ? 'Online' : 'Offline',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: ctx.surfaceMutedColor,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Pending Sync',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        color: ctx.mutedTextColor,
                                      ),
                                    ),
                                    Text(
                                      '$pending items',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: ctx.textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: ctx.surfaceMutedColor,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Failed Queue',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        color: ctx.mutedTextColor,
                                      ),
                                    ),
                                    Text(
                                      '$failed items',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: failed > 0
                                            ? AppColors.destructive
                                            : ctx.textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (pending > 0 || failed > 0) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: syncing
                                  ? null
                                  : () async {
                                      await conn.refresh();
                                      if (failed > 0) {
                                        await sync.retryDeadLetters();
                                      } else {
                                        await sync.flushQueue(force: true);
                                      }
                                    },
                              icon: syncing
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(LucideIcons.refreshCw, size: 15),
                              label: Text(
                                syncing
                                    ? 'Syncing...'
                                    : (failed > 0
                                        ? 'Retry Failed Writes'
                                        : 'Sync Pending Now'),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),

              // ─── 5b. NFC / QR Venue Microsite ────────────────────────────
              const VenueMicrositeCard(),
              const SizedBox(height: 16),

              // ─── 6. Security & App Info ──────────────────────────────────
              _SettingsCard(
                child: Column(
                  children: [
                    if (_biometricSupported) ...[
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: _biometricEnabled,
                        onChanged: _toggleBiometric,
                        activeTrackColor: AppColors.primary,
                        secondary: const Icon(
                          LucideIcons.fingerprint,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          'Biometric Quick Lock',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: context.textColor,
                          ),
                        ),
                        subtitle: Text(
                          'Require Face ID / Fingerprint for manager security',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ),
                      const Divider(height: 18),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'App Version',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'v${AppUpdateService.currentAppVersion} (Native)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final status =
                              await AppUpdateService.checkForUpdates();
                          if (!context.mounted) return;
                          if (status != null &&
                              (status.isMandatory ||
                                  status.isUpdateAvailable)) {
                            await AppUpdateService.showUpdateDialog(
                                context, status);
                          } else {
                            _showMessage(
                              status == null
                                  ? 'Could not reach update server'
                                  : 'You are on the latest version ✓',
                              color: status == null
                                  ? AppColors.warning
                                  : AppColors.available,
                            );
                          }
                        },
                        icon: const Icon(LucideIcons.downloadCloud, size: 15),
                        label: const Text('Check for App Update'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // ─── 6. Sign Out Button ──────────────────────────────────────
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () => confirmAndSignOut(context),
                  icon: const Icon(LucideIcons.logOut, size: 18),
                  label: Text(
                    'Sign Out from Terminal',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.destructive,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBluetoothPanel() {
    if (!ThermalPrinterService().isBluetoothSupported) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.surfaceMutedColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          children: [
            const Icon(LucideIcons.info, size: 20, color: AppColors.billed),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Classic Bluetooth SPP printing is supported on Android devices. On iOS/Desktop, use the LAN / Wi-Fi tab (port 9100).',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isScanningBt ? null : _scanBluetoothDevices,
                icon: _isScanningBt
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 15),
                label: Text(_isScanningBt ? 'Scanning...' : 'Scan Paired'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    ThermalPrinterService().openBluetoothSettings(),
                icon: const Icon(LucideIcons.bluetoothSearching, size: 15),
                label: const Text('Pair New Printer'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_pairedBtDevices.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quick 3-Step Pairing:',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '1. Turn ON your 58mm / 80mm thermal printer.\n2. Tap "Pair New Printer" and pair it (PIN usually 0000 or 1234).\n3. Return here and tap "Scan Paired" to connect.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    height: 1.45,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: _pairedBtDevices.map((device) {
              final isThisConnected =
                  _isBtConnected && _connectedBtAddress == device.address;
              final isBusy = _connectingAddress == device.address;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isThisConnected
                      ? AppColors.available.withValues(alpha: 0.08)
                      : context.surfaceMutedColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isThisConnected
                        ? AppColors.available.withValues(alpha: 0.5)
                        : context.borderColor,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (isThisConnected
                                ? AppColors.available
                                : AppColors.primary)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        LucideIcons.bluetooth,
                        size: 16,
                        color: isThisConnected
                            ? AppColors.available
                            : AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            device.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            device.address,
                            style: GoogleFonts.robotoMono(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed:
                          isBusy ? null : () => _connectBtDevice(device),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isThisConnected
                            ? AppColors.destructive
                            : AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: isBusy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              isThisConnected ? 'Disconnect' : 'Connect',
                              style: const TextStyle(fontSize: 12),
                            ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildLanPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _printerIpController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'LAN / Wi-Fi Printer IP (Port 9100)',
            hintText: '192.168.1.100',
            prefixIcon: Icon(LucideIcons.wifi, size: 18),
            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _isTestingLan ? null : _saveAndTestLanPrinter,
          icon: _isTestingLan
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.checkCircle2, size: 16),
          label: Text(
            _isTestingLan ? 'Checking IP...' : 'Save & Test LAN Connection',
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Widget child;
  const _SettingsCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final List<Color> gradient;
  final String title;
  final String subtitle;

  const _SectionHeader({
    required this.icon,
    required this.gradient,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: gradient),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool connected;
  final String label;

  const _StatusPill({required this.connected, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = connected ? AppColors.available : AppColors.occupied;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeOptionButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          gradient: selected ? AppGradients.orders : null,
          color: selected ? null : context.surfaceMutedColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : context.borderColor,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? Colors.white : context.textColor,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : context.textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransportTabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TransportTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                  ),
                ]
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? AppColors.primary : context.mutedTextColor,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primary : context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperSizePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PaperSizePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          gradient: selected ? AppGradients.orders : null,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : context.mutedTextColor,
          ),
        ),
      ),
    );
  }
}
