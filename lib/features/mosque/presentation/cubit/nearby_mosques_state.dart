import '../../domain/entities/nearby_mosque.dart';

sealed class NearbyMosquesState {
  const NearbyMosquesState();
}

final class NearbyMosquesInitial extends NearbyMosquesState {
  const NearbyMosquesInitial();
}

final class NearbyMosquesLoading extends NearbyMosquesState {
  const NearbyMosquesLoading();
}

final class NearbyMosquesPermissionNeeded extends NearbyMosquesState {
  const NearbyMosquesPermissionNeeded();
}

final class NearbyMosquesLocationDisabled extends NearbyMosquesState {
  const NearbyMosquesLocationDisabled();
}

final class NearbyMosquesLoaded extends NearbyMosquesState {
  const NearbyMosquesLoaded(this.mosques);
  final List<NearbyMosque> mosques;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NearbyMosquesLoaded && other.mosques == mosques;

  @override
  int get hashCode => mosques.hashCode;
}

final class NearbyMosquesError extends NearbyMosquesState {
  const NearbyMosquesError(this.message);
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NearbyMosquesError && other.message == message;

  @override
  int get hashCode => message.hashCode;
}
