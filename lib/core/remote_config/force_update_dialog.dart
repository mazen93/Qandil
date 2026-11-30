import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../analytics/analytics_service.dart';
import 'app_update_service.dart';

/// Displays a localized forced or optional update dialog backed by Firebase
/// Remote Config and navigates the user to the App Store / Google Play.
class ForceUpdateDialog extends StatelessWidget {
  const ForceUpdateDialog({
    super.key,
    required this.status,
    required this.analytics,
  });

  final AppUpdateStatus status;
  final AnalyticsService analytics;

  /// Shows the dialog if [status.needsPrompt] is true.
  static Future<void> showIfNeeded(
    BuildContext context, {
    required AppUpdateStatus status,
    required AnalyticsService analytics,
  }) async {
    if (!status.needsPrompt || !context.mounted) return;

    await analytics.logEvent(
      'update_prompt_shown',
      parameters: {
        'is_forced': status.isForced.toString(),
        'current_version': status.currentVersion,
        'target_version': status.targetVersion,
      },
    );

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !status.isForced,
      builder: (_) => ForceUpdateDialog(
        status: status,
        analytics: analytics,
      ),
    );
  }

  Future<void> _openStore() async {
    await analytics.logEvent(
      'update_prompt_clicked',
      parameters: {
        'is_forced': status.isForced.toString(),
        'target_version': status.targetVersion,
      },
    );
    final uri = Uri.tryParse(status.storeUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    final remoteMessage = isAr ? status.messageAr : status.messageEn;
    final message = remoteMessage.isNotEmpty
        ? remoteMessage
        : (status.isForced
            ? l10n.updateRequiredDefaultMessage
            : l10n.updateAvailableDefaultMessage);

    final title =
        status.isForced ? l10n.updateRequiredTitle : l10n.updateAvailableTitle;

    return PopScope(
      canPop: !status.isForced,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.system_update_rounded,
            color: colorScheme.primary,
            size: 30,
          ),
        ),
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (status.targetVersion.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'v${status.currentVersion} → v${status.targetVersion}',
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          if (!status.isForced)
            TextButton(
              onPressed: () {
                analytics.logEvent(
                  'update_prompt_dismissed',
                  parameters: {'target_version': status.targetVersion},
                );
                Navigator.of(context).pop();
              },
              child: Text(l10n.updateLaterButton),
            ),
          FilledButton.icon(
            onPressed: () async {
              await _openStore();
              if (!status.isForced && context.mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: Text(l10n.updateNowButton),
          ),
        ],
      ),
    );
  }
}
