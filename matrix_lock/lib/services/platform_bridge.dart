import 'package:flutter/services.dart';

import '../models/lock_config.dart';

class BiometricAuthResult {
  const BiometricAuthResult({required this.success, this.error});

  final bool success;
  final String? error;
}

class PlatformBridge {
  PlatformBridge._();

  static const MethodChannel channel = MethodChannel(
    'com.manueltutalcha.matrixlock/app',
  );

  static Future<LockConfig> getConfig() async {
    try {
      final result = await channel.invokeMethod<Object?>('getConfig');
      if (result is Map<Object?, Object?>) {
        return LockConfig.fromMap(result);
      }
    } on MissingPluginException {
      // Fallback for unit/widget tests
    } on PlatformException {
      // Ignore transient platform error
    }
    return const LockConfig();
  }

  static Future<LockConfig> saveConfig(LockConfig config) async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'saveConfig',
        config.toMap(),
      );
      if (result is Map<Object?, Object?>) {
        return LockConfig.fromMap(result);
      }
    } on MissingPluginException {
      return config;
    }
    return config;
  }

  static Future<PermissionStatus> getPermissionStatus() async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'getPermissionStatus',
      );
      if (result is Map<Object?, Object?>) {
        return PermissionStatus.fromMap(result);
      }
    } on MissingPluginException {
      // Fallback for tests
    }
    return const PermissionStatus();
  }

  static Future<List<InstalledAppInfo>> getInstalledApps() async {
    try {
      final result = await channel.invokeMethod<Object?>('getInstalledApps');
      if (result is List) {
        return result
            .whereType<Map>()
            .map(
              (item) => InstalledAppInfo.fromMap(
                Map<Object?, Object?>.from(item),
              ),
            )
            .toList();
      }
    } on MissingPluginException {
      // Fallback for tests
    }
    return const [];
  }

  static Future<void> requestOverlayPermission() async {
    try {
      await channel.invokeMethod<void>('requestOverlayPermission');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<bool> requestNotificationPermission() async {
    try {
      final granted = await channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> requestInstallPermission() async {
    try {
      await channel.invokeMethod<void>('requestInstallPermission');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> requestAccessibilityPermission() async {
    try {
      await channel.invokeMethod<void>('requestAccessibilityPermission');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> requestNotificationListenerPermission() async {
    try {
      await channel.invokeMethod<void>('requestNotificationListenerPermission');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> openAppDetailsSettings() async {
    try {
      await channel.invokeMethod<void>('openAppDetailsSettings');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> requestBatteryOptimizationExemption() async {
    try {
      await channel.invokeMethod<void>('requestBatteryOptimizationExemption');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<LockConfig?> setRecoveryQuestion({
    required String question,
    required String answer,
  }) async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'setRecoveryQuestion',
        {'question': question, 'answer': answer},
      );
      if (result is Map<Object?, Object?>) {
        return LockConfig.fromMap(result);
      }
    } on MissingPluginException {
      // Ignored in headless tests
    }
    return null;
  }

  static Future<LockConfig?> clearRecoveryQuestion() async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'clearRecoveryQuestion',
      );
      if (result is Map<Object?, Object?>) {
        return LockConfig.fromMap(result);
      }
    } on MissingPluginException {
      // Ignored in headless tests
    }
    return null;
  }

  static Future<bool> verifyRecoveryAnswer(String answer) async {
    try {
      return await channel.invokeMethod<bool>('verifyRecoveryAnswer', answer) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<BiometricAuthResult> authenticateBiometric() async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'authenticateBiometric',
      );
      if (result is Map<Object?, Object?>) {
        return BiometricAuthResult(
          success: result['success'] as bool? ?? false,
          error: result['error'] as String?,
        );
      }
    } on MissingPluginException {
      return const BiometricAuthResult(success: false, error: 'No disponible');
    }
    return const BiometricAuthResult(
      success: false,
      error: 'No se pudo verificar la huella',
    );
  }

  static Future<LockConfig?> resetCredentials({
    List<int>? newPattern,
    String? newPin,
    bool resetConfigGuard = false,
  }) async {
    try {
      final result = await channel.invokeMethod<Object?>('resetCredentials', {
        'newPattern': ?newPattern,
        'newPin': ?newPin,
        'resetConfigGuard': resetConfigGuard,
      });
      if (result is Map<Object?, Object?>) {
        return LockConfig.fromMap(result);
      }
    } on MissingPluginException {
      // Ignored in headless tests
    }
    return null;
  }

  static Future<String?> pickWallpaperImage() async {
    try {
      return await channel.invokeMethod<String>('pickWallpaperImage');
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> clearWallpaperImage() async {
    try {
      await channel.invokeMethod<void>('clearWallpaperImage');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> launchLockNow() async {
    try {
      await channel.invokeMethod<void>('launchLockNow');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> unlockScreen() async {
    try {
      await channel.invokeMethod<void>('unlockScreen');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> cancelAppLock() async {
    try {
      await channel.invokeMethod<void>('cancelAppLock');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> openShieldedAlert(String packageName) async {
    try {
      await channel.invokeMethod<void>('openShieldedAlert', packageName);
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<void> setVolumeRecording(bool active) async {
    try {
      await channel.invokeMethod<void>('setVolumeRecording', active);
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<bool> consumeLaunchUpdateFlag() async {
    try {
      return await channel.invokeMethod<bool>('consumeLaunchUpdateFlag') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> consumeLaunchAppLockFlag() async {
    try {
      return await channel.invokeMethod<bool>('consumeLaunchAppLockFlag') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> consumeStartRecovery() async {
    try {
      await channel.invokeMethod<void>('consumeStartRecovery');
    } on MissingPluginException {
      // Ignored in headless tests
    }
  }

  static Future<ShortcutStatus> getShortcutStatus() async {
    try {
      final result = await channel.invokeMethod<Object?>('getShortcutStatus');
      if (result is Map<Object?, Object?>) {
        return ShortcutStatus.fromMap(result);
      }
    } on MissingPluginException {
      // Fallback for tests
    }
    return const ShortcutStatus();
  }

  static Future<ShortcutStatus> setDeviceLockShortcut(bool enabled) async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'setDeviceLockShortcut',
        enabled,
      );
      if (result is Map<Object?, Object?>) {
        return ShortcutStatus.fromMap(result);
      }
    } on MissingPluginException {
      return ShortcutStatus(deviceLock: enabled);
    }
    return ShortcutStatus(deviceLock: enabled);
  }

  static Future<ShortcutStatus> setAppLockShortcut(bool enabled) async {
    try {
      final result = await channel.invokeMethod<Object?>(
        'setAppLockShortcut',
        enabled,
      );
      if (result is Map<Object?, Object?>) {
        return ShortcutStatus.fromMap(result);
      }
    } on MissingPluginException {
      return ShortcutStatus(appLock: enabled);
    }
    return ShortcutStatus(appLock: enabled);
  }

  static Future<bool> pinDeviceLockShortcut() async {
    try {
      return await channel.invokeMethod<bool>('pinDeviceLockShortcut') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> pinAppLockShortcut() async {
    try {
      return await channel.invokeMethod<bool>('pinAppLockShortcut') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> openExternalUrl(String url) async {
    try {
      return await channel.invokeMethod<bool>('openExternalUrl', url) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<UpdateInfo> checkForUpdates() async {
    try {
      final result = await channel.invokeMethod<Object?>('checkForUpdates');
      if (result is Map<Object?, Object?>) {
        return UpdateInfo.fromMap(result);
      }
    } on MissingPluginException {
      return const UpdateInfo(
        available: false,
        currentVersion: '1.3.0',
        currentCode: 6,
        latestVersion: '1.3.0',
        releaseNotes: '',
        downloadUrl: '',
        htmlUrl: '',
        assetName: '',
        assetSize: 0,
      );
    }
    return const UpdateInfo(
      available: false,
      currentVersion: '1.3.0',
      currentCode: 6,
      latestVersion: '1.3.0',
      releaseNotes: '',
      downloadUrl: '',
      htmlUrl: '',
      assetName: '',
      assetSize: 0,
      error: 'Respuesta vacía del verificador',
    );
  }

  static Future<Map<Object?, Object?>?> downloadAndInstallUpdate(
    String downloadUrl,
  ) async {
    return channel.invokeMapMethod<Object?, Object?>(
      'downloadAndInstallUpdate',
      {'downloadUrl': downloadUrl},
    );
  }
}
