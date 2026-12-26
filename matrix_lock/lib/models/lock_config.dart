import 'dart:typed_data';

enum BackgroundMode {
  black('black'),
  matrix('matrix'),
  image('image');

  const BackgroundMode(this.id);
  final String id;

  static BackgroundMode fromId(String? value) {
    return BackgroundMode.values.firstWhere(
      (mode) => mode.id == value,
      orElse: () => BackgroundMode.matrix,
    );
  }
}

enum UnlockMethod {
  volume('volume'),
  pattern('pattern'),
  longPress('long_press'),
  pin('pin');

  const UnlockMethod(this.id);
  final String id;

  static UnlockMethod fromId(String? value) {
    return UnlockMethod.values.firstWhere(
      (method) => method.id == value,
      orElse: () => UnlockMethod.volume,
    );
  }
}

enum AppUnlockMethod {
  pattern('pattern'),
  pin('pin');

  const AppUnlockMethod(this.id);
  final String id;

  static AppUnlockMethod fromId(String? value) {
    return AppUnlockMethod.values.firstWhere(
      (method) => method.id == value,
      orElse: () => AppUnlockMethod.pattern,
    );
  }
}

enum LongPressSector {
  topRight('top_right', 'Esquina superior derecha'),
  topLeft('top_left', 'Esquina superior izquierda'),
  bottomRight('bottom_right', 'Esquina inferior derecha'),
  bottomLeft('bottom_left', 'Esquina inferior izquierda'),
  center('center', 'Centro de la pantalla');

  const LongPressSector(this.id, this.label);
  final String id;
  final String label;

  static LongPressSector fromId(String? value) {
    return LongPressSector.values.firstWhere(
      (sector) => sector.id == value,
      orElse: () => LongPressSector.topRight,
    );
  }
}

class ShieldedAlert {
  const ShieldedAlert({
    required this.packageName,
    required this.colorValue,
    required this.isCall,
    required this.count,
    required this.timestampMs,
  });

  final String packageName;
  final int colorValue;
  final bool isCall;
  final int count;
  final int timestampMs;

  factory ShieldedAlert.fromMap(Map<Object?, Object?> map) {
    return ShieldedAlert(
      packageName: map['packageName'] as String? ?? '',
      colorValue: (map['color'] as num?)?.toInt() ?? 0xFF00FF41,
      isCall: map['isCall'] as bool? ?? false,
      count: (map['count'] as num?)?.toInt() ?? 1,
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.appName,
    required this.locked,
    required this.defaultColorValue,
    required this.colorValue,
    this.iconBytes,
  });

  final String packageName;
  final String appName;
  final bool locked;
  final int defaultColorValue;
  final int colorValue;
  final Uint8List? iconBytes;

  factory InstalledAppInfo.fromMap(Map<Object?, Object?> map) {
    final rawIcon = map['iconBytes'];
    return InstalledAppInfo(
      packageName: map['packageName'] as String? ?? '',
      appName: map['appName'] as String? ?? '',
      locked: map['locked'] as bool? ?? false,
      defaultColorValue: (map['defaultColor'] as num?)?.toInt() ?? 0xFF00FF41,
      colorValue: (map['color'] as num?)?.toInt() ?? 0xFF00FF41,
      iconBytes: rawIcon is Uint8List ? rawIcon : null,
    );
  }

  InstalledAppInfo copyWith({bool? locked, int? colorValue}) {
    return InstalledAppInfo(
      packageName: packageName,
      appName: appName,
      locked: locked ?? this.locked,
      defaultColorValue: defaultColorValue,
      colorValue: colorValue ?? this.colorValue,
      iconBytes: iconBytes,
    );
  }
}

class LockConfig {
  const LockConfig({
    this.serviceEnabled = true,
    this.triggerOnScreenOn = true,
    this.triggerOnPowerConnected = true,
    this.allowEmergencyCornerBackup = true,
    this.backgroundMode = BackgroundMode.matrix,
    this.matrixColorValue = 0xFF00FF41,
    this.targetFps = 24,
    this.matrixDensity = 0.75,
    this.lockBrightness = 0.12,
    this.wallpaperPath = '',
    this.wallpaperDim = 0.45,
    this.unlockMethod = UnlockMethod.volume,
    this.volumePattern = const ['UP', 'UP', 'DOWN', 'DOWN', 'DOWN'],
    this.touchPattern = const [0, 1, 2, 5, 8],
    this.patternHidden = false,
    this.longPressSector = LongPressSector.topRight,
    this.longPressDurationMs = 1500,
    this.longPressHidden = true,
    this.pinCode = '1234',
    this.protectConfig = false,
    this.configGuardType = 'pin',
    this.configPin = '1234',
    this.configPattern = const [0, 1, 2, 5, 8],
    this.appLockEnabled = false,
    this.lockedApps = const [],
    this.appUnlockMethod = AppUnlockMethod.pattern,
    this.hideNotificationsForLockedApps = true,
    this.appColors = const {},
    this.recoveryQuestion = '',
    this.hasRecoveryQuestion = false,
    this.biometricRecoveryEnabled = true,
    this.biometricAvailable = false,
    this.lockMode = 'screen_lock',
    this.targetPackage = '',
    this.targetAppName = '',
    this.targetAppColorValue = 0xFF00FF41,
    this.shieldedAlerts = const [],
    this.startRecovery = false,
    this.autoUpdateCheckEnabled = true,
    this.githubOwner = 'manueltutalcha-boop',
    this.githubRepo = 'matrix-lock-security',
    this.appVersionName = '1.3.0',
    this.appVersionCode = 6,
    this.serviceRunning = false,
  });

  final bool serviceEnabled;
  final bool triggerOnScreenOn;
  final bool triggerOnPowerConnected;
  final bool allowEmergencyCornerBackup;
  final BackgroundMode backgroundMode;
  final int matrixColorValue;
  final int targetFps;
  final double matrixDensity;
  final double lockBrightness;
  final String wallpaperPath;
  final double wallpaperDim;
  final UnlockMethod unlockMethod;
  final List<String> volumePattern;
  final List<int> touchPattern;
  final bool patternHidden;
  final LongPressSector longPressSector;
  final int longPressDurationMs;
  final bool longPressHidden;
  final String pinCode;
  final bool protectConfig;
  final String configGuardType;
  final String configPin;
  final List<int> configPattern;
  final bool appLockEnabled;
  final List<String> lockedApps;
  final AppUnlockMethod appUnlockMethod;
  final bool hideNotificationsForLockedApps;
  final Map<String, int> appColors;
  final String recoveryQuestion;
  final bool hasRecoveryQuestion;
  final bool biometricRecoveryEnabled;
  final bool biometricAvailable;
  final String lockMode;
  final String targetPackage;
  final String targetAppName;
  final int targetAppColorValue;
  final List<ShieldedAlert> shieldedAlerts;
  final bool startRecovery;
  final bool autoUpdateCheckEnabled;
  final String githubOwner;
  final String githubRepo;
  final String appVersionName;
  final int appVersionCode;
  final bool serviceRunning;

  bool get isAppLockMode => lockMode == 'app_lock';

  factory LockConfig.fromMap(Map<Object?, Object?> map) {
    final volumeRaw = map['volumePattern'];
    final volumeList = volumeRaw is List
        ? volumeRaw
              .whereType<String>()
              .where((e) => e == 'UP' || e == 'DOWN')
              .toList()
        : const ['UP', 'UP', 'DOWN', 'DOWN', 'DOWN'];

    final touchRaw = map['touchPattern'];
    final touchList = touchRaw is List
        ? touchRaw
              .whereType<num>()
              .map((e) => e.toInt())
              .where((e) => e >= 0 && e <= 8)
              .toList()
        : const [0, 1, 2, 5, 8];

    final configPatternRaw = map['configPattern'];
    final configPatternList = configPatternRaw is List
        ? configPatternRaw
              .whereType<num>()
              .map((e) => e.toInt())
              .where((e) => e >= 0 && e <= 8)
              .toList()
        : const [0, 1, 2, 5, 8];

    final lockedAppsRaw = map['lockedApps'];
    final lockedAppsList = lockedAppsRaw is List
        ? lockedAppsRaw.whereType<String>().toList()
        : const <String>[];

    final colorsRaw = map['appColors'];
    final colorsMap = <String, int>{};
    if (colorsRaw is Map) {
      for (final entry in colorsRaw.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is String && val is num) {
          colorsMap[key] = val.toInt();
        }
      }
    }

    final alertsRaw = map['shieldedAlerts'];
    final alertsList = <ShieldedAlert>[];
    if (alertsRaw is List) {
      for (final item in alertsRaw) {
        if (item is Map) {
          alertsList.add(
            ShieldedAlert.fromMap(Map<Object?, Object?>.from(item)),
          );
        }
      }
    }

    return LockConfig(
      serviceEnabled: map['serviceEnabled'] as bool? ?? true,
      triggerOnScreenOn: map['triggerOnScreenOn'] as bool? ?? true,
      triggerOnPowerConnected: map['triggerOnPowerConnected'] as bool? ?? true,
      allowEmergencyCornerBackup:
          map['allowEmergencyCornerBackup'] as bool? ?? true,
      backgroundMode: BackgroundMode.fromId(map['backgroundMode'] as String?),
      matrixColorValue: (map['matrixColor'] as num?)?.toInt() ?? 0xFF00FF41,
      targetFps: ((map['targetFps'] as num?)?.toInt() ?? 24).clamp(10, 60),
      matrixDensity: ((map['matrixDensity'] as num?)?.toDouble() ?? 0.75).clamp(
        0.3,
        1.0,
      ),
      lockBrightness: (map['lockBrightness'] as num?)?.toDouble() ?? 0.12,
      wallpaperPath: map['wallpaperPath'] as String? ?? '',
      wallpaperDim: ((map['wallpaperDim'] as num?)?.toDouble() ?? 0.45).clamp(
        0.0,
        0.9,
      ),
      unlockMethod: UnlockMethod.fromId(map['unlockMethod'] as String?),
      volumePattern: volumeList.isEmpty
          ? const ['UP', 'UP', 'DOWN', 'DOWN', 'DOWN']
          : volumeList,
      touchPattern: touchList.length < 4 ? const [0, 1, 2, 5, 8] : touchList,
      patternHidden: map['patternHidden'] as bool? ?? false,
      longPressSector: LongPressSector.fromId(
        map['longPressSector'] as String?,
      ),
      longPressDurationMs:
          ((map['longPressDurationMs'] as num?)?.toInt() ?? 1500).clamp(
            500,
            10000,
          ),
      longPressHidden: map['longPressHidden'] as bool? ?? true,
      pinCode: map['pinCode'] as String? ?? '1234',
      protectConfig: map['protectConfig'] as bool? ?? false,
      configGuardType: map['configGuardType'] as String? ?? 'pin',
      configPin: map['configPin'] as String? ?? '1234',
      configPattern: configPatternList.length < 4
          ? const [0, 1, 2, 5, 8]
          : configPatternList,
      appLockEnabled: map['appLockEnabled'] as bool? ?? false,
      lockedApps: lockedAppsList,
      appUnlockMethod: AppUnlockMethod.fromId(
        map['appUnlockMethod'] as String?,
      ),
      hideNotificationsForLockedApps:
          map['hideNotificationsForLockedApps'] as bool? ?? true,
      appColors: colorsMap,
      recoveryQuestion: map['recoveryQuestion'] as String? ?? '',
      hasRecoveryQuestion: map['hasRecoveryQuestion'] as bool? ?? false,
      biometricRecoveryEnabled:
          map['biometricRecoveryEnabled'] as bool? ?? true,
      biometricAvailable: map['biometricAvailable'] as bool? ?? false,
      lockMode: map['lockMode'] as String? ?? 'screen_lock',
      targetPackage: map['targetPackage'] as String? ?? '',
      targetAppName: map['targetAppName'] as String? ?? '',
      targetAppColorValue:
          (map['targetAppColor'] as num?)?.toInt() ??
          ((map['matrixColor'] as num?)?.toInt() ?? 0xFF00FF41),
      shieldedAlerts: alertsList,
      startRecovery: map['startRecovery'] as bool? ?? false,
      autoUpdateCheckEnabled: map['autoUpdateCheckEnabled'] as bool? ?? true,
      githubOwner: map['githubOwner'] as String? ?? 'manueltutalcha-boop',
      githubRepo: map['githubRepo'] as String? ?? 'matrix-lock-security',
      appVersionName: map['appVersionName'] as String? ?? '1.3.0',
      appVersionCode: (map['appVersionCode'] as num?)?.toInt() ?? 6,
      serviceRunning: map['serviceRunning'] as bool? ?? false,
    );
  }

  LockConfig copyWith({
    bool? serviceEnabled,
    bool? triggerOnScreenOn,
    bool? triggerOnPowerConnected,
    bool? allowEmergencyCornerBackup,
    BackgroundMode? backgroundMode,
    int? matrixColorValue,
    int? targetFps,
    double? matrixDensity,
    double? lockBrightness,
    String? wallpaperPath,
    double? wallpaperDim,
    UnlockMethod? unlockMethod,
    List<String>? volumePattern,
    List<int>? touchPattern,
    bool? patternHidden,
    LongPressSector? longPressSector,
    int? longPressDurationMs,
    bool? longPressHidden,
    String? pinCode,
    bool? protectConfig,
    String? configGuardType,
    String? configPin,
    List<int>? configPattern,
    bool? appLockEnabled,
    List<String>? lockedApps,
    AppUnlockMethod? appUnlockMethod,
    bool? hideNotificationsForLockedApps,
    Map<String, int>? appColors,
    String? recoveryQuestion,
    bool? hasRecoveryQuestion,
    bool? biometricRecoveryEnabled,
    bool? biometricAvailable,
    String? lockMode,
    String? targetPackage,
    String? targetAppName,
    int? targetAppColorValue,
    List<ShieldedAlert>? shieldedAlerts,
    bool? startRecovery,
    bool? autoUpdateCheckEnabled,
    String? githubOwner,
    String? githubRepo,
    String? appVersionName,
    int? appVersionCode,
    bool? serviceRunning,
  }) {
    return LockConfig(
      serviceEnabled: serviceEnabled ?? this.serviceEnabled,
      triggerOnScreenOn: triggerOnScreenOn ?? this.triggerOnScreenOn,
      triggerOnPowerConnected:
          triggerOnPowerConnected ?? this.triggerOnPowerConnected,
      allowEmergencyCornerBackup:
          allowEmergencyCornerBackup ?? this.allowEmergencyCornerBackup,
      backgroundMode: backgroundMode ?? this.backgroundMode,
      matrixColorValue: matrixColorValue ?? this.matrixColorValue,
      targetFps: targetFps ?? this.targetFps,
      matrixDensity: matrixDensity ?? this.matrixDensity,
      lockBrightness: lockBrightness ?? this.lockBrightness,
      wallpaperPath: wallpaperPath ?? this.wallpaperPath,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      unlockMethod: unlockMethod ?? this.unlockMethod,
      volumePattern: volumePattern ?? this.volumePattern,
      touchPattern: touchPattern ?? this.touchPattern,
      patternHidden: patternHidden ?? this.patternHidden,
      longPressSector: longPressSector ?? this.longPressSector,
      longPressDurationMs: longPressDurationMs ?? this.longPressDurationMs,
      longPressHidden: longPressHidden ?? this.longPressHidden,
      pinCode: pinCode ?? this.pinCode,
      protectConfig: protectConfig ?? this.protectConfig,
      configGuardType: configGuardType ?? this.configGuardType,
      configPin: configPin ?? this.configPin,
      configPattern: configPattern ?? this.configPattern,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      lockedApps: lockedApps ?? this.lockedApps,
      appUnlockMethod: appUnlockMethod ?? this.appUnlockMethod,
      hideNotificationsForLockedApps:
          hideNotificationsForLockedApps ?? this.hideNotificationsForLockedApps,
      appColors: appColors ?? this.appColors,
      recoveryQuestion: recoveryQuestion ?? this.recoveryQuestion,
      hasRecoveryQuestion: hasRecoveryQuestion ?? this.hasRecoveryQuestion,
      biometricRecoveryEnabled:
          biometricRecoveryEnabled ?? this.biometricRecoveryEnabled,
      biometricAvailable: biometricAvailable ?? this.biometricAvailable,
      lockMode: lockMode ?? this.lockMode,
      targetPackage: targetPackage ?? this.targetPackage,
      targetAppName: targetAppName ?? this.targetAppName,
      targetAppColorValue: targetAppColorValue ?? this.targetAppColorValue,
      shieldedAlerts: shieldedAlerts ?? this.shieldedAlerts,
      startRecovery: startRecovery ?? this.startRecovery,
      autoUpdateCheckEnabled:
          autoUpdateCheckEnabled ?? this.autoUpdateCheckEnabled,
      githubOwner: githubOwner ?? this.githubOwner,
      githubRepo: githubRepo ?? this.githubRepo,
      appVersionName: appVersionName ?? this.appVersionName,
      appVersionCode: appVersionCode ?? this.appVersionCode,
      serviceRunning: serviceRunning ?? this.serviceRunning,
    );
  }

  Map<String, Object> toMap() => {
    'serviceEnabled': serviceEnabled,
    'triggerOnScreenOn': triggerOnScreenOn,
    'triggerOnPowerConnected': triggerOnPowerConnected,
    'allowEmergencyCornerBackup': allowEmergencyCornerBackup,
    'backgroundMode': backgroundMode.id,
    'matrixColor': matrixColorValue,
    'targetFps': targetFps,
    'matrixDensity': matrixDensity,
    'lockBrightness': lockBrightness,
    'wallpaperPath': wallpaperPath,
    'wallpaperDim': wallpaperDim,
    'unlockMethod': unlockMethod.id,
    'volumePattern': volumePattern,
    'touchPattern': touchPattern,
    'patternHidden': patternHidden,
    'longPressSector': longPressSector.id,
    'longPressDurationMs': longPressDurationMs,
    'longPressHidden': longPressHidden,
    'pinCode': pinCode,
    'protectConfig': protectConfig,
    'configGuardType': configGuardType,
    'configPin': configPin,
    'configPattern': configPattern,
    'appLockEnabled': appLockEnabled,
    'lockedApps': lockedApps,
    'appUnlockMethod': appUnlockMethod.id,
    'hideNotificationsForLockedApps': hideNotificationsForLockedApps,
    'appColors': appColors,
    'biometricRecoveryEnabled': biometricRecoveryEnabled,
    'autoUpdateCheckEnabled': autoUpdateCheckEnabled,
    'githubOwner': githubOwner,
    'githubRepo': githubRepo,
  };
}

class ShortcutStatus {
  const ShortcutStatus({this.deviceLock = true, this.appLock = true});

  final bool deviceLock;
  final bool appLock;

  factory ShortcutStatus.fromMap(Map<Object?, Object?> map) {
    return ShortcutStatus(
      deviceLock: map['deviceLock'] as bool? ?? true,
      appLock: map['appLock'] as bool? ?? true,
    );
  }

  ShortcutStatus copyWith({bool? deviceLock, bool? appLock}) {
    return ShortcutStatus(
      deviceLock: deviceLock ?? this.deviceLock,
      appLock: appLock ?? this.appLock,
    );
  }
}

class PermissionStatus {
  const PermissionStatus({
    this.overlay = false,
    this.notifications = false,
    this.installPackages = false,
    this.batteryIgnored = false,
    this.accessibility = false,
    this.notificationListener = false,
    this.biometricAvailable = false,
    this.serviceRunning = false,
  });

  final bool overlay;
  final bool notifications;
  final bool installPackages;
  final bool batteryIgnored;
  final bool accessibility;
  final bool notificationListener;
  final bool biometricAvailable;
  final bool serviceRunning;

  factory PermissionStatus.fromMap(Map<Object?, Object?> map) {
    return PermissionStatus(
      overlay: map['overlay'] as bool? ?? false,
      notifications: map['notifications'] as bool? ?? false,
      installPackages: map['installPackages'] as bool? ?? false,
      batteryIgnored: map['batteryIgnored'] as bool? ?? false,
      accessibility: map['accessibility'] as bool? ?? false,
      notificationListener: map['notificationListener'] as bool? ?? false,
      biometricAvailable: map['biometricAvailable'] as bool? ?? false,
      serviceRunning: map['serviceRunning'] as bool? ?? false,
    );
  }
}

class UpdateInfo {
  const UpdateInfo({
    required this.available,
    required this.currentVersion,
    required this.currentCode,
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.htmlUrl,
    required this.assetName,
    required this.assetSize,
    this.error,
  });

  final bool available;
  final String currentVersion;
  final int currentCode;
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String htmlUrl;
  final String assetName;
  final int assetSize;
  final String? error;

  factory UpdateInfo.fromMap(Map<Object?, Object?> map) {
    return UpdateInfo(
      available: map['available'] as bool? ?? false,
      currentVersion: map['currentVersion'] as String? ?? '1.3.0',
      currentCode: (map['currentCode'] as num?)?.toInt() ?? 6,
      latestVersion: map['latestVersion'] as String? ?? '1.3.0',
      releaseNotes: map['releaseNotes'] as String? ?? '',
      downloadUrl: map['downloadUrl'] as String? ?? '',
      htmlUrl: map['htmlUrl'] as String? ?? '',
      assetName: map['assetName'] as String? ?? '',
      assetSize: (map['assetSize'] as num?)?.toInt() ?? 0,
      error: map['error'] as String?,
    );
  }
}
