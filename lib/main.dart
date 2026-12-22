import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/models/lock_entry.dart';
import 'core/models/quota_entry.dart';
import 'core/theme/jeda_theme.dart';
import 'core/theme/jeda_colors.dart';
import 'core/theme/jeda_typography.dart';
import 'core/services/storage_service.dart';
import 'features/onboarding/feature_walkthrough_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/lock_manager/unlock_request_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Neutral fallback widget on unhandled build errors + log original error
  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('Unhandled widget build error: ${details.exceptionAsString()}');
    if (details.stack != null) {
      debugPrint(details.stack.toString());
    }
    return Material(
      color: JedaColors.background,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    color: JedaColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.error_outline_rounded, size: 32, color: JedaColors.primaryDark),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Terjadi kesalahan tampilan',
                  style: JedaTypography.labelBold,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Silakan kembali atau muat ulang layar ini. Penguncian aplikasi lokal tetap berjalan di latar belakang.',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary, height: 1.4),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  };
  
  // Initialize Hive for local storage
  await Hive.initFlutter();
  
  // Register Adapters (NOTE: Hive typeId 1 was legacy BlockedDomain — retired, DO NOT REUSE)
  Hive.registerAdapter(LockEntryAdapter());
  Hive.registerAdapter(QuotaEntryAdapter());

  // Initialize Storage Service (expired locks are cleaned in Dashboard using ClockGuard trustedNow)
  final storageService = StorageService();
  await storageService.init();
  
  runApp(ProviderScope(
    overrides: [
      storageServiceProvider.overrideWithValue(storageService),
    ],
    child: JedaApp(storageService: storageService),
  ));
}

class JedaApp extends StatelessWidget {
  final StorageService storageService;

  const JedaApp({super.key, required this.storageService});

  @override
  Widget build(BuildContext context) {
    final isUnlockRoute = PlatformDispatcher.instance.defaultRouteName == '/unlock-request';
    return MaterialApp(
      title: 'Jeda',
      debugShowCheckedModeBanner: false,
      theme: JedaTheme.lightTheme,
      // Strict route isolation: UnlockRequestActivity ONLY renders UnlockRequestScreen (no path to Dashboard/Edit)
      // First-time users see FeatureWalkthroughScreen -> PermissionOnboardingScreen -> DashboardScreen.
      home: isUnlockRoute
          ? const UnlockRequestScreen()
          : (storageService.isOnboardingDone()
              ? const DashboardScreen()
              : const FeatureWalkthroughScreen()),
    );
  }
}
