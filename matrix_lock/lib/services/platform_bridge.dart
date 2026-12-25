import 'package:flutter/services.dart';

import '../models/lock_config.dart';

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

  static Future<void> requestBatteryOptimizationExemption() async {
    try {
      await channel.invokeMethod<void>('requestBatteryOptimizationExemption');
    } on MissingPluginException {
      // Ignored in headless tests
    }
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

  static Future<UpdateInfo> checkForUpdates() async {
    try {
      final result = await channel.invokeMethod<Object?>('checkForUpdates');
      if (result is Map<Object?, Object?>) {
        return UpdateInfo.fromMap(result);
      }
    } on MissingPluginException {
      return const UpdateInfo(
        available: false,
        currentVersion: '1.0.0',
        currentCode: 1,
        latestVersion: '1.0.0',
        releaseNotes: '',
        downloadUrl: '',
        htmlUrl: '',
        assetName: '',
        assetSize: 0,
      );
    }
    return const UpdateInfo(
      available: false,
      currentVersion: '1.0.0',
      currentCode: 1,
      latestVersion: '1.0.0',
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
