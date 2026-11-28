import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/repositories/mosque_repository.dart';
import 'nearby_mosques_state.dart';

class NearbyMosquesCubit extends Cubit<NearbyMosquesState> {
  NearbyMosquesCubit({required MosqueRepository repository})
      : _repository = repository,
        super(const NearbyMosquesInitial());

  final MosqueRepository _repository;

  /// Fetches mosques near [lat], [lon].
  /// Uses the repository's built-in cache so tab switches are instant.
  Future<void> fetchMosques(double lat, double lon) async {
    emit(const NearbyMosquesLoading());
    try {
      final mosques = await _repository.fetchNearbyMosques(lat, lon);
      emit(NearbyMosquesLoaded(mosques));
    } on MosqueRepositoryException catch (e) {
      emit(NearbyMosquesError(e.message));
    } on Exception catch (e) {
      emit(NearbyMosquesError(e.toString()));
    }
  }

  /// Forces a fresh fetch (clears cache first) — used for pull-to-refresh.
  Future<void> refresh(double lat, double lon) async {
    _repository.clearCache();
    await fetchMosques(lat, lon);
  }
}
