import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';

import '../../data/repositories/mosque_repository.dart';
import 'nearby_mosques_state.dart';

class NearbyMosquesCubit extends Cubit<NearbyMosquesState> {
  NearbyMosquesCubit({required MosqueRepository repository})
      : _repository = repository,
        super(const NearbyMosquesInitial());

  final MosqueRepository _repository;

  /// Checks location permission and service status before fetching.
  /// If [explicitLat] and [explicitLon] are supplied and valid (> 0), uses them directly.
  Future<void> fetchMosques({double? explicitLat, double? explicitLon}) async {
    // 1. Check if location services are enabled
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled && (explicitLat == null || explicitLat == 0)) {
      emit(const NearbyMosquesLocationDisabled());
      return;
    }

    // 2. Check permission
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        emit(const NearbyMosquesPermissionNeeded());
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      emit(const NearbyMosquesPermissionNeeded());
      return;
    }

    emit(const NearbyMosquesLoading());

    try {
      double lat;
      double lon;

      if (explicitLat != null &&
          explicitLon != null &&
          (explicitLat != 0 || explicitLon != 0)) {
        lat = explicitLat;
        lon = explicitLon;
      } else {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 10),
          ),
        );
        lat = pos.latitude;
        lon = pos.longitude;
      }

      final mosques = await _repository.fetchNearbyMosques(lat, lon);
      emit(NearbyMosquesLoaded(mosques));
    } on MosqueRepositoryException catch (e) {
      emit(NearbyMosquesError(e.message));
    } on Exception catch (e) {
      emit(NearbyMosquesError(e.toString()));
    }
  }

  /// Forces a fresh fetch (clears cache first) — used for pull-to-refresh.
  Future<void> refresh({double? explicitLat, double? explicitLon}) async {
    _repository.clearCache();
    await fetchMosques(explicitLat: explicitLat, explicitLon: explicitLon);
  }
}
