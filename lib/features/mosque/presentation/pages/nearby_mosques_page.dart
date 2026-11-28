import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/entities/nearby_mosque.dart';
import '../cubit/nearby_mosques_cubit.dart';
import '../cubit/nearby_mosques_state.dart';

/// Tab view that shows nearby mosques fetched from OpenStreetMap.
///
/// Handles location permissions, GPS disabled state, offline states,
/// and directions launch with clear feedback and retry mechanisms.
class NearbyMosquesPage extends StatefulWidget {
  const NearbyMosquesPage({
    super.key,
    required this.lat,
    required this.lon,
  });

  final double lat;
  final double lon;

  @override
  State<NearbyMosquesPage> createState() => _NearbyMosquesPageState();
}

class _NearbyMosquesPageState extends State<NearbyMosquesPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late final NearbyMosquesCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = context.read<NearbyMosquesCubit>();
  }

  void _load() {
    _cubit.fetchMosques(
      explicitLat: widget.lat > 0 ? widget.lat : null,
      explicitLon: widget.lon > 0 ? widget.lon : null,
    );
  }

  void _refresh() {
    _cubit.refresh(
      explicitLat: widget.lat > 0 ? widget.lat : null,
      explicitLon: widget.lon > 0 ? widget.lon : null,
    );
  }

  Future<void> _openDirections(NearbyMosque mosque, String lang) async {
    final name = Uri.encodeComponent(mosque.localizedName(lang));

    final geoUri = Uri.parse(
      'geo:${mosque.lat},${mosque.lon}?q=${mosque.lat},${mosque.lon}($name)',
    );
    final appleUri = Uri.parse(
      'https://maps.apple.com/?ll=${mosque.lat},${mosque.lon}&q=$name',
    );
    final webMapsUri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${mosque.lat},${mosque.lon}',
    );

    if (await canLaunchUrl(geoUri)) {
      await launchUrl(geoUri);
    } else if (await canLaunchUrl(appleUri)) {
      await launchUrl(appleUri, mode: LaunchMode.externalApplication);
    } else if (await canLaunchUrl(webMapsUri)) {
      await launchUrl(webMapsUri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);

    return BlocBuilder<NearbyMosquesCubit, NearbyMosquesState>(
      builder: (context, state) {
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: CustomScrollView(
            slivers: [
              // ── Privacy Notice ───────────────────────────────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
                  child: Card(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: AppColors.lantern,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l10n.nearbyMosquesPrivacyNotice,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // ── State-driven content ─────────────────────────────────────
              switch (state) {
                NearbyMosquesInitial() => SliverFillRemaining(
                    child: _CenteredAction(
                      icon: Icons.search_rounded,
                      label: l10n.nearbyMosquesSearch,
                      onTap: _load,
                    ),
                  ),
                NearbyMosquesLoading() => SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(l10n.nearbyMosquesLoading),
                        ],
                      ),
                    ),
                  ),
                NearbyMosquesPermissionNeeded() => SliverFillRemaining(
                    child: _CenteredAction(
                      icon: Icons.location_off_rounded,
                      label: l10n.nearbyMosquesGrantPermission,
                      subtitle: l10n.nearbyMosquesPermissionRequired,
                      onTap: () async {
                        final perm = await Geolocator.requestPermission();
                        if (perm == LocationPermission.deniedForever) {
                          await Geolocator.openAppSettings();
                        } else if (perm == LocationPermission.whileInUse ||
                            perm == LocationPermission.always) {
                          _load();
                        }
                      },
                    ),
                  ),
                NearbyMosquesLocationDisabled() => SliverFillRemaining(
                    child: _CenteredAction(
                      icon: Icons.location_disabled_rounded,
                      label: l10n.nearbyMosquesOpenLocationSettings,
                      subtitle: l10n.nearbyMosquesLocationDisabled,
                      onTap: () async {
                        await Geolocator.openLocationSettings();
                      },
                    ),
                  ),
                NearbyMosquesError(:final message) => SliverFillRemaining(
                    child: _CenteredAction(
                      icon: Icons.wifi_off_rounded,
                      label: l10n.nearbyMosquesErrorRetry,
                      subtitle: message,
                      onTap: _refresh,
                    ),
                  ),
                NearbyMosquesLoaded(:final mosques) when mosques.isEmpty =>
                  SliverFillRemaining(
                    child: _CenteredAction(
                      icon: Icons.mosque_outlined,
                      label: l10n.nearbyMosquesErrorRetry,
                      subtitle: l10n.nearbyMosquesNoResults,
                      onTap: _refresh,
                    ),
                  ),
                NearbyMosquesLoaded(:final mosques) => SliverList.builder(
                    itemCount: mosques.length,
                    itemBuilder: (context, index) => _MosqueTile(
                      mosque: mosques[index],
                      lang: lang,
                      l10n: l10n,
                      onDirections: () =>
                          _openDirections(mosques[index], lang),
                    ),
                  ),
              },

              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}

// ────────────────────────────────────────────────────────────────────────────
// Private widgets
// ────────────────────────────────────────────────────────────────────────────

class _CenteredAction extends StatelessWidget {
  const _CenteredAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.lantern),
            const SizedBox(height: 16),
            if (subtitle != null) ...[
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
            ],
            FilledButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

class _MosqueTile extends StatelessWidget {
  const _MosqueTile({
    required this.mosque,
    required this.lang,
    required this.l10n,
    required this.onDirections,
  });

  final NearbyMosque mosque;
  final String lang;
  final AppLocalizations l10n;
  final VoidCallback onDirections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
      child: ListTile(
        contentPadding:
            const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.lantern.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.mosque_outlined,
            color: AppColors.lantern,
            size: 24,
          ),
        ),
        title: Text(
          mosque.localizedName(lang),
          style: theme.textTheme.titleMedium,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Row(
          children: [
            const Icon(Icons.straighten_rounded, size: 14),
            const SizedBox(width: 4),
            Text(
              mosque.formattedDistance(lang),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        trailing: TextButton.icon(
          onPressed: onDirections,
          icon: const Icon(Icons.directions_rounded, size: 18),
          label: Text(l10n.nearbyMosquesDirections),
        ),
      ),
    );
  }
}
