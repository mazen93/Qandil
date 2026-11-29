import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di/register_dependencies.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/entities/radio_station.dart';
import '../cubit/radio_cubit.dart';
import '../cubit/radio_state.dart';

/// Live Quran Radio screen with curated + MP3Quran stations, favorites,
/// search/category filters, background playback, and sleep timer.
class RadioPage extends StatefulWidget {
  const RadioPage({super.key});

  @override
  State<RadioPage> createState() => _RadioPageState();
}

class _RadioPageState extends State<RadioPage> {
  late final RadioCubit _cubit;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cubit = getIt<RadioCubit>();
    if (_cubit.state.stations.isEmpty) {
      _cubit.loadStations();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;

    return BlocProvider<RadioCubit>.value(
      value: _cubit,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.quranRadioTitle),
        ),
        body: BlocBuilder<RadioCubit, RadioState>(
          builder: (context, state) {
            final filtered = state.filteredStations;

            return Column(
              children: [
                if (state.errorMessage != null)
                  MaterialBanner(
                    content: Text(l10n.quranRadioStreamError),
                    leading: Icon(
                      Icons.wifi_off_rounded,
                      color: theme.colorScheme.error,
                    ),
                    actions: [
                      TextButton(
                        onPressed: _cubit.clearError,
                        child: Text(MaterialLocalizations.of(context).okButtonLabel),
                      ),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
                  child: _NowPlayingCard(
                    state: state,
                    languageCode: lang,
                    onTogglePlayPause: () => _cubit.togglePlayPause(
                      albumLabel: l10n.quranRadioTitle,
                    ),
                    onStop: _cubit.stop,
                    onOpenSleepTimer: () => _showSleepTimerSheet(context, state),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
                  child: TextField(
                    controller: _searchController,
                    onChanged: _cubit.setSearchQuery,
                    decoration: InputDecoration(
                      hintText: l10n.quranRadioSearchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: state.searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _searchController.clear();
                                _cubit.setSearchQuery('');
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                    children: [
                      for (final filter in RadioFilter.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text(_filterLabel(l10n, filter)),
                            selected: state.selectedFilter == filter,
                            onSelected: (_) => _cubit.setFilter(filter),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: state.isLoading && state.stations.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  l10n.quranRadioNoResults,
                                  style: theme.textTheme.bodyLarge,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _cubit.loadStations,
                              child: ListView.separated(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  16,
                                  4,
                                  16,
                                  24,
                                ),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final station = filtered[index];
                                  final isSelected =
                                      state.activeStation?.id == station.id;
                                  return _StationTile(
                                    station: station,
                                    languageCode: lang,
                                    isSelected: isSelected,
                                    isPlaying: isSelected && state.isPlaying,
                                    isBuffering: isSelected && state.isBuffering,
                                    categoryLabel: _categoryLabel(
                                      l10n,
                                      station.category,
                                    ),
                                    onTap: () => _cubit.playStation(
                                      station,
                                      albumLabel: l10n.quranRadioTitle,
                                    ),
                                    onToggleFavorite: () =>
                                        _cubit.toggleFavorite(station.id),
                                  );
                                },
                              ),
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _filterLabel(AppLocalizations l10n, RadioFilter filter) {
    return switch (filter) {
      RadioFilter.all => l10n.quranRadioFilterAll,
      RadioFilter.favorites => l10n.quranRadioFilterFavorites,
      RadioFilter.haramain => l10n.quranRadioFilterHaramain,
      RadioFilter.general => l10n.quranRadioFilterGeneral,
      RadioFilter.reciters => l10n.quranRadioFilterReciters,
    };
  }

  String _categoryLabel(AppLocalizations l10n, RadioCategory category) {
    return switch (category) {
      RadioCategory.haramain => l10n.quranRadioFilterHaramain,
      RadioCategory.general => l10n.quranRadioFilterGeneral,
      RadioCategory.reciters => l10n.quranRadioFilterReciters,
    };
  }

  Future<void> _showSleepTimerSheet(
    BuildContext context,
    RadioState state,
  ) async {
    final l10n = AppLocalizations.of(context);
    const presets = [15, 30, 45, 60];

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: Text(l10n.quranRadioSleepTimer),
              ),
              for (final minutes in presets)
                ListTile(
                  title: Text(l10n.quranRadioSleepMinutes(minutes)),
                  trailing: state.sleepTimerRemaining != null &&
                          (state.sleepTimerRemaining!.inMinutes - minutes).abs() <= 1
                      ? const Icon(Icons.check_rounded, color: AppColors.lantern)
                      : null,
                  onTap: () {
                    _cubit.setSleepTimer(Duration(minutes: minutes));
                    Navigator.pop(sheetContext);
                  },
                ),
              if (state.sleepTimerRemaining != null)
                ListTile(
                  leading: const Icon(Icons.timer_off_outlined),
                  title: Text(l10n.quranRadioSleepTimerOff),
                  onTap: () {
                    _cubit.setSleepTimer(null);
                    Navigator.pop(sheetContext);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({
    required this.state,
    required this.languageCode,
    required this.onTogglePlayPause,
    required this.onStop,
    required this.onOpenSleepTimer,
  });

  final RadioState state;
  final String languageCode;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onStop;
  final VoidCallback onOpenSleepTimer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final active = state.activeStation;
    final remaining = state.sleepTimerRemaining;

    return Card(
      color: AppColors.night,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: AppColors.lantern.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.lantern.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.radio_rounded,
                    color: AppColors.lantern,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active?.localizedName(languageCode) ??
                            l10n.quranRadioTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        active == null
                            ? l10n.quranRadioTapToPlay
                            : state.isBuffering
                                ? l10n.quranRadioBuffering
                                : l10n.quranRadioLiveBadge,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: state.isPlaying
                              ? AppColors.lantern
                              : Colors.white70,
                          fontWeight: state.isPlaying
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                if (state.isPlaying)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.lantern,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      l10n.quranRadioLiveBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.night,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: state.stations.isEmpty ? null : onTogglePlayPause,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.lantern,
                    foregroundColor: AppColors.night,
                  ),
                  icon: state.isBuffering
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.night,
                          ),
                        )
                      : Icon(
                          state.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                  label: Text(
                    state.isPlaying ? l10n.quranRadioPause : l10n.quranRadioPlay,
                  ),
                ),
                if (active != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: onStop,
                    tooltip: l10n.quranRadioStop,
                    icon: const Icon(
                      Icons.stop_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: onOpenSleepTimer,
                  icon: Icon(
                    remaining != null
                        ? Icons.bedtime_rounded
                        : Icons.bedtime_outlined,
                    color: remaining != null
                        ? AppColors.lantern
                        : Colors.white70,
                    size: 18,
                  ),
                  label: Text(
                    remaining != null
                        ? _formatRemaining(remaining)
                        : l10n.quranRadioSleepTimer,
                    style: TextStyle(
                      color: remaining != null
                          ? AppColors.lantern
                          : Colors.white70,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatRemaining(Duration d) {
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

class _StationTile extends StatelessWidget {
  const _StationTile({
    required this.station,
    required this.languageCode,
    required this.isSelected,
    required this.isPlaying,
    required this.isBuffering,
    required this.categoryLabel,
    required this.onTap,
    required this.onToggleFavorite,
  });

  final RadioStation station;
  final String languageCode;
  final bool isSelected;
  final bool isPlaying;
  final bool isBuffering;
  final String categoryLabel;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      elevation: isSelected ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? AppColors.lantern
              : theme.dividerColor.withValues(alpha: 0.25),
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        leading: CircleAvatar(
          backgroundColor: isSelected
              ? AppColors.lantern.withValues(alpha: 0.2)
              : theme.colorScheme.surfaceContainerHighest,
          child: isBuffering
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  isPlaying ? Icons.graphic_eq_rounded : Icons.radio_rounded,
                  color: isSelected
                      ? AppColors.lantern
                      : theme.colorScheme.onSurfaceVariant,
                ),
        ),
        title: Text(
          station.localizedName(languageCode),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        subtitle: Text(
          categoryLabel,
          style: theme.textTheme.bodySmall,
        ),
        trailing: IconButton(
          onPressed: onToggleFavorite,
          icon: Icon(
            station.isFavorite
                ? Icons.star_rounded
                : Icons.star_outline_rounded,
            color: station.isFavorite
                ? AppColors.lantern
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
