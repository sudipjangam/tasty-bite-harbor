import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/hardware/thermal_printer_service.dart';
import '../../../../core/security/manager_pin_helper.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../data/settings_service.dart';
import 'settings_shared.dart';

/// Tab 6: System (Appearance & Theme + Receipt & KOT Printer + Delivery/Timezone).
class SystemTabView extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurantSettings;
  final SettingsService service;
  final VoidCallback onSaved;

  const SystemTabView({
    super.key,
    required this.restaurantId,
    required this.restaurantSettings,
    required this.service,
    required this.onSaved,
  });

  @override
  State<SystemTabView> createState() => _SystemTabViewState();
}

class _SystemTabViewState extends State<SystemTabView> {
  final _ipCtrl = TextEditingController();
  final _timezoneCtrl = TextEditingController();
  final _deliveryChargeCtrl = TextEditingController();
  Timer? _ipSaveDebounce;

  PrinterTransport _transport = PrinterTransport.lan;
  bool _autoConnect = true;
  int _paperWidth = 32;
  bool _isBtConnected = false;
  String? _connectedBtName;
  List<BluetoothDeviceInfo> _btDevices = [];
  bool _loadingBtDevices = false;
  String? _connectingBtAddr;
  bool _deliveryEnabled = false;
  bool _testingPrint = false;
  bool _savingSys = false;

  @override
  void initState() {
    super.initState();
    _initPrinterAndProps();
  }

  @override
  void didUpdateWidget(covariant SystemTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurantSettings != widget.restaurantSettings) {
      _syncSystemProps();
    }
  }

  void _syncSystemProps() {
    final rs = widget.restaurantSettings;
    _timezoneCtrl.text = rs?['timezone']?.toString() ?? 'Asia/Kolkata';
    _deliveryEnabled = rs?['delivery_enabled'] as bool? ?? false;
    _deliveryChargeCtrl.text =
        (rs?['default_delivery_charge'] ?? 0).toString();
  }

  Future<void> _initPrinterAndProps() async {
    _syncSystemProps();
    final ps = ThermalPrinterService();
    await ps.initPreferences();
    if (!mounted) return;
    _ipCtrl.text = ps.configuredLanIp ?? '192.168.1.100';
    var btConn = false;
    if (ps.isBluetoothSupported) {
      btConn = await ps.isBluetoothConnected();
    }
    if (!mounted) return;
    setState(() {
      _transport = ps.isBluetoothSupported
          ? ps.activeTransport
          : PrinterTransport.lan;
      _autoConnect = ps.autoConnectEnabled;
      _paperWidth = ps.paperWidth;
      _isBtConnected = btConn;
      _connectedBtName = ps.connectedBtName;
    });
  }

  Future<void> _scanBondedBtDevices() async {
    final ps = ThermalPrinterService();
    if (!ps.isBluetoothSupported || _loadingBtDevices) return;
    setState(() => _loadingBtDevices = true);
    try {
      final list = await ps.getBondedBluetoothDevices(requestPermission: true);
      if (!mounted) return;
      setState(() => _btDevices = list);
      if (list.isEmpty) {
        _toast('No paired Bluetooth printers found. Pair in Android Settings first.', isError: true);
      }
    } catch (e) {
      _toast('Bluetooth scan failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _loadingBtDevices = false);
    }
  }

  Future<void> _connectBtDevice(BluetoothDeviceInfo device) async {
    final ps = ThermalPrinterService();
    if (_connectingBtAddr != null) return;
    setState(() => _connectingBtAddr = device.address);
    try {
      final ok = await ps.connectBluetooth(
        device.address,
        deviceName: device.name,
      );
      if (!mounted) return;
      setState(() {
        _isBtConnected = ok;
        _connectedBtName = ok ? device.name : null;
        if (ok) _transport = ps.activeTransport;
      });
      _toast(
        ok ? 'Connected to ${device.name} ✓' : 'Failed to connect to ${device.name}',
        isError: !ok,
      );
    } finally {
      if (mounted) setState(() => _connectingBtAddr = null);
    }
  }

  Future<void> _disconnectBtDevice() async {
    if (_connectingBtAddr != null) return;
    final ps = ThermalPrinterService();
    final ok = await ps.disconnectBluetooth();
    if (!ok) {
      final stillConn = await ps.isBluetoothConnected();
      if (!mounted) return;
      setState(() {
        _isBtConnected = stillConn;
        _connectedBtName = stillConn ? ps.connectedBtName : null;
      });
      _toast('Failed to disconnect Bluetooth printer', isError: true);
      return;
    }
    if (!mounted) return;
    setState(() {
      _isBtConnected = false;
      _connectedBtName = null;
      _transport = ps.activeTransport;
    });
    _toast('Bluetooth printer disconnected');
  }

  void _flushPendingLanIp() {
    if (_ipSaveDebounce?.isActive ?? false) {
      _ipSaveDebounce?.cancel();
      ThermalPrinterService().setConfiguredLanIp(_ipCtrl.text.trim());
    }
  }

  @override
  void dispose() {
    _flushPendingLanIp();
    _ipCtrl.dispose();
    _timezoneCtrl.dispose();
    _deliveryChargeCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF047857),
        content: Text(msg),
      ),
    );
  }

  Future<void> _saveSys() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _savingSys = true);
    try {
      await widget.service.upsertRestaurantSettings(widget.restaurantId, {
        'timezone': _timezoneCtrl.text.trim().isEmpty
            ? 'Asia/Kolkata'
            : _timezoneCtrl.text.trim(),
        'delivery_enabled': _deliveryEnabled,
        'default_delivery_charge':
            double.tryParse(_deliveryChargeCtrl.text.trim()) ?? 0,
      });
      widget.onSaved();
      _toast('System configuration saved ✓');
    } catch (e) {
      _toast('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingSys = false);
    }
  }

  Future<void> _testPrint() async {
    _flushPendingLanIp();
    setState(() => _testingPrint = true);
    try {
      final ps = ThermalPrinterService();
      final bytes = ps.buildKOTBytes(
        tableName: 'Test Print',
        serverName: 'POS',
        orderType: 'dine_in',
        roundNumber: 1,
        items: [
          {'name': 'SwadeshiPOS Test Item', 'quantity': 1},
        ],
      );
      final ok = await ps.printBuffer(bytes: bytes);
      _toast(
        ok ? 'Test print sent ✓' : 'Printer not connected — check setup',
        isError: !ok,
      );
    } catch (e) {
      _toast('Test print failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _testingPrint = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ps = ThermalPrinterService();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Appearance & Theme (exact labels kept for test compatibility!)
        SettingsSectionCard(
          icon: LucideIcons.sun,
          iconGradient: const [Color(0xFF6366F1), Color(0xFF8B5CF6)],
          title: 'Appearance & Theme',
          subtitle: 'Switch between Light, Dark, or System appearance',
          child: ListenableBuilder(
            listenable: ThemeController(),
            builder: (context, _) {
              final mode = ThemeController().themeMode;
              return Row(
                children: [
                  _themeChoice(
                    label: 'Light',
                    icon: LucideIcons.sun,
                    selected: mode == ThemeMode.light,
                    onTap: () =>
                        ThemeController().setThemeMode(ThemeMode.light),
                  ),
                  const SizedBox(width: 8),
                  _themeChoice(
                    label: 'Dark',
                    icon: LucideIcons.moon,
                    selected: mode == ThemeMode.dark,
                    onTap: () => ThemeController().setThemeMode(ThemeMode.dark),
                  ),
                  const SizedBox(width: 8),
                  _themeChoice(
                    label: 'System',
                    icon: LucideIcons.smartphone,
                    selected: mode == ThemeMode.system,
                    onTap: () =>
                        ThemeController().setThemeMode(ThemeMode.system),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),

        // Receipt & KOT Printer Setup
        SettingsSectionCard(
          icon: LucideIcons.printer,
          iconGradient: const [Color(0xFF0EA5E9), Color(0xFF2563EB)],
          title: 'Receipt & KOT Printer',
          subtitle: 'Configure Bluetooth/LAN printer & roll paper width',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSwitchTile(
                icon: LucideIcons.zap,
                title: 'Auto-connect printer on launch',
                subtitle: 'Reconnect saved thermal printer automatically',
                value: _autoConnect,
                activeColor: const Color(0xFF2563EB),
                onChanged: (v) async {
                  setState(() => _autoConnect = v);
                  await ps.setAutoConnectEnabled(v);
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Paper Width',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('58mm')),
                      selected: _paperWidth == 32,
                      onSelected: (_) async {
                        setState(() => _paperWidth = 32);
                        await ps.setPaperWidth(32);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('80mm')),
                      selected: _paperWidth == 48,
                      onSelected: (_) async {
                        setState(() => _paperWidth = 48);
                        await ps.setPaperWidth(48);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (ps.isBluetoothSupported) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Bluetooth'),
                      selected: _transport == PrinterTransport.bluetooth,
                      onSelected: (_) async {
                        setState(
                            () => _transport = PrinterTransport.bluetooth);
                        await ps.setActiveTransport(PrinterTransport.bluetooth);
                      },
                    ),
                    ChoiceChip(
                      label: const Text('LAN / Wi-Fi'),
                      selected: _transport == PrinterTransport.lan,
                      onSelected: (_) async {
                        setState(() => _transport = PrinterTransport.lan);
                        await ps.setActiveTransport(PrinterTransport.lan);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (_transport == PrinterTransport.bluetooth &&
                  ps.isBluetoothSupported)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsInfoTile(
                      icon: LucideIcons.bluetooth,
                      label: 'Bluetooth Status',
                      value: _isBtConnected
                          ? 'Connected: ${_connectedBtName ?? "Printer"}'
                          : 'Not connected — select paired printer below',
                      accent: _isBtConnected
                          ? const Color(0xFF059669)
                          : const Color(0xFF64748B),
                      bgTint: _isBtConnected
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFF8FAFC),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed:
                              _loadingBtDevices ? null : _scanBondedBtDevices,
                          icon: _loadingBtDevices
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(LucideIcons.refreshCw, size: 14),
                          label: Text(
                            _loadingBtDevices
                                ? 'Scanning...'
                                : 'Load Paired Printers',
                          ),
                        ),
                        if (_isBtConnected)
                          TextButton.icon(
                            onPressed: _connectingBtAddr != null
                                ? null
                                : _disconnectBtDevice,
                            icon: const Icon(LucideIcons.unlink, size: 14),
                            label: const Text('Disconnect'),
                          ),
                      ],
                    ),
                    if (_btDevices.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ..._btDevices.map((d) {
                        final isBusy = _connectingBtAddr == d.address;
                        final anyConnecting = _connectingBtAddr != null;
                        final activeAddr = ps.connectedBtAddress;
                        final isActive = _isBtConnected &&
                            activeAddr != null &&
                            activeAddr.isNotEmpty &&
                            d.address == activeAddr;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isActive
                                ? const Color(0xFFECFDF5)
                                : context.cardColor,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isActive
                                  ? const Color(0xFF10B981)
                                  : context.borderColor,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.printer, size: 15),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      d.address,
                                      style: GoogleFonts.inter(
                                        fontSize: 10.5,
                                        color: context.mutedTextColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton(
                                onPressed: anyConnecting
                                    ? null
                                    : () => _connectBtDevice(d),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  isBusy
                                      ? '...'
                                      : (isActive ? 'Connected' : 'Connect'),
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                )
              else
                TextField(
                  controller: _ipCtrl,
                  decoration: settingsInputDecoration(
                    context,
                    hint: 'Printer IP (e.g. 192.168.1.100)',
                    prefixIcon: const Icon(LucideIcons.wifi, size: 16),
                  ),
                  onChanged: (v) {
                    _ipSaveDebounce?.cancel();
                    final trimmed = v.trim();
                    _ipSaveDebounce = Timer(
                      const Duration(milliseconds: 450),
                      () => ps.setConfiguredLanIp(trimmed),
                    );
                  },
                  onSubmitted: (v) {
                    _ipSaveDebounce?.cancel();
                    ps.setConfiguredLanIp(v.trim());
                  },
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _testingPrint ? null : _testPrint,
                icon: _testingPrint
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.printer, size: 15),
                label: const Text('Send Test KOT Print'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // System Config (Timezone & Delivery)
        SettingsSectionCard(
          icon: LucideIcons.settings,
          iconGradient: const [Color(0xFF4F46E5), Color(0xFF312E81)],
          title: 'System Configuration',
          subtitle: 'Outlet timezone & delivery defaults',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Timezone',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _timezoneCtrl,
                decoration:
                    settingsInputDecoration(context, hint: 'Asia/Kolkata'),
              ),
              const SizedBox(height: 12),
              SettingsSwitchTile(
                icon: LucideIcons.truck,
                title: 'Enable Delivery Orders',
                subtitle: 'Allow direct delivery mode with default charge',
                value: _deliveryEnabled,
                activeColor: const Color(0xFF4F46E5),
                onChanged: (v) => setState(() => _deliveryEnabled = v),
              ),
              if (_deliveryEnabled) ...[
                const SizedBox(height: 10),
                Text(
                  'Default Delivery Charge (₹)',
                  style: GoogleFonts.inter(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _deliveryChargeCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: settingsInputDecoration(context, hint: '0'),
                ),
              ],
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _savingSys ? null : _saveSys,
                icon: const Icon(LucideIcons.save, size: 16),
                label: const Text('Save System Settings'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _themeChoice({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF4F46E5).withValues(alpha: 0.12)
                : context.surfaceMutedColor.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? const Color(0xFF4F46E5) : context.borderColor,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 18,
                color:
                    selected ? const Color(0xFF4F46E5) : context.mutedTextColor,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? const Color(0xFF4F46E5) : context.textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tab 7: Audit Log Timeline.
class AuditTabView extends StatefulWidget {
  final List<Map<String, dynamic>> logs;
  final VoidCallback onRefresh;

  const AuditTabView({
    super.key,
    required this.logs,
    required this.onRefresh,
  });

  @override
  State<AuditTabView> createState() => _AuditTabViewState();
}

class _AuditTabViewState extends State<AuditTabView> {
  static final _auditDateFmt = DateFormat('dd MMM, hh:mm a');
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  List<Map<String, dynamic>> _filteredLogs = const [];

  @override
  void initState() {
    super.initState();
    _recomputeFiltered();
  }

  @override
  void didUpdateWidget(covariant AuditTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.logs != widget.logs) {
      _recomputeFiltered();
    }
  }

  void _recomputeFiltered() {
    final q = _query;
    if (q.isEmpty) {
      _filteredLogs = widget.logs;
      return;
    }
    _filteredLogs = widget.logs
        .where((l) => l.values.any((v) => v.toString().toLowerCase().contains(q)))
        .toList();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredLogs;

    return SettingsSectionCard(
      icon: LucideIcons.clock,
      iconGradient: const [Color(0xFF475569), Color(0xFF1E293B)],
      title: 'Audit Activity Log',
      subtitle: 'Recent configuration, order & inventory changes',
      trailing: IconButton(
        visualDensity: VisualDensity.compact,
        onPressed: widget.onRefresh,
        icon: const Icon(LucideIcons.refreshCw, size: 17),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (v) {
              _searchDebounce?.cancel();
              final next = v.trim().toLowerCase();
              _searchDebounce = Timer(const Duration(milliseconds: 220), () {
                if (!mounted || next == _query) return;
                setState(() {
                  _query = next;
                  _recomputeFiltered();
                });
              });
            },
            decoration: settingsInputDecoration(
              context,
              hint: 'Search action, table, or user...',
              prefixIcon: const Icon(LucideIcons.search, size: 15),
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No audit logs found.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            )
          else
            ...filtered.take(30).map((log) {
              final dt = DateTime.tryParse(log['created_at']?.toString() ?? '')
                  ?.toLocal();
              final action = (log['action'] ?? 'EVENT').toString().toUpperCase();
              final table = (log['table_name'] ?? '').toString();
              final user =
                  (log['user_email'] ?? log['user_name'] ?? 'Staff').toString();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: context.borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0E7FF),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            action,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF3730A3),
                            ),
                          ),
                        ),
                        if (table.isNotEmpty)
                          Text(
                            table,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$user${dt != null ? ' • ${_auditDateFmt.format(dt)}' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// Tab 8: Branding & Theme Presets.
class BrandingTabView extends StatelessWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurantSettings;
  final SettingsService service;
  final VoidCallback onSaved;

  const BrandingTabView({
    super.key,
    required this.restaurantId,
    required this.restaurantSettings,
    required this.service,
    required this.onSaved,
  });

  static const _presets = [
    (id: 'swadeshi', name: 'Swadeshi Indigo', c1: Color(0xFF4F46E5), c2: Color(0xFF9333EA)),
    (id: 'emerald', name: 'Emerald Fresh', c1: Color(0xFF059669), c2: Color(0xFF0D9488)),
    (id: 'sunset', name: 'Sunset Flame', c1: Color(0xFFF97316), c2: Color(0xFFEC4899)),
    (id: 'royal', name: 'Royal Gold', c1: Color(0xFFB45309), c2: Color(0xFF78350F)),
    (id: 'ocean', name: 'Ocean Blue', c1: Color(0xFF0284C7), c2: Color(0xFF1E3A8A)),
    (id: 'berry', name: 'Wine & Rose', c1: Color(0xFF9D174D), c2: Color(0xFF581C87)),
  ];

  @override
  Widget build(BuildContext context) {
    final bc = restaurantSettings?['branding_config'];
    final activePreset = bc is Map
        ? (bc['preset']?.toString() ?? 'swadeshi')
        : 'swadeshi';

    return SettingsSectionCard(
      icon: LucideIcons.palette,
      iconGradient: const [Color(0xFFEC4899), Color(0xFF9333EA)],
      title: 'Branding & Theme',
      subtitle: 'Pick your outlet color identity synced across POS & QR',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              mainAxisExtent: 82,
            ),
            itemCount: _presets.length,
            itemBuilder: (_, i) {
              final p = _presets[i];
              final sel = activePreset == p.id;
              return InkWell(
                onTap: () async {
                  if (restaurantId.isEmpty) return;
                  final next = bc is Map
                      ? Map<String, dynamic>.from(bc)
                      : <String, dynamic>{};
                  next['preset'] = p.id;
                  await service.upsertRestaurantSettings(
                    restaurantId,
                    {'branding_config': next},
                  );
                  onSaved();
                },
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: context.surfaceMutedColor.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: sel ? p.c1 : context.borderColor,
                      width: sel ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        height: 24,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [p.c1, p.c2]),
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (sel)
                            Icon(LucideIcons.checkCircle2,
                                size: 14, color: p.c1),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Tab 10: Security — Bill Cancel Theft Prevention + Biometric App Lock (matching screenshot 7).
class SecurityTabView extends StatefulWidget {
  final String restaurantId;
  final bool pinConfigured;
  final Map<String, dynamic>? restaurant;
  final Map<String, dynamic>? restaurantSettings;
  final SettingsService service;
  final VoidCallback onSaved;

  const SecurityTabView({
    super.key,
    required this.restaurantId,
    required this.pinConfigured,
    required this.restaurant,
    required this.restaurantSettings,
    required this.service,
    required this.onSaved,
  });

  @override
  State<SecurityTabView> createState() => _SecurityTabViewState();
}

class _SecurityTabViewState extends State<SecurityTabView> {
  static const _storage = FlutterSecureStorage();
  final _pinCtrl = TextEditingController();
  final _ownerPhoneCtrl = TextEditingController();

  bool _requirePin = true;
  bool _alertOwner = true;
  bool _savingPin = false;
  bool _savingPhone = false;
  bool _savingSecurityToggle = false;
  bool _bioSupported = false;
  bool _bioEnabled = false;

  @override
  void initState() {
    super.initState();
    _sync();
    _loadBio();
  }

  @override
  void didUpdateWidget(covariant SecurityTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurant != widget.restaurant ||
        oldWidget.restaurantSettings != widget.restaurantSettings) {
      _sync();
    }
  }

  void _sync() {
    _ownerPhoneCtrl.text = widget.restaurant?['owner_phone']?.toString() ?? '';
    _requirePin =
        widget.restaurantSettings?['require_manager_pin_for_cancel'] as bool? ??
            true;
    _alertOwner =
        widget.restaurantSettings?['alert_owner_on_cancel'] as bool? ?? true;
  }

  Future<void> _loadBio() async {
    try {
      final auth = LocalAuthentication();
      final supp = await auth.isDeviceSupported();
      final en = (await _storage.read(key: 'biometric_lock_enabled')) == 'true';
      if (mounted) {
        setState(() {
          _bioSupported = supp;
          _bioEnabled = en;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _ownerPhoneCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF047857),
        content: Text(msg),
      ),
    );
  }

  bool get _canAdminSecurity => AccessController().isAdmin;

  Future<void> _updatePin() async {
    if (!_canAdminSecurity) {
      _toast('Only owners/admins can update Manager PIN.', isError: true);
      return;
    }
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4 || pin.length > 6) {
      _toast('Enter a 4–6 digit PIN.', isError: true);
      return;
    }
    setState(() => _savingPin = true);
    try {
      await widget.service.setManagerPin(widget.restaurantId, pin);
      // Keep offline cancellation PIN cache synchronized without hiding server success
      var cacheOk = true;
      try {
        await ManagerPinHelper.cachePin(
          restaurantId: widget.restaurantId,
          pin: pin,
        );
      } catch (cacheErr) {
        cacheOk = false;
        debugPrint('[SecurityTab] Offline PIN cache sync failed: $cacheErr');
      }
      widget.onSaved();
      if (!mounted) return;
      _pinCtrl.clear();
      _toast(
        cacheOk
            ? 'Manager Cancel PIN updated ✓'
            : 'PIN updated on server, but offline cache sync failed.',
        isError: !cacheOk,
      );
    } catch (e) {
      _toast('PIN update failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingPin = false);
    }
  }

  Future<void> _toggleSetting(String field, bool value) async {
    if (!_canAdminSecurity) {
      _toast('Only owners/admins can change cancellation policy.', isError: true);
      return;
    }
    if (widget.restaurantId.isEmpty || _savingSecurityToggle) return;
    final prevValue = field == 'require_manager_pin_for_cancel'
        ? _requirePin
        : _alertOwner;
    setState(() {
      _savingSecurityToggle = true;
      if (field == 'require_manager_pin_for_cancel') {
        _requirePin = value;
      } else {
        _alertOwner = value;
      }
    });
    try {
      await widget.service
          .upsertRestaurantSettings(widget.restaurantId, {field: value});
      widget.onSaved();
      _toast('Security preference updated ✓');
    } catch (e) {
      if (mounted) {
        setState(() {
          if (field == 'require_manager_pin_for_cancel') {
            _requirePin = prevValue;
          } else {
            _alertOwner = prevValue;
          }
        });
      }
      _toast('Update failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingSecurityToggle = false);
    }
  }

  Future<void> _savePhone() async {
    if (!_canAdminSecurity) {
      _toast('Only owners/admins can change alert phone.', isError: true);
      return;
    }
    if (widget.restaurantId.isEmpty) return;
    setState(() => _savingPhone = true);
    try {
      await widget.service.updateRestaurant(widget.restaurantId, {
        'owner_phone': _ownerPhoneCtrl.text.trim().isEmpty
            ? null
            : _ownerPhoneCtrl.text.trim(),
      });
      widget.onSaved();
      _toast('Owner alert phone saved ✓');
    } catch (e) {
      _toast('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingPhone = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionCard(
          icon: LucideIcons.lock,
          iconGradient: const [Color(0xFFEF4444), Color(0xFFDC2626)],
          title: 'Bill Cancel Theft Prevention',
          subtitle:
              'Block unauthorized bill voids with Manager PIN & instant alerts',
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: widget.pinConfigured
                  ? const Color(0xFFD1FAE5)
                  : const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              widget.pinConfigured ? 'PIN Active' : 'Not Set',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: widget.pinConfigured
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_canAdminSecurity) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Text(
                    'Owner / Admin only — security controls are read-only for staff.',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
              Text(
                'Manager Authorization PIN (4–6 digits)',
                style: GoogleFonts.inter(
                    fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _pinCtrl,
                enabled: _canAdminSecurity,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: settingsInputDecoration(
                  context,
                  hint: 'New 4–6 digit PIN',
                  prefixIcon: const Icon(LucideIcons.keyRound, size: 16),
                ).copyWith(counterText: ''),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: (!_canAdminSecurity || _savingPin) ? null : _updatePin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _savingPin
                      ? 'Saving...'
                      : widget.pinConfigured
                          ? 'Update PIN'
                          : 'Set Manager PIN',
                ),
              ),
              const SizedBox(height: 12),
              SettingsSwitchTile(
                icon: LucideIcons.lock,
                title: 'Require Manager PIN for Bill Cancels',
                subtitle: 'Prevent cashiers from voiding bills on their own',
                value: _requirePin,
                activeColor: const Color(0xFFDC2626),
                onChanged: (!_canAdminSecurity || _savingSecurityToggle)
                    ? (_) {}
                    : (v) =>
                        _toggleSetting('require_manager_pin_for_cancel', v),
              ),
              const SizedBox(height: 8),
              SettingsSwitchTile(
                icon: LucideIcons.bellRing,
                title: 'Real-Time Owner Cancel Alerts',
                subtitle: 'Instant push & WhatsApp alerts on cancel attempts',
                value: _alertOwner,
                activeColor: const Color(0xFFDC2626),
                onChanged: (!_canAdminSecurity || _savingSecurityToggle)
                    ? (_) {}
                    : (v) => _toggleSetting('alert_owner_on_cancel', v),
              ),
              const SizedBox(height: 12),
              Text(
                'Owner Phone for WhatsApp Alerts',
                style: GoogleFonts.inter(
                    fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _ownerPhoneCtrl,
                enabled: _canAdminSecurity,
                keyboardType: TextInputType.phone,
                decoration: settingsInputDecoration(
                  context,
                  hint: 'e.g. 9876543210',
                  prefixIcon: const Icon(LucideIcons.phone, size: 16),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: (!_canAdminSecurity || _savingPhone)
                    ? null
                    : _savePhone,
                icon: const Icon(LucideIcons.save, size: 15),
                label: const Text('Save Phone'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsSectionCard(
          icon: LucideIcons.fingerprint,
          iconGradient: const [Color(0xFF0F172A), Color(0xFF334155)],
          title: 'Mobile App Lock',
          subtitle: 'Require fingerprint / face unlock when reopening app',
          child: SettingsSwitchTile(
            icon: LucideIcons.shieldCheck,
            title: 'Biometric App Lock',
            subtitle: _bioSupported
                ? 'Locks terminal automatically after 30s in background'
                : 'Biometrics not available on this device',
            value: _bioEnabled,
            activeColor: const Color(0xFF0F172A),
            onChanged: _bioSupported
                ? (v) async {
                    setState(() => _bioEnabled = v);
                    await _storage.write(
                      key: 'biometric_lock_enabled',
                      value: v ? 'true' : 'false',
                    );
                    _toast(
                      v ? 'Biometric lock enabled ✓' : 'Biometric lock disabled',
                    );
                  }
                : null,
          ),
        ),
      ],
    );
  }
}
