import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final nativeBridgeServiceProvider = Provider<NativeBridgeService>((ref) {
  return NativeBridgeService();
});

class NativeBridgeService {
  static const _channel = MethodChannel('com.mindfullock/control');
  static const _eventChannel = EventChannel('com.mindfullock/app_events');

  Future<T?> _invokeSafe<T>(
    String method, {
    dynamic arguments,
    T? fallback,
  }) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException catch (e) {
      debugPrint("Missing native handler for '$method': $e");
      return fallback;
    } on PlatformException catch (e) {
      debugPrint("Platform error on '$method': '${e.message}'.");
      return fallback;
    } catch (e) {
      debugPrint("Unexpected error on '$method': '$e'.");
      return fallback;
    }
  }

  Future<Uint8List?> getAppIcon(String packageName) async {
    try {
      final dynamic result = await _channel.invokeMethod('getAppIcon', {
        'packageName': packageName,
      });
      if (result is Uint8List) {
        return result;
      } else if (result is List<dynamic>) {
        return Uint8List.fromList(result.cast<int>());
      }
      return null;
    } on MissingPluginException catch (e) {
      debugPrint("Missing native handler for 'getAppIcon': $e");
      return null;
    } on PlatformException catch (e) {
      debugPrint("Failed to get app icon for $packageName: '${e.message}'.");
      return null;
    } catch (e) {
      debugPrint("Failed to get app icon for $packageName: '$e'.");
      return null;
    }
  }

  Future<void> startMonitoring(List<Map<String, dynamic>> blockedRules) async {
    await _invokeSafe<void>(
      'startMonitoring',
      arguments: {'blocked_packages': blockedRules},
    );
  }

  Future<void> stopMonitoring() async {
    await _invokeSafe<void>('stopMonitoring');
  }

  Future<void> updateBlockedList(List<Map<String, dynamic>> rules) async {
    await _invokeSafe<void>(
      'updateBlockedList',
      arguments: {'blocked_packages': rules},
    );
  }

  Future<Map<String, bool>> checkAllPermissions() async {
    final usage = await _invokeSafe<bool>('checkUsagePermission', fallback: false) ?? false;
    final overlay = await _invokeSafe<bool>('checkOverlayPermission', fallback: false) ?? false;
    final notification = await _invokeSafe<bool>('checkNotificationPermission', fallback: false) ?? false;
    final battery = await _invokeSafe<bool>('checkBatteryOptimization', fallback: false) ?? false;
    final accessibility = await _invokeSafe<bool>('checkAccessibilityPermission', fallback: false) ?? false;
    return {
      'usage': usage,
      'overlay': overlay,
      'notification': notification,
      'battery': battery,
      'accessibility': accessibility,
    };
  }

  Future<void> openSettingsFor(String type) async {
    switch (type) {
      case 'usage':
        await _invokeSafe<void>('openUsageSettings');
        break;
      case 'overlay':
        await _invokeSafe<void>('openOverlaySettings');
        break;
      case 'notification':
        await _invokeSafe<void>('openNotificationSettings');
        break;
      case 'battery':
        await _invokeSafe<void>('openBatterySettings');
        break;
      case 'accessibility':
        await _invokeSafe<void>('requestAccessibilityPermission');
        break;
      case 'appDetails':
        await _invokeSafe<void>('openAppDetailsSettings');
        break;
    }
  }

  /// Returns monotonic wall-clock UTC from native ClockGuard (falls back to local UTC if unavailable).
  Future<DateTime> getTrustedNowUtc() async {
    final millis = await _invokeSafe<int>('getTrustedNowUtc');
    if (millis != null && millis > 0) {
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    }
    return DateTime.now().toUtc();
  }

  /// Syncs authoritative server UTC timestamp to native ClockGuard (re-anchors if drift > 5 min).
  Future<bool> syncServerTimeUtc(DateTime serverUtc) async {
    final res = await _invokeSafe<bool>(
      'syncServerTimeUtc',
      arguments: {'server_utc_ms': serverUtc.toUtc().millisecondsSinceEpoch},
      fallback: false,
    );
    return res ?? false;
  }

  /// Checks whether AppMonitorService stopped longer than threshold while active rules existed.
  Future<Map<String, dynamic>?> checkServiceDowntime() async {
    final res = await _invokeSafe<Map<dynamic, dynamic>>('checkServiceDowntime');
    if (res == null) return null;
    return res.map((k, v) => MapEntry(k.toString(), v));
  }

  /// Returns device manufacturer & model (e.g. ITEL, Samsung, Xiaomi) for Ketahanan guidance.
  Future<Map<String, String>> getDeviceManufacturer() async {
    final res = await _invokeSafe<Map<dynamic, dynamic>>('getDeviceManufacturer');
    if (res == null) return const {'manufacturer': '', 'model': ''};
    return {
      'manufacturer': (res['manufacturer'] ?? '').toString(),
      'model': (res['model'] ?? '').toString(),
    };
  }

  Future<List<Map<String, dynamic>>> getInstalledApps() async {
    final appsList = await _invokeSafe<List<dynamic>>('getInstalledApps', fallback: const []);
    if (appsList == null) return [];
    try {
      return appsList.map((dynamic item) => Map<String, dynamic>.from(item as Map)).toList();
    } catch (e) {
      debugPrint("Failed to parse installed apps: '$e'.");
      return [];
    }
  }

  Future<Map<String, int>> getNativeQuotaUsage() async {
    final res = await _invokeSafe<Map<dynamic, dynamic>>('getNativeQuotaUsage');
    if (res == null) return {};
    try {
      return res.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    } catch (e) {
      debugPrint("Failed to parse native quota usage: $e");
      return {};
    }
  }

  Future<Map<String, dynamic>?> getAppUsageComparison(
    String packageName,
    int lockStartTimeMillis,
  ) async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
        'getAppUsageComparison',
        {
          'package_name': packageName,
          'lock_start_time': lockStartTimeMillis,
        },
      );
    } on MissingPluginException catch (e) {
      debugPrint("Missing native handler for 'getAppUsageComparison': $e");
      return null;
    } on PlatformException catch (e) {
      debugPrint("Failed to get app usage comparison: '${e.message}'.");
      return null;
    } catch (e) {
      debugPrint("Failed to get app usage comparison: $e");
      return null;
    }
  }

  Future<void> setCommitmentMode(bool isCommitment) async {
    try {
      await _channel.invokeMethod('setCommitmentMode', {'isCommitment': isCommitment});
    } on MissingPluginException {
      // Safe fallback in unit/widget tests
    } catch (_) {}
  }

  Future<void> grantUninstallApproval({int durationMinutes = 10}) async {
    try {
      await _channel.invokeMethod('grantUninstallApproval', {
        'durationMinutes': durationMinutes,
      });
    } on MissingPluginException {
      // Safe fallback in unit/widget tests
    } catch (_) {}
  }

  Future<void> setSessionReminderEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod('setSessionReminderEnabled', {'enabled': enabled});
    } on MissingPluginException {
      // Safe fallback in unit/widget tests
    } catch (_) {}
  }

  Future<void> saveHeartbeatCredentials({
    required String deviceId,
    String? deviceSecret,
    required String apiBaseUrl,
  }) async {
    try {
      await _channel.invokeMethod('saveHeartbeatCredentials', {
        'deviceId': deviceId,
        if (deviceSecret != null) 'deviceSecret': deviceSecret,
        'apiBaseUrl': apiBaseUrl,
      });
    } on MissingPluginException {
      // Safe fallback in unit/widget tests
    } catch (_) {}
  }

  Future<void> clearHeartbeatCredentials() async {
    try {
      await _channel.invokeMethod('clearHeartbeatCredentials');
    } on MissingPluginException {
      // Safe fallback in unit/widget tests
    } catch (_) {}
  }

  Stream<String> get appBlockedEvents {
    return _eventChannel.receiveBroadcastStream().map((dynamic event) => event.toString());
  }
}
