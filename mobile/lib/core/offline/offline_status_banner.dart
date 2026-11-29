import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../theme/app_theme.dart';
import 'connectivity_service.dart';
import 'offline_sync_manager.dart';

/// Displays live Offline / Pending Sync / Syncing status across the shell.
class OfflineStatusBanner extends StatelessWidget {
  const OfflineStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final conn = ConnectivityService();
    final sync = OfflineSyncManager();

    return ListenableBuilder(
      listenable: Listenable.merge([
        conn.isOnline,
        sync.pendingCount,
        sync.deadLetterCount,
        sync.isSyncing,
      ]),
      builder: (ctx, _) {
        final online = conn.isOnline.value;
        final pending = sync.pendingCount.value;
        final failed = sync.deadLetterCount.value;
        final syncing = sync.isSyncing.value;

        if (online && pending == 0 && failed == 0 && !syncing) {
          return const SizedBox.shrink();
        }

        Color bgColor;
        IconData icon;
        String text;

        if (!online) {
          bgColor = const Color(0xFFB45309); // Amber-700
          icon = LucideIcons.wifiOff;
          text = pending > 0
              ? 'Offline Mode • $pending pending sync'
              : 'Offline Mode • Orders saved locally';
        } else if (syncing) {
          bgColor = AppColors.primary;
          icon = LucideIcons.refreshCw;
          text = 'Syncing $pending queued update${pending == 1 ? '' : 's'}...';
        } else if (failed > 0) {
          bgColor = AppColors.destructive;
          icon = LucideIcons.alertTriangle;
          text = '$failed sync item${failed == 1 ? '' : 's'} need retry';
        } else {
          bgColor = const Color(0xFF0284C7);
          icon = LucideIcons.cloudOff;
          text = '$pending pending update${pending == 1 ? '' : 's'} ready to sync';
        }

        return Material(
          color: bgColor,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (online && !syncing && (pending > 0 || failed > 0))
                    TextButton(
                      onPressed: () {
                        if (failed > 0) {
                          sync.retryDeadLetters();
                        } else {
                          sync.flushQueue(force: true);
                        }
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        failed > 0 ? 'Retry' : 'Sync Now',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
