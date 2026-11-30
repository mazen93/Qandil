import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../config/app_config.dart';

/// Unified analytics interface dispatching events & screen views to both
/// Firebase Analytics and PostHog without leaking SDK details into features.
abstract interface class AnalyticsService {
  /// Initializes underlying analytics SDKs safely.
  Future<void> initialize();

  /// Logs a custom user-behavior event with optional key/value parameters.
  Future<void> logEvent(String name, {Map<String, Object>? parameters});

  /// Logs a screen/route transition.
  Future<void> logScreenView(String screenName);

  /// Sets a persistent user property (e.g. `language`, `theme_mode`).
  Future<void> setUserProperty(String name, String value);

  /// Navigation observers to attach to [GoRouter] for automatic screen tracking.
  List<NavigatorObserver> get navigatorObservers;
}

/// Production analytics implementation backed by Firebase Analytics + PostHog.
class AppAnalyticsService implements AnalyticsService {
  AppAnalyticsService({required AppConfig config}) : _config = config;

  final AppConfig _config;
  bool _firebaseReady = false;
  bool _posthogReady = false;

  @override
  Future<void> initialize() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
        _firebaseReady = true;
      }
    } catch (_) {
      _firebaseReady = false;
    }

    if (_config.posthogApiKey.isNotEmpty) {
      try {
        final phConfig = PostHogConfig(_config.posthogApiKey)
          ..host = _config.posthogHost
          ..captureApplicationLifecycleEvents = true
          ..debug = _config.enableLogging;
        await Posthog().setup(phConfig);
        _posthogReady = true;
      } catch (_) {
        _posthogReady = false;
      }
    }

    await logEvent(
      'app_opened',
      parameters: {'environment': _config.environment.name},
    );
  }

  @override
  Future<void> logEvent(String name, {Map<String, Object>? parameters}) async {
    if (_firebaseReady) {
      try {
        await FirebaseAnalytics.instance.logEvent(
          name: name,
          parameters: parameters,
        );
      } catch (_) {}
    }

    if (_posthogReady) {
      try {
        await Posthog().capture(
          eventName: name,
          properties: parameters,
        );
      } catch (_) {}
    }
  }

  @override
  Future<void> logScreenView(String screenName) async {
    if (_firebaseReady) {
      try {
        await FirebaseAnalytics.instance.logScreenView(screenName: screenName);
      } catch (_) {}
    }

    if (_posthogReady) {
      try {
        await Posthog().screen(screenName: screenName);
      } catch (_) {}
    }
  }

  @override
  Future<void> setUserProperty(String name, String value) async {
    if (_firebaseReady) {
      try {
        await FirebaseAnalytics.instance.setUserProperty(
          name: name,
          value: value,
        );
      } catch (_) {}
    }

    if (_posthogReady) {
      try {
        await Posthog().register(name, value);
      } catch (_) {}
    }
  }

  @override
  List<NavigatorObserver> get navigatorObservers {
    final observers = <NavigatorObserver>[];
    if (_firebaseReady) {
      try {
        observers.add(
          FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance),
        );
      } catch (_) {}
    }
    if (_posthogReady) {
      try {
        observers.add(PosthogObserver());
      } catch (_) {}
    }
    return observers;
  }
}

/// Safe no-op analytics service for headless tests and offline environments.
class NoopAnalyticsService implements AnalyticsService {
  const NoopAnalyticsService();

  @override
  Future<void> initialize() async {}

  @override
  Future<void> logEvent(String name, {Map<String, Object>? parameters}) async {}

  @override
  Future<void> logScreenView(String screenName) async {}

  @override
  Future<void> setUserProperty(String name, String value) async {}

  @override
  List<NavigatorObserver> get navigatorObservers => const [];
}
