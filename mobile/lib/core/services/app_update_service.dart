import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../network/supabase_config.dart';
import '../offline/connectivity_service.dart';
import '../theme/app_theme.dart';

class AppUpdateStatus {
  final bool enabled;
  final String currentVersion;
  final String latestVersion;
  final String requiredVersion;
  final String downloadUrl;

  const AppUpdateStatus({
    required this.enabled,
    required this.currentVersion,
    required this.latestVersion,
    required this.requiredVersion,
    required this.downloadUrl,
  });

  bool get isMandatory =>
      enabled && isVersionOlder(currentVersion, requiredVersion);

  bool get isUpdateAvailable =>
      enabled && isVersionOlder(currentVersion, latestVersion);

  static bool isVersionOlder(String current, String target) {
    final c = current.split('.').map((e) => int.tryParse(e.trim()) ?? 0).toList();
    final t = target.split('.').map((e) => int.tryParse(e.trim()) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final cv = i < c.length ? c[i] : 0;
      final tv = i < t.length ? t[i] : 0;
      if (cv < tv) return true;
      if (cv > tv) return false;
    }
    return false;
  }
}

class AppUpdateService {
  static const String currentAppVersion = '1.0.0';

  static Future<AppUpdateStatus?> checkForUpdates() async {
    if (!ConnectivityService().isOnline.value) return null;
    try {
      final row = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('platform_config')
            .select('value')
            .eq('key', 'app_update_info')
            .maybeSingle(),
      );
      if (row == null || row['value'] is! Map) return null;
      final val = Map<String, dynamic>.from(row['value'] as Map);
      final enabled =
          (val['enabled'] as bool?) ?? (val['is_active'] as bool?) ?? false;
      final latest = val['latest_version']?.toString() ?? currentAppVersion;
      final requiredVer =
          val['required_version']?.toString() ?? currentAppVersion;
      final url = val['download_url']?.toString() ??
          'https://play.google.com/store/apps/details?id=com.swadeshisolutions.pos';

      return AppUpdateStatus(
        enabled: enabled,
        currentVersion: currentAppVersion,
        latestVersion: latest,
        requiredVersion: requiredVer,
        downloadUrl: url,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateStatus status,
  ) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !status.isMandatory,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              status.isMandatory
                  ? LucideIcons.alertTriangle
                  : LucideIcons.arrowUpCircle,
              color:
                  status.isMandatory ? AppColors.destructive : AppColors.primary,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status.isMandatory ? 'Required App Update' : 'Update Available',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Installed: v${status.currentVersion}\nLatest: v${status.latestVersion}\n\n${status.isMandatory ? 'Please update from Play Store so orders sync to the latest backend.' : 'A newer version is ready on Play Store.'}',
          style: GoogleFonts.inter(fontSize: 13),
        ),
        actions: [
          if (!status.isMandatory)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
          ElevatedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: status.downloadUrl));
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                        'Play Store / download link copied to clipboard ✓'),
                    backgroundColor: AppColors.available,
                  ),
                );
              }
            },
            icon: const Icon(LucideIcons.copy, size: 15),
            label: const Text('Copy Update Link'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
