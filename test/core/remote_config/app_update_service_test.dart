import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qandil/core/analytics/analytics_service.dart';
import 'package:qandil/core/remote_config/app_update_service.dart';
import 'package:qandil/core/remote_config/force_update_dialog.dart';
import 'package:qandil/l10n/app_localizations.dart';

class _FakeRemoteConfigGateway implements RemoteConfigGateway {
  _FakeRemoteConfigGateway({
    this.strings = const {},
    this.bools = const {},
  });

  final Map<String, String> strings;
  final Map<String, bool> bools;

  @override
  Future<void> initializeAndFetch() async {}

  @override
  String getString(String key) => strings[key] ?? '';

  @override
  bool getBool(String key) => bools[key] ?? false;
}

void main() {
  group('compareSemanticVersions', () {
    test('compares major.minor.patch numerically including double digits', () {
      expect(compareSemanticVersions('1.0.2', '1.0.10'), -1);
      expect(compareSemanticVersions('1.0.10', '1.0.2'), 1);
      expect(compareSemanticVersions('1.0.2+3', '1.0.2'), 0);
      expect(compareSemanticVersions('2.0.0', '1.9.9'), 1);
    });
  });

  group('AppUpdateService', () {
    test('returns forced update when current version < min_required_version',
        () async {
      final service = AppUpdateService(
        gateway: _FakeRemoteConfigGateway(
          strings: {
            'min_required_version': '1.0.5',
            'latest_version': '1.1.0',
            'update_message_en': 'Please update now',
            'update_message_ar': 'يرجى التحديث الآن',
            'android_store_url':
                'https://play.google.com/store/apps/details?id=com.mmazin.qandil',
          },
          bools: {'force_update_enabled': false},
        ),
        versionProvider: () async => '1.0.2',
        isIosOverride: false,
      );

      final status = await service.checkForUpdate();
      expect(status.requirement, UpdateRequirement.forced);
      expect(status.isForced, isTrue);
      expect(status.needsPrompt, isTrue);
      expect(status.targetVersion, '1.1.0');
      expect(
        status.storeUrl,
        'https://play.google.com/store/apps/details?id=com.mmazin.qandil',
      );
    });

    test('returns optional update when >= min_required and < latest_version',
        () async {
      final service = AppUpdateService(
        gateway: _FakeRemoteConfigGateway(
          strings: {
            'min_required_version': '1.0.0',
            'latest_version': '1.0.4',
            'ios_store_url': 'https://apps.apple.com/app/id123456',
          },
          bools: {'force_update_enabled': false},
        ),
        versionProvider: () async => '1.0.2',
        isIosOverride: true,
      );

      final status = await service.checkForUpdate();
      expect(status.requirement, UpdateRequirement.optional);
      expect(status.isForced, isFalse);
      expect(status.needsPrompt, isTrue);
      expect(status.storeUrl, 'https://apps.apple.com/app/id123456');
    });

    test('returns forced update when force_update_enabled is true', () async {
      final service = AppUpdateService(
        gateway: _FakeRemoteConfigGateway(
          strings: {
            'min_required_version': '1.0.0',
            'latest_version': '1.0.3',
          },
          bools: {'force_update_enabled': true},
        ),
        versionProvider: () async => '1.0.2',
        isIosOverride: false,
      );

      final status = await service.checkForUpdate();
      expect(status.requirement, UpdateRequirement.forced);
      expect(status.isForced, isTrue);
    });

    test('returns upToDate when current version >= latest_version', () async {
      final service = AppUpdateService(
        gateway: _FakeRemoteConfigGateway(
          strings: {
            'min_required_version': '1.0.0',
            'latest_version': '1.0.2',
          },
        ),
        versionProvider: () async => '1.0.2',
        isIosOverride: false,
      );

      final status = await service.checkForUpdate();
      expect(status.requirement, UpdateRequirement.none);
      expect(status.needsPrompt, isFalse);
    });
  });

  group('ForceUpdateDialog', () {
    testWidgets('hides Later button when forced and shows it when optional',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: [Locale('ar'), Locale('en')],
          home: Scaffold(
            body: ForceUpdateDialog(
              status: AppUpdateStatus(
                requirement: UpdateRequirement.forced,
                currentVersion: '1.0.2',
                targetVersion: '1.0.5',
                messageEn: 'Critical update required.',
                messageAr: '',
                storeUrl:
                    'https://play.google.com/store/apps/details?id=com.mmazin.qandil',
              ),
              analytics: NoopAnalyticsService(),
            ),
          ),
        ),
      );

      expect(find.text('Update Required'), findsOneWidget);
      expect(find.text('Critical update required.'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: [Locale('ar'), Locale('en')],
          home: Scaffold(
            body: ForceUpdateDialog(
              status: AppUpdateStatus(
                requirement: UpdateRequirement.optional,
                currentVersion: '1.0.2',
                targetVersion: '1.0.4',
                messageEn: '',
                messageAr: '',
                storeUrl:
                    'https://play.google.com/store/apps/details?id=com.mmazin.qandil',
              ),
              analytics: NoopAnalyticsService(),
            ),
          ),
        ),
      );

      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });
  });
}
