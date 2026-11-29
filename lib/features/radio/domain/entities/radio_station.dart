/// Category of a live Quran radio station.
enum RadioCategory {
  general,
  haramain,
  reciters,
}

/// Represents a live Quran radio stream station.
class RadioStation {
  const RadioStation({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.streamUrl,
    this.category = RadioCategory.reciters,
    this.isFavorite = false,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final String streamUrl;
  final RadioCategory category;
  final bool isFavorite;

  String localizedName(String languageCode) {
    if (languageCode == 'ar') {
      return nameAr.isNotEmpty ? nameAr : nameEn;
    }
    return nameEn.isNotEmpty ? nameEn : nameAr;
  }

  RadioStation copyWith({
    String? id,
    String? nameAr,
    String? nameEn,
    String? streamUrl,
    RadioCategory? category,
    bool? isFavorite,
  }) {
    return RadioStation(
      id: id ?? this.id,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      streamUrl: streamUrl ?? this.streamUrl,
      category: category ?? this.category,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RadioStation &&
            other.id == id &&
            other.nameAr == nameAr &&
            other.nameEn == nameEn &&
            other.streamUrl == streamUrl &&
            other.category == category &&
            other.isFavorite == isFavorite);
  }

  @override
  int get hashCode =>
      Object.hash(id, nameAr, nameEn, streamUrl, category, isFavorite);
}
