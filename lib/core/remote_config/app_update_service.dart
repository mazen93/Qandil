import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Whether an app update is required, optional, or not needed.
enum UpdateRequirement {
  none,
  optional,
  forced,
}

/// Result of evaluating Firebase Remote Config update parameters against
/// the installed app version.
class AppUpdateStatus {
  const AppUpdateStatus({
    required this.requirement,
    required this.currentVersion,
    required this.targetVersion,
    required this.messageEn,
    required this.messageAr,
    required this.storeUrl,
  });

  static const AppUpdateStatus upToDate = AppUpdateStatus(
    requirement: UpdateRequirement.none,
    currentVersion: '',
    targetVersion: '',
    messageEn: '',
    messageAr: '',
    storeUrl: '',
  );

  final UpdateRequirement requirement;
  final String currentVersion;
  final String targetVersion;
  final String messageEn;
  final String messageAr;
  final String storeUrl;

  bool get needsPrompt => requirement != UpdateRequirement.none;
  bool get isForced => requirement == UpdateRequirement.forced;
}

/// Abstract gateway over Firebase Remote Config so [AppUpdateService] is
/// 100% unit-testable without native platform channels.
abstract interface class RemoteConfigGateway {
  Future<void> initializeAndFetch();
  String getString(String key);
  bool getBool(String key);
}

/// Production implementation backed by [FirebaseRemoteConfig].
class FirebaseRemoteConfigGateway implements RemoteConfigGateway {
  static const String defaultAndroidStoreUrl =
      'https://play.google.com/store/apps/details?id=com.mmazin.qandil';
  static const String defaultIosStoreUrl =
      'https://apps.apple.com/app/qandil/id0000000000';

  static const Map<String, Object> defaultValues = {
    'min_required_version': '1.0.0',
    'latest_version': '1.0.2',
    'force_update_enabled': false,
    'update_message_en': '',
    'update_message_ar': '',
    'android_store_url': defaultAndroidStoreUrl,
    'ios_store_url': defaultIosStoreUrl,
  };

  @override
  Future<void> initializeAndFetch() async {
    if (Firebase.apps.isEmpty) return;
    final remoteConfig = FirebaseRemoteConfig.instance;
    await remoteConfig.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval:
            kDebugMode ? Duration.zero : const Duration(hours: 1),
      ),
    );
    await remoteConfig.setDefaults(defaultValues);
    await remoteConfig.fetchAndActivate();
  }

  @override
  String getString(String key) {
    if (Firebase.apps.isEmpty) {
      return defaultValues[key]?.toString() ?? '';
    }
    return FirebaseRemoteConfig.instance.getString(key);
  }

  @override
  bool getBool(String key) {
    if (Firebase.apps.isEmpty) {
      return (defaultValues[key] as bool?) ?? false;
    }
    return FirebaseRemoteConfig.instance.getBool(key);
  }
}

/// Compares two semantic version strings (e.g. `1.0.2` vs `1.0.10`, stripping
/// any `+build` or `-prerelease` suffix).
///
/// Returns `-1` if [a] < [b], `0` if equal, `1` if [a] > [b].
int compareSemanticVersions(String a, String b) {
  List<int> parse(String raw) {
    final cleaned = raw.trim().split(RegExp(r'[+-]')).first;
    if (cleaned.isEmpty) return const [0, 0, 0];
    final parts = cleaned.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i].trim()) ?? 0) : 0,
      growable: false,
    );
  }

  final va = parse(a);
  final vb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (va[i] < vb[i]) return -1;
    if (va[i] > vb[i]) return 1;
  }
  return 0;
}

/// Checks Firebase Remote Config for mandatory or optional app updates and
/// resolves the platform store URL (Google Play / App Store).
class AppUpdateService {
  AppUpdateService({
    RemoteConfigGateway? gateway,
    Future<String> Function()? versionProvider,
    bool? isIosOverride,
  })  : _gateway = gateway ?? FirebaseRemoteConfigGateway(),
        _versionProvider = versionProvider ?? _defaultVersionProvider,
        _isIosOverride = isIosOverride;

  final RemoteConfigGateway _gateway;
  final Future<String> Function() _versionProvider;
  final bool? _isIosOverride;

  static Future<String> _defaultVersionProvider() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  bool get _isIos {
    final override = _isIosOverride;
    if (override != null) return override;
    try {
      return !kIsWeb && Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  /// Fetches Remote Config and returns an [AppUpdateStatus] describing whether
  /// the user should be prompted to update. Never throws.
  Future<AppUpdateStatus> checkForUpdate() async {
    try {
      await _gateway.initializeAndFetch();
      final currentVersion = await _versionProvider();
      final minRequired = _gateway.getString('min_required_version').trim();
      final latestVersion = _gateway.getString('latest_version').trim();
      final forceFlag = _gateway.getBool('force_update_enabled');
      final messageEn = _gateway.getString('update_message_en').trim();
      final messageAr = _gateway.getString('update_message_ar').trim();
      final storeUrl = (_isIos
              ? _gateway.getString('ios_store_url')
              : _gateway.getString('android_store_url'))
          .trim();

      final effectiveStoreUrl = storeUrl.isNotEmpty
          ? storeUrl
          : (_isIos
              ? FirebaseRemoteConfigGateway.defaultIosStoreUrl
              : FirebaseRemoteConfigGateway.defaultAndroidStoreUrl);

      final belowMin = minRequired.isNotEmpty &&
          compareSemanticVersions(currentVersion, minRequired) < 0;
      final belowLatest = latestVersion.isNotEmpty &&
          compareSemanticVersions(currentVersion, latestVersion) < 0;

      if (!belowMin && !belowLatest) {
        return AppUpdateStatus.upToDate;
      }

      final requirement = (belowMin || (forceFlag && belowLatest))
          ? UpdateRequirement.forced
          : UpdateRequirement.optional;

      final targetVersion = belowLatest ? latestVersion : minRequired;

      return AppUpdateStatus(
        requirement: requirement,
        currentVersion: currentVersion,
        targetVersion: targetVersion,
        messageEn: messageEn,
        messageAr: messageAr,
        storeUrl: effectiveStoreUrl,
      );
    } catch (_) {
      return AppUpdateStatus.upToDate;
    }
  }
}
