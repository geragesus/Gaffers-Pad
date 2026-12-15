/// Генератор промптов для видеонейросетей (Фаза D аниматика, §5):
/// шаблонная (без ИИ) сборка промпта кадра из данных проекта —
/// сцена/локация, персонажи и карточки, действия и маршруты, реплики
/// дословно, камера и её движение по траектории, свет, референсы с нумерацией
/// по синтаксису профиля. Лимиты профилей сверены с документацией BytePlus
/// ModelArk (дек. 2026): Seedance 2.0 — до 9 изображений, 3 видео (суммарно
/// ≤15 с), 3 аудио, ≤12 файлов, длительность 4–15 с, промпт ≤4000 симв.
/// (Replicate); Seedance 2.5 — до 30 изображений, 10 видео (суммарно ≤30 с),
/// длительность 4–30 с. Синтаксис ссылок 2.0 — @Image1/@Video1/@Audio1.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../models/project/cards.dart';
import '../models/project/shot.dart';
import '../models/scene_objects/actor_path.dart';
import '../models/scene_state.dart';
import '../services/camera_path.dart';
import 'shot_controller.dart';

/// Профиль провайдера видеогенерации: лимиты и синтаксис ссылок.
class PromptProfile {
  final String id;
  final String name;
  final String sourceNote;
  final int maxImages;
  final int maxVideos;
  final int maxAudios;
  final int maxFiles;
  final int maxDurationSec;
  final int maxPromptChars;
  final String imagePrefix;
  final String videoPrefix;
  final String audioPrefix;
  final String templateEn;
  final String templateRu;

  const PromptProfile({
    required this.id,
    required this.name,
    required this.sourceNote,
    required this.maxImages,
    required this.maxVideos,
    required this.maxAudios,
    required this.maxFiles,
    required this.maxDurationSec,
    required this.maxPromptChars,
    required this.imagePrefix,
    required this.videoPrefix,
    required this.audioPrefix,
    required this.templateEn,
    required this.templateRu,
  });

  String refToken(String kind, int index) => switch (kind) {
        'video' => '$videoPrefix$index',
        'audio' => '$audioPrefix$index',
        _ => '$imagePrefix$index',
      };
}

const _templateEn = '''Scene: {{scene}}
Characters: {{characters}}
Action: {{actions}}
Dialogue: {{dialogue}}
Camera: {{camera}}
Lighting: {{lighting}}
{{refs}}
Style: {{style}}
Avoid: {{negatives}}
Duration: {{duration}} seconds''';

const _templateRu = '''Сцена: {{scene}}
Персонажи: {{characters}}
Действие: {{actions}}
Реплики: {{dialogue}}
Камера: {{camera}}
Свет: {{lighting}}
{{refs}}
Стиль: {{style}}
Не должно быть: {{negatives}}
Длительность: {{duration}} с''';

/// Пресеты профилей (лимиты — см. документацию в шапке файла).
const List<PromptProfile> promptProfiles = [
  PromptProfile(
    id: 'seedance-2.0',
    name: 'Seedance 2.0',
    sourceNote: 'BytePlus ModelArk (дек. 2026): 9 изображений, 3 видео '
        '(суммарно ≤15 с), 3 аудио, ≤12 файлов, длительность 4–15 с; '
        'промпт ≤4000 симв. (Replicate).',
    maxImages: 9,
    maxVideos: 3,
    maxAudios: 3,
    maxFiles: 12,
    maxDurationSec: 15,
    maxPromptChars: 4000,
    imagePrefix: '@Image',
    videoPrefix: '@Video',
    audioPrefix: '@Audio',
    templateEn: _templateEn,
    templateRu: _templateRu,
  ),
  PromptProfile(
    id: 'seedance-2.5',
    name: 'Seedance 2.5',
    sourceNote: 'BytePlus ModelArk (дек. 2026): 30 изображений, 10 видео '
        '(суммарно ≤30 с), длительность 4–30 с. Лимит аудио не уточнён — '
        'консервативно 3.',
    maxImages: 30,
    maxVideos: 10,
    maxAudios: 3,
    maxFiles: 43,
    maxDurationSec: 30,
    maxPromptChars: 4000,
    imagePrefix: '@Image',
    videoPrefix: '@Video',
    audioPrefix: '@Audio',
    templateEn: _templateEn,
    templateRu: _templateRu,
  ),
  PromptProfile(
    id: 'universal',
    name: 'Универсальный (текст)',
    sourceNote: 'Без жёстких лимитов провайдера; синтаксис «Image 1».',
    maxImages: 0,
    maxVideos: 0,
    maxAudios: 0,
    maxFiles: 0,
    maxDurationSec: 0,
    maxPromptChars: 0,
    imagePrefix: 'Image ',
    videoPrefix: 'Video ',
    audioPrefix: 'Audio ',
    templateEn: _templateEn,
    templateRu: _templateRu,
  ),
];

/// Ссылка-референс в промпте со своей нумерацией по синтаксису профиля.
class PromptReference {
  final String kind; // image | video | audio
  final String token;
  final String label;
  final String sourcePath;

  const PromptReference({
    required this.kind,
    required this.token,
    required this.label,
    required this.sourcePath,
  });
}

/// Предложенный сегмент при делении длинного кадра.
class PromptSegment {
  final double fromSec;
  final double toSec;

  const PromptSegment(this.fromSec, this.toSec);
}

/// Результат сборки промпта одного кадра.
class PromptBuildResult {
  final String textEn;
  final String textRu;
  final List<PromptReference> references;
  final List<String> warnings;
  final List<PromptSegment> segments;
  final String profileId;
  final String shotNumber;
  final String sceneHeading;

  const PromptBuildResult({
    required this.textEn,
    required this.textRu,
    required this.references,
    required this.warnings,
    required this.segments,
    required this.profileId,
    required this.shotNumber,
    required this.sceneHeading,
  });
}

String _enShotType(ShotType t) => switch (t) {
      ShotType.wide => 'wide shot',
      ShotType.medium => 'medium shot',
      ShotType.closeUp => 'close-up',
      ShotType.insert => 'insert shot',
      ShotType.cutaway => 'cutaway shot',
      ShotType.establishing => 'establishing shot',
    };

String _supportRu(String s) => switch (s) {
      shotSupportTripod => 'штатив',
      shotSupportStabilizer => 'стабилизатор',
      shotSupportSlider => 'слайдер',
      shotSupportDolly => 'тележка',
      shotSupportCrane => 'кран',
      _ => 'с рук',
    };

String _supportEn(String s) => switch (s) {
      shotSupportTripod => 'tripod',
      shotSupportStabilizer => 'stabilizer',
      shotSupportSlider => 'slider',
      shotSupportDolly => 'dolly',
      shotSupportCrane => 'crane',
      _ => 'handheld',
    };

enum CameraMove { dollyIn, dollyOut, truckRight, truckLeft, panRight, panLeft, tiltDown, tiltUp, craneUp, craneDown, orbit }

/// Классификация движения камеры по начальной/конечной позе траектории.
List<CameraMove> classifyCameraMovement(Shot shot) {
  final points = shot.cameraPoints;
  if (points.length < 2) return const [];
  final p0 = sampleCameraPath(points, 0);
  final p1 = sampleCameraPath(points, shot.durationSeconds);
  if (p0 == null || p1 == null) return const [];
  final yawRad = (p0.yaw + p1.yaw) / 2 * math.pi / 180;
  // Экранные оси (как в CanvasPainter): вперёд — (cos, −sin), вправо —
  // перпендикуляр по часовой (−fwdY, fwdX); мировая dy инвертируется в sdy.
  final fwdX = math.cos(yawRad), fwdY = -math.sin(yawRad);
  final dx = p1.x - p0.x, sdy = -(p1.y - p0.y);
  final fwdAmt = dx * fwdX + sdy * fwdY;
  final latAmt = -dx * fwdY + sdy * fwdX;
  final yawDelta = shortestAngleDelta(p0.yaw, p1.yaw);
  final tiltDelta = p1.tilt - p0.tilt;
  final heightDelta = p1.height - p0.height;

  if (yawDelta.abs() > 35 && latAmt.abs() > 0.8) {
    return [CameraMove.orbit];
  }
  final moves = <CameraMove>[];
  if (fwdAmt < -0.4) moves.add(CameraMove.dollyIn);
  if (fwdAmt > 0.4) moves.add(CameraMove.dollyOut);
  if (latAmt > 0.4) moves.add(CameraMove.truckRight);
  if (latAmt < -0.4) moves.add(CameraMove.truckLeft);
  if (yawDelta > 8) moves.add(CameraMove.panLeft);
  if (yawDelta < -8) moves.add(CameraMove.panRight);
  if (tiltDelta > 8) moves.add(CameraMove.tiltDown);
  if (tiltDelta < -8) moves.add(CameraMove.tiltUp);
  if (heightDelta > 0.4) moves.add(CameraMove.craneUp);
  if (heightDelta < -0.4) moves.add(CameraMove.craneDown);
  return moves;
}

String _speedWordRu(Shot shot) {
  final points = shot.cameraPoints;
  if (points.length < 2) return '';
  var length = 0.0;
  CameraPoseSample? prev;
  for (var i = 0; i <= 4; i++) {
    final pose = sampleCameraPath(points, shot.durationSeconds * i / 4);
    if (pose != null && prev != null) {
      length += math.sqrt(math.pow(pose.x - prev.x, 2) +
          math.pow(pose.y - prev.y, 2) +
          math.pow(pose.height - prev.height, 2));
    }
    if (pose != null) prev = pose;
  }
  final speed = length / shot.durationSeconds.clamp(0.1, 3600);
  return speed < 0.25 ? 'медленно' : speed < 1.0 ? 'умеренно' : 'быстро';
}

String _speedWordEn(Shot shot) => switch (_speedWordRu(shot)) {
      'медленно' => 'slowly',
      'быстро' => 'fast',
      _ => 'steadily',
    };

String _moveRu(CameraMove m) => switch (m) {
      CameraMove.dollyIn => 'наезд',
      CameraMove.dollyOut => 'отъезд',
      CameraMove.truckRight => 'проезд вправо',
      CameraMove.truckLeft => 'проезд влево',
      CameraMove.panRight => 'панорама вправо',
      CameraMove.panLeft => 'панорама влево',
      CameraMove.tiltDown => 'наклон вниз',
      CameraMove.tiltUp => 'наклон вверх',
      CameraMove.craneUp => 'подъём',
      CameraMove.craneDown => 'спуск',
      CameraMove.orbit => 'облёт вокруг объекта',
    };

String _moveEn(CameraMove m) => switch (m) {
      CameraMove.dollyIn => 'dolly in',
      CameraMove.dollyOut => 'dolly out',
      CameraMove.truckRight => 'truck right',
      CameraMove.truckLeft => 'truck left',
      CameraMove.panRight => 'pan right',
      CameraMove.panLeft => 'pan left',
      CameraMove.tiltDown => 'tilt down',
      CameraMove.tiltUp => 'tilt up',
      CameraMove.craneUp => 'crane up',
      CameraMove.craneDown => 'crane down',
      CameraMove.orbit => 'orbit around the subject',
    };

String _cameraSection(Shot shot, {required bool ru}) {
  final pose0 = sampleCameraPath(shot.cameraPoints, 0);
  final cam = shot.sceneState.cameras.firstOrNull;
  final focal = pose0?.focalLength ?? cam?.effectiveFocalLength ?? 35.0;
  final height = pose0?.height ?? cam?.position.z ?? 1.55;
  final tilt = pose0?.tilt ?? cam?.tilt ?? 0;
  final lensRu = focal < 28
      ? 'широкоугольный'
      : focal > 70
          ? 'длиннофокусный'
          : 'нормальный';
  final lensEn = focal < 28
      ? 'wide-angle'
      : focal > 70
          ? 'telephoto'
          : 'normal';
  final angleRu = (height >= 2.3 || tilt <= -25)
      ? 'ракурс сверху'
      : (height <= 0.8 || tilt >= 25)
          ? 'ракурс снизу'
          : 'на уровне глаз';
  final angleEn = (height >= 2.3 || tilt <= -25)
      ? 'high angle'
      : (height <= 0.8 || tilt >= 25)
          ? 'low angle'
          : 'eye-level';
  final moves = classifyCameraMovement(shot);
  final movementRu = moves.isEmpty
      ? 'статичная камера'
      : '${moves.map(_moveRu).join(', ')}${shot.cameraPoints.length > 1 ? ' (${_speedWordRu(shot)})' : ''}';
  final movementEn = moves.isEmpty
      ? 'static camera'
      : '${moves.map(_moveEn).join(', ')}${shot.cameraPoints.length > 1 ? ' (${_speedWordEn(shot)})' : ''}';
  return ru
      ? '${shot.type.labelRu} план, $lensRu объектив ${focal.toStringAsFixed(0)} мм, '
          '$angleRu, ${_supportRu(shot.support)}, $movementRu'
      : '${_enShotType(shot.type)}, $lensEn ${focal.toStringAsFixed(0)}mm lens, '
          '$angleEn, ${_supportEn(shot.support)}, $movementEn';
}

String? _nearestFurnitureName(SceneState scene, double x, double y) {
  String? bestName;
  var best = 1.6;
  for (final f in scene.furniture) {
    final d = math.sqrt(math.pow(f.position.x - x, 2) +
        math.pow(f.position.y - y, 2));
    if (d < best) {
      best = d;
      bestName = f.name.trim().isEmpty ? f.type : f.name.trim();
    }
  }
  return bestName;
}

List<String> _routeLines(Shot shot, {required bool ru}) {
  final scene = shot.sceneState;
  final lines = <String>[];
  for (final path in scene.actorPaths) {
    final actor =
        scene.actors.where((a) => a.id == path.actorId).firstOrNull;
    if (actor == null) continue;
    final s0 = sampleActorPath(path, 0);
    final s1 = sampleActorPath(path, shot.durationSeconds);
    if (s0 == null || s1 == null) continue;
    final dist = math.sqrt(
        math.pow(s1.x - s0.x, 2) + math.pow(s1.y - s0.y, 2));
    if (dist < 0.4) continue;
    final from = _nearestFurnitureName(scene, s0.x, s0.y);
    final to = _nearestFurnitureName(scene, s1.x, s1.y);
    final name = actor.name.trim();
    if (ru) {
      if (from != null && to != null && from != to) {
        lines.add('$name идёт от «$from» к «$to»');
      } else if (to != null) {
        lines.add('$name идёт к «$to»');
      } else if (from != null) {
        lines.add('$name идёт от «$from»');
      } else {
        lines.add('$name перемещается по кадру');
      }
    } else {
      if (from != null && to != null && from != to) {
        lines.add('$name walks from "$from" to "$to"');
      } else if (to != null) {
        lines.add('$name walks to "$to"');
      } else if (from != null) {
        lines.add('$name walks away from "$from"');
      } else {
        lines.add('$name moves across the frame');
      }
    }
  }
  return lines;
}

String _lightSideWord(
    double fx, double fy, double cx, double cy, double yawDeg, bool ru) {
  final yawRad = yawDeg * math.pi / 180;
  final fwdX = math.cos(yawRad), fwdY = -math.sin(yawRad);
  // Экранные координаты: y вниз.
  final rx = fx - cx, ry = -(fy - cy);
  final dot = rx * fwdX + ry * fwdY;
  final cross = fwdX * ry - fwdY * rx;
  if (dot.abs() < 0.3) {
    return cross > 0
        ? (ru ? 'справа от камеры' : 'to the right of the camera')
        : (ru ? 'слева от камеры' : 'to the left of the camera');
  }
  if (dot > 0) {
    return cross > 0
        ? (ru ? 'справа впереди камеры' : 'front-right of the camera')
        : (ru ? 'слева впереди камеры' : 'front-left of the camera');
  }
  return cross > 0
      ? (ru ? 'справа позади камеры' : 'behind-right of the camera')
      : (ru ? 'слева позади камеры' : 'behind-left of the camera');
}

List<String> _lightLines(Shot shot, {required bool ru}) {
  final scene = shot.sceneState;
  final pose0 = sampleCameraPath(shot.cameraPoints, 0);
  final cam = scene.cameras.firstOrNull;
  final cx = pose0?.x ?? cam?.position.x ?? 0.0;
  final cy = pose0?.y ?? cam?.position.y ?? 0.0;
  final yaw = pose0?.yaw ?? cam?.rotation ?? 0.0;
  final sorted = [...scene.fixtures]
    ..sort((a, b) => b.photometricData.lumens
        .compareTo(a.photometricData.lumens));
  return [
    for (final f in sorted.take(4))
      '${f.model} (${(f.power.clamp(0, 1) * 100).round()}%, '
      '${f.photometricData.colorTemperature}K, '
      '${_lightSideWord(f.position.x, f.position.y, cx, cy, yaw, ru)})',
  ];
}

String _renderTemplate(String template, Map<String, String> sections) {
  var text = template;
  sections.forEach((key, value) {
    text = text.replaceAll('{{$key}}', value);
  });
  final lines = text
      .split('\n')
      .where((line) =>
          line.trim().isNotEmpty &&
          !RegExp(r'^[^:]{1,30}:\s*$').hasMatch(line.trim()))
      .toList();
  return lines.join('\n');
}

/// Собрать промпт одного кадра по данным проекта (шаблонный режим, без ИИ).
PromptBuildResult buildShotPrompt({
  required ProjectStructure structure,
  required Shot shot,
  required PromptProfile profile,
  String? projectDir,
  String? animaticClipPath,
  String styleText = '',
  String negativesText = '',
  bool Function(String resolvedPath)? fileExists,
}) {
  final exists = fileExists ?? (p) => File(p).existsSync();
  String resolve(String stored) {
    if (projectDir == null || stored.startsWith('/') || stored.contains('://')) {
      return stored;
    }
    // Относительный путь не должен быть абсолютным windows-путём вида C:\…
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(stored)) return stored;
    return '$projectDir/$stored';
  }

  SceneItem? pairedScene;
  for (final s in structure.scenes) {
    if (s.shots.any((e) => e.id == shot.id)) pairedScene = s;
  }
  final script = pairedScene == null
      ? null
      : structure.scriptSceneById(pairedScene.id);
  final heading = script?.heading ?? pairedScene?.name ?? '';

  // Локация: карточка по связи со сценой сценария или по имени сцены проекта.
  LocationCard? locationCard;
  for (final c in structure.locationCards) {
    if ((pairedScene != null && c.scriptSceneIds.contains(pairedScene.id)) ||
        (pairedScene != null &&
            c.name.trim().toUpperCase() == pairedScene.name.trim().toUpperCase())) {
      locationCard = c;
      break;
    }
  }
  final locationText = [
    heading,
    if (locationCard != null) ...[
      locationCard.description,
      [
        locationCard.interiorExterior,
        locationCard.timeOfDay,
        locationCard.weather,
        locationCard.stylePalette,
        locationCard.lightingMood,
      ].where((e) => e.trim().isNotEmpty).join(', '),
    ],
  ].where((e) => e.trim().isNotEmpty).join('. ');

  // Персонажи в кадре и их карточки.
  final warnings = <String>[];
  final characterLines = <String>[];
  final characterCardsInFrame = <CharacterCard>[];
  final sceneState = shot.sceneState;
  for (final actor in sceneState.actors) {
    final card = structure.characterCards
            .where((c) => c.characterRecordId == actor.characterId)
            .firstOrNull ??
        structure.characterCards.where((c) =>
            c.name.trim().toUpperCase() == actor.name.trim().toUpperCase()).firstOrNull;
    if (card != null) characterCardsInFrame.add(card);
    final desc = <String>[
      if (card != null && card.nnDescription.trim().isNotEmpty)
        card.nnDescription.trim()
      else ...[
        if (card != null) ...[
          if (card.age.trim().isNotEmpty) card.age.trim(),
          if (card.build.trim().isNotEmpty) card.build.trim(),
          if (card.face.trim().isNotEmpty) card.face.trim(),
          if (card.hair.trim().isNotEmpty) card.hair.trim(),
          if (card.clothingByScene[script?.id ?? ''] case final cl?)
            if (cl.trim().isNotEmpty) cl.trim(),
        ],
      ],
    ];
    characterLines.add(
        desc.isEmpty ? actor.name.trim() : '${actor.name.trim()} (${desc.join(', ')})');
    if (card == null || card.referenceImages.isEmpty) {
      warnings.add('Нет референс-картинки персонажа: ${actor.name}');
    }
  }

  // Действия: описание кадра + связанные блоки-действия + маршруты.
  // Одинаковые тексты (описание == связанный блок) не дублируем.
  List<String> dedupActions(List<String> src) {
    final seen = <String>{};
    return [for (final t in src) if (seen.add(t.trim())) t];
  }

  final actionTextsRu = dedupActions([
    if (shot.description.trim().isNotEmpty) shot.description.trim(),
    for (final blockId in shot.linkedBlockIds)
      for (final sc in structure.scriptScenes)
        for (final b in sc.blocks)
          if (b.id == blockId && b.text.trim().isNotEmpty) b.text.trim(),
    ..._routeLines(shot, ru: true),
  ]);
  final actionTextsEn = dedupActions([
    if (shot.description.trim().isNotEmpty) shot.description.trim(),
    for (final blockId in shot.linkedBlockIds)
      for (final sc in structure.scriptScenes)
        for (final b in sc.blocks)
          if (b.id == blockId && b.text.trim().isNotEmpty) b.text.trim(),
    ..._routeLines(shot, ru: false),
  ]);

  // Реплики в окне кадра — дословно.
  final start = shot.miseStart;
  final end = start + shot.durationSeconds;
  final dialogueRu = [
    for (final r in sceneState.replicas)
      if (r.end > start && r.start < end)
        r.characterName.trim().isEmpty
            ? '«${r.text.trim()}»'
            : '${r.characterName.trim()}: «${r.text.trim()}»',
  ];
  final dialogueEn = [
    for (final r in sceneState.replicas)
      if (r.end > start && r.start < end)
        r.characterName.trim().isEmpty
            ? '"${r.text.trim()}"'
            : '${r.characterName.trim()}: "${r.text.trim()}"',
  ];

  // Референсы: картинки персонажей, локации, реквизита кадра; затем видео.
  final references = <PromptReference>[];
  var imageIndex = 0, videoIndex = 0;
  void addImage(String stored, String label) {
    final resolved = resolve(stored);
    imageIndex++;
    references.add(PromptReference(
      kind: 'image',
      token: profile.refToken('image', imageIndex),
      label: label,
      sourcePath: resolved,
    ));
    if (!exists(resolved)) {
      warnings.add('Референс не найден: $stored');
    }
  }

  for (final card in characterCardsInFrame) {
    for (final img in card.referenceImages) {
      addImage(img, 'персонаж ${card.name}');
    }
  }
  if (locationCard != null) {
    for (final img in locationCard.referenceImages) {
      addImage(img, 'локация ${locationCard.name}');
    }
  }
  for (final cardId in shot.cardIds) {
    final prop = structure.propCards.where((c) => c.id == cardId).firstOrNull;
    if (prop?.referenceImage != null) {
      addImage(prop!.referenceImage!, 'реквизит ${prop.name}');
    }
    final locCard =
        structure.locationCards.where((c) => c.id == cardId).firstOrNull;
    if (locCard != null && locCard.id != locationCard?.id) {
      for (final img in locCard.referenceImages) {
        addImage(img, 'локация ${locCard.name}');
      }
    }
  }
  if (animaticClipPath != null) {
    videoIndex++;
    references.add(PromptReference(
      kind: 'video',
      token: profile.refToken('video', videoIndex),
      label: 'аниматик кадра ${shot.number}',
      sourcePath: animaticClipPath,
    ));
    if (!exists(animaticClipPath)) {
      warnings.add('Клип аниматика не найден: $animaticClipPath');
    }
  }

  final refsEn = references.isEmpty
      ? ''
      : 'References: ${references.map((r) => '${r.token} (${r.label})').join('; ')}';
  final refsRu = references.isEmpty
      ? ''
      : 'Референсы: ${references.map((r) => '${r.token} (${r.label})').join('; ')}';

  final durationText = shot.durationSeconds == shot.durationSeconds.roundToDouble()
      ? '${shot.durationSeconds.round()}'
      : shot.durationSeconds.toStringAsFixed(1);

  final textEn = _renderTemplate(profile.templateEn, {
    'scene': locationText,
    'characters': characterLines.join('; '),
    'actions': actionTextsEn.join('. '),
    'dialogue': dialogueEn.join(' '),
    'camera': _cameraSection(shot, ru: false),
    'lighting': _lightLines(shot, ru: false).join('; '),
    'refs': refsEn,
    'style': styleText.trim(),
    'negatives': negativesText.trim(),
    'duration': durationText,
  });
  final textRu = _renderTemplate(profile.templateRu, {
    'scene': locationText,
    'characters': characterLines.join('; '),
    'actions': actionTextsRu.join('. '),
    'dialogue': dialogueRu.join(' '),
    'camera': _cameraSection(shot, ru: true),
    'lighting': _lightLines(shot, ru: true).join('; '),
    'refs': refsRu,
    'style': styleText.trim(),
    'negatives': negativesText.trim(),
    'duration': durationText,
  });

  // Лимиты и предупреждения.
  final images = references.where((r) => r.kind == 'image').length;
  final videos = references.where((r) => r.kind == 'video').length;
  final audios = references.where((r) => r.kind == 'audio').length;
  if (profile.maxImages > 0 && images > profile.maxImages) {
    warnings.add('Изображений: $images > лимит ${profile.maxImages} (${profile.name})');
  }
  if (profile.maxVideos > 0 && videos > profile.maxVideos) {
    warnings.add('Видео: $videos > лимит ${profile.maxVideos} (${profile.name})');
  }
  if (profile.maxAudios > 0 && audios > profile.maxAudios) {
    warnings.add('Аудио: $audios > лимит ${profile.maxAudios} (${profile.name})');
  }
  if (profile.maxFiles > 0 && references.length > profile.maxFiles) {
    warnings.add(
        'Всего файлов: ${references.length} > лимит ${profile.maxFiles} (${profile.name})');
  }
  if (profile.maxPromptChars > 0 && textEn.length > profile.maxPromptChars) {
    warnings.add(
        'Промпт длиннее лимита: ${textEn.length} > ${profile.maxPromptChars} символов');
  }
  if (profile.maxDurationSec > 0 &&
      shot.durationSeconds > profile.maxDurationSec) {
    warnings.add(
        'Кадр длиннее лимита ${profile.name}: ${durationText} с > ${profile.maxDurationSec} с — делите на сегменты');
  }
  if (characterCardsInFrame.any((c) => c.referenceImages.isNotEmpty)) {
    warnings.add(
        'Проверьте, принимает ли сервис видео с людьми: референсы — не настоящие люди, но фильтры могут сработать.');
  }

  // Сегменты деления по границам реплик внутри кадра.
  final segments = <PromptSegment>[];
  if (profile.maxDurationSec > 0 &&
      shot.durationSeconds > profile.maxDurationSec) {
    final boundaries = <double>{
      0,
      shot.durationSeconds,
      for (final r in sceneState.replicas)
        if (r.start > start && r.start < end) r.start - start,
    }.toList()
      ..sort();
    for (var i = 0; i < boundaries.length - 1; i++) {
      segments.add(PromptSegment(boundaries[i], boundaries[i + 1]));
    }
    if (segments.isEmpty) {
      segments.add(PromptSegment(0, shot.durationSeconds));
    }
  }

  return PromptBuildResult(
    textEn: textEn,
    textRu: textRu,
    references: references,
    warnings: warnings,
    segments: segments,
    profileId: profile.id,
    shotNumber: shot.number,
    sceneHeading: heading,
  );
}

/// Экспорт пакета генерации одного кадра: prompt.txt/prompt_ru.txt/manifest.json
/// и references/ с файлами в порядке токенов. Возвращает путь папки пакета.
Future<String> exportShotPack({
  required Shot shot,
  required PromptBuildResult built,
  required String packRoot,
  bool Function(String path)? fileExists,
}) async {
  final exists = fileExists ?? (p) => File(p).existsSync();
  final folder = Directory('$packRoot/shot_${shot.number}');
  final refsDir = Directory('${folder.path}/references');
  await refsDir.create(recursive: true);

  final manifestRefs = <Map<String, dynamic>>[];
  final counters = <String, int>{};
  const nameByKind = {'image': 'image', 'video': 'video', 'audio': 'audio'};
  for (final ref in built.references) {
    counters[ref.kind] = (counters[ref.kind] ?? 0) + 1;
    final n = counters[ref.kind]!;
    final ext = ref.sourcePath.contains('.')
        ? '.${ref.sourcePath.split('.').last.toLowerCase()}'
        : '';
    final destName = '${nameByKind[ref.kind] ?? 'file'}_$n$ext';
    String? stored;
    if (exists(ref.sourcePath)) {
      await File(ref.sourcePath)
          .copy('${refsDir.path}/$destName');
      stored = 'references/$destName';
    }
    manifestRefs.add({
      'token': ref.token,
      'kind': ref.kind,
      'label': ref.label,
      'source': ref.sourcePath,
      'file': stored,
    });
  }

  await File('${folder.path}/prompt.txt')
      .writeAsString(built.textEn, flush: true);
  await File('${folder.path}/prompt_ru.txt')
      .writeAsString(built.textRu, flush: true);
  final manifest = {
    'shotId': shot.id,
    'shotNumber': shot.number,
    'sceneHeading': built.sceneHeading,
    'profileId': built.profileId,
    'durationSeconds': shot.durationSeconds,
    'references': manifestRefs,
    'warnings': built.warnings,
    'segments': [
      for (final s in built.segments)
        {'fromSec': s.fromSec, 'toSec': s.toSec},
    ],
  };
  await File('${folder.path}/manifest.json')
      .writeAsString(const JsonEncoder.withIndent('  ').convert(manifest),
          flush: true);
  return folder.path;
}

/// Сводка по проекту: prompts.md + prompts.csv в [outDir]. Возвращает outDir.
Future<String> exportProjectPrompts({
  required ProjectStructure structure,
  required PromptProfile profile,
  required String outDir,
  String? projectDir,
  String styleText = '',
  String negativesText = '',
}) async {
  final dir = Directory(outDir);
  await dir.create(recursive: true);
  final md = StringBuffer('# Промпты — профиль ${profile.name}\n');
  final csvRows = <String>['scene,shot,prompt_file'];
  for (final scene in structure.scenes) {
    final heading =
        structure.scriptSceneById(scene.id)?.heading ?? scene.name;
    md.writeln('\n## $heading\n');
    for (final shot in scene.shots) {
      final built = buildShotPrompt(
        structure: structure,
        shot: shot,
        profile: profile,
        projectDir: projectDir,
        styleText: styleText,
        negativesText: negativesText,
      );
      md.writeln('### Кадр ${shot.number}\n');
      md.writeln('```\n${built.textEn}\n```\n');
      csvRows.add(
          '"${heading.replaceAll('"', "'")}","${shot.number}","shot_${shot.number}"');
    }
  }
  await File('$outDir/prompts.md').writeAsString(md.toString(), flush: true);
  await File('$outDir/prompts.csv')
      .writeAsString('${csvRows.join('\n')}\n', flush: true);
  return outDir;
}
