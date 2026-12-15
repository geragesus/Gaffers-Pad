/// Карточки для нейросетей и съёмочной группы (Фаза B аниматика, §3):
/// персонажи, локации, реквизит. Референс-картинки хранятся относительными
/// путями рядом с файлом проекта (папка cards/), описания для нейросети —
/// свободный текст. Формат аддитивен: старые файлы без карт грузятся с пустыми списками.
library;

import 'package:flutter/foundation.dart';

List<String> _asStringList(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

List<String> _stringListField(List<String> value) => value;

/// Карточка персонажа: внешность, характер, речь, референсы, описание для нейросети.
@immutable
class CharacterCard {
  final String id;
  final String? characterRecordId;
  final String name;
  final String age;
  final String gender;
  final String build;
  final String face;
  final String hair;
  final Map<String, String> clothingByScene;
  final String characterNotes;
  final String speechManner;
  final String nnDescription;
  final List<String> referenceImages;
  final String notes;

  const CharacterCard({
    required this.id,
    this.characterRecordId,
    this.name = '',
    this.age = '',
    this.gender = '',
    this.build = '',
    this.face = '',
    this.hair = '',
    this.clothingByScene = const {},
    this.characterNotes = '',
    this.speechManner = '',
    this.nnDescription = '',
    this.referenceImages = const [],
    this.notes = '',
  });

  CharacterCard copyWith({
    String? characterRecordId,
    bool clearRecordId = false,
    String? name,
    String? age,
    String? gender,
    String? build,
    String? face,
    String? hair,
    Map<String, String>? clothingByScene,
    String? characterNotes,
    String? speechManner,
    String? nnDescription,
    List<String>? referenceImages,
    String? notes,
  }) =>
      CharacterCard(
        id: id,
        characterRecordId:
            clearRecordId ? null : characterRecordId ?? this.characterRecordId,
        name: name ?? this.name,
        age: age ?? this.age,
        gender: gender ?? this.gender,
        build: build ?? this.build,
        face: face ?? this.face,
        hair: hair ?? this.hair,
        clothingByScene: clothingByScene ?? this.clothingByScene,
        characterNotes: characterNotes ?? this.characterNotes,
        speechManner: speechManner ?? this.speechManner,
        nnDescription: nnDescription ?? this.nnDescription,
        referenceImages: referenceImages ?? this.referenceImages,
        notes: notes ?? this.notes,
      );

  factory CharacterCard.fromJson(Map<String, dynamic> json) {
    final clothing = <String, String>{};
    final rawClothing = json['clothingByScene'];
    if (rawClothing is Map) {
      rawClothing.forEach((k, v) {
        if (v is String) clothing[k.toString()] = v;
      });
    }
    return CharacterCard(
      id: json['id']?.toString() ?? '',
      characterRecordId: json['characterRecordId']?.toString(),
      name: json['name']?.toString() ?? '',
      age: json['age']?.toString() ?? '',
      gender: json['gender']?.toString() ?? '',
      build: json['build']?.toString() ?? '',
      face: json['face']?.toString() ?? '',
      hair: json['hair']?.toString() ?? '',
      clothingByScene: clothing,
      characterNotes: json['characterNotes']?.toString() ?? '',
      speechManner: json['speechManner']?.toString() ?? '',
      nnDescription: json['nnDescription']?.toString() ?? '',
      referenceImages: _asStringList(json['referenceImages']),
      notes: json['notes']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (characterRecordId != null)
          'characterRecordId': characterRecordId,
        'name': name,
        'age': age,
        'gender': gender,
        'build': build,
        'face': face,
        'hair': hair,
        'clothingByScene': clothingByScene,
        'characterNotes': characterNotes,
        'speechManner': speechManner,
        'nnDescription': nnDescription,
        'referenceImages': _stringListField(referenceImages),
        'notes': notes,
      };

  @override
  bool operator ==(Object other) =>
      other is CharacterCard && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Карточка локации: среда, световое настроение, референсы, связь со сценами сценария.
@immutable
class LocationCard {
  final String id;
  final String name;
  final String interiorExterior;
  final String timeOfDay;
  final String weather;
  final String stylePalette;
  final String lightingMood;
  final String description;
  final List<String> referenceImages;
  final List<String> scriptSceneIds;

  const LocationCard({
    required this.id,
    this.name = '',
    this.interiorExterior = '',
    this.timeOfDay = '',
    this.weather = '',
    this.stylePalette = '',
    this.lightingMood = '',
    this.description = '',
    this.referenceImages = const [],
    this.scriptSceneIds = const [],
  });

  LocationCard copyWith({
    String? name,
    String? interiorExterior,
    String? timeOfDay,
    String? weather,
    String? stylePalette,
    String? lightingMood,
    String? description,
    List<String>? referenceImages,
    List<String>? scriptSceneIds,
  }) =>
      LocationCard(
        id: id,
        name: name ?? this.name,
        interiorExterior: interiorExterior ?? this.interiorExterior,
        timeOfDay: timeOfDay ?? this.timeOfDay,
        weather: weather ?? this.weather,
        stylePalette: stylePalette ?? this.stylePalette,
        lightingMood: lightingMood ?? this.lightingMood,
        description: description ?? this.description,
        referenceImages: referenceImages ?? this.referenceImages,
        scriptSceneIds: scriptSceneIds ?? this.scriptSceneIds,
      );

  factory LocationCard.fromJson(Map<String, dynamic> json) => LocationCard(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        interiorExterior: json['interiorExterior']?.toString() ?? '',
        timeOfDay: json['timeOfDay']?.toString() ?? '',
        weather: json['weather']?.toString() ?? '',
        stylePalette: json['stylePalette']?.toString() ?? '',
        lightingMood: json['lightingMood']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        referenceImages: _asStringList(json['referenceImages']),
        scriptSceneIds: _asStringList(json['scriptSceneIds']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'interiorExterior': interiorExterior,
        'timeOfDay': timeOfDay,
        'weather': weather,
        'stylePalette': stylePalette,
        'lightingMood': lightingMood,
        'description': description,
        'referenceImages': _stringListField(referenceImages),
        'scriptSceneIds': _stringListField(scriptSceneIds),
      };

  @override
  bool operator ==(Object other) =>
      other is LocationCard && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Карточка реквизита: название, описание, картинка.
@immutable
class PropCard {
  final String id;
  final String name;
  final String description;
  final String? referenceImage;

  const PropCard({
    required this.id,
    this.name = '',
    this.description = '',
    this.referenceImage,
  });

  PropCard copyWith({
    String? name,
    String? description,
    String? referenceImage,
    bool clearReferenceImage = false,
  }) =>
      PropCard(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        referenceImage: clearReferenceImage
            ? null
            : referenceImage ?? this.referenceImage,
      );

  factory PropCard.fromJson(Map<String, dynamic> json) => PropCard(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        referenceImage: json['referenceImage']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        if (referenceImage != null) 'referenceImage': referenceImage,
      };

  @override
  bool operator ==(Object other) => other is PropCard && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
