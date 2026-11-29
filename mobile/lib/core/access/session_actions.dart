import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../network/supabase_config.dart';
import '../theme/app_theme.dart';
import 'access_controller.dart';

/// Shared sign-out confirmation & session cleanup used by Settings, More sheet, and Sidebar.
Future<void> confirmAndSignOut(BuildContext context) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        'Sign Out?',
        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
      ),
      content: const Text(
        'Are you sure you want to sign out from this terminal?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.destructive,
            foregroundColor: Colors.white,
          ),
          child: const Text('Sign Out'),
        ),
      ],
    ),
  );

  if (confirm != true || !context.mounted) return;

  try {
    await SupabaseConfig.client.auth.signOut();
  } catch (_) {}

  AccessController().clear();

  if (!context.mounted) return;
  Navigator.of(context).pushNamedAndRemoveUntil('/signin', (route) => false);
}
