import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/hardware/thermal_printer_service.dart';
import '../../../../core/theme/app_theme.dart';

/// Matches Image 5 (`Thermal Printer Setup` dialog — 58mm / 80mm, Connect, Test Print KOT / Bill).
class QsPrinterSetupDialog extends StatefulWidget {
  final String restaurantName;

  const QsPrinterSetupDialog({super.key, required this.restaurantName});

  static Future<void> show(
    BuildContext context, {
    required String restaurantName,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => QsPrinterSetupDialog(restaurantName: restaurantName),
    );
  }

  @override
  State<QsPrinterSetupDialog> createState() => _QsPrinterSetupDialogState();
}

class _QsPrinterSetupDialogState extends State<QsPrinterSetupDialog> {
  final _printer = ThermalPrinterService();
  int _paperMm = 80;
  bool _connected = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _paperMm = _printer.paperWidth == 32 ? 58 : 80;
    _checkConn();
  }

  Future<void> _checkConn() async {
    final c = _printer.activeTransport == PrinterTransport.bluetooth
        ? await _printer.isBluetoothConnected()
        : (_printer.configuredLanIp?.isNotEmpty == true);
    if (mounted) setState(() => _connected = c);
  }

  Future<void> _selectPaper(int mm) async {
    setState(() => _paperMm = mm);
    await _printer.setPaperWidth(mm == 58 ? 32 : 48);
  }

  Future<void> _testPrintKot() async {
    setState(() => _busy = true);
    try {
      final bytes = _printer.buildKOTBytes(
        tableName: 'Token #001 (TEST)',
        serverName: 'QuickServe',
        orderType: 'takeaway',
        roundNumber: 1,
        items: const [
          {'name': 'Paneer Tikka', 'quantity': 1, 'notes': 'Test print'},
        ],
        customWidth: _paperMm == 58 ? 32 : 48,
      );
      final ok = await _printer.printBuffer(bytes: bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Test KOT sent to printer.' : 'Printer not connected.',
          ),
          backgroundColor: ok ? const Color(0xFF059669) : AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Print error: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testPrintBill() async {
    setState(() => _busy = true);
    try {
      final bytes = _printer.buildReceiptBytes(
        restaurantName: widget.restaurantName,
        orderNumber: 'TEST-001',
        customerName: 'Counter Test',
        items: const [
          {'name': 'Test Item', 'quantity': 1, 'price': 100.0},
        ],
        subtotal: 100,
        tax: 5,
        total: 105,
        customWidth: _paperMm == 58 ? 32 : 48,
      );
      final ok = await _printer.printBuffer(bytes: bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Test bill sent to printer.' : 'Printer not connected.',
          ),
          backgroundColor: ok ? const Color(0xFF059669) : AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Print error: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(LucideIcons.printer,
                      color: Color(0xFF1E3A8A), size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Thermal Printer Setup',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Configure paper size & test KOT / bill output',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'PAPER WIDTH SIZE',
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _paperTile(
                    mm: 58,
                    title: '58 mm',
                    sub: '2-inch Mobile POS\n32 chars / line',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _paperTile(
                    mm: 80,
                    title: '80 mm',
                    sub: '3-inch Desktop\n48 chars / line',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.surfaceMutedColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _connected
                          ? const Color(0xFF10B981)
                          : const Color(0xFF94A3B8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _connected ? 'Connected' : 'Disconnected',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Bluetooth / LAN Printer',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await _printer.autoConnectPairedPrinter(
                        requestPermission: true,
                      );
                      await _checkConn();
                      if (!mounted) return;
                      if (!_connected) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Pair a Bluetooth printer or set LAN IP in Settings -> Printer.',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF141B41),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Connect'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'VERIFY OUTPUT',
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _testPrintKot,
                    icon: const Icon(LucideIcons.fileText,
                        size: 15, color: Color(0xFFEA580C)),
                    label: const Text('Test KOT'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _testPrintBill,
                    icon: const Icon(LucideIcons.receipt,
                        size: 15, color: Color(0xFF059669)),
                    label: const Text('Test Bill'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _paperTile({
    required int mm,
    required String title,
    required String sub,
  }) {
    final selected = _paperMm == mm;
    return InkWell(
      onTap: () => _selectPaper(mm),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEEF2FF) : context.cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF1E3A8A) : context.borderColor,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: selected ? const Color(0xFF1E3A8A) : context.textColor,
                  ),
                ),
                if (selected)
                  const Icon(LucideIcons.check,
                      size: 16, color: Color(0xFF1E3A8A)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              sub,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                color: context.mutedTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
