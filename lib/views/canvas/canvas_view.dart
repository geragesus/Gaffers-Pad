import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../controllers/canvas_controller.dart';
import '../../models/scene_state.dart';
import '../../services/auto_keyframe_service.dart';
import '../../services/plan_exporter.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/tools/actor_tool.dart';
import '../../services/tools/camera_tool.dart';
import '../../services/tools/fixture_tool.dart';
import '../../services/tools/furniture_tool.dart';
import '../../services/tools/measurement_tool.dart';
import '../../services/tools/note_tool.dart';
import '../../services/tools/opening_tool.dart';
import '../../services/tools/sketch_tool.dart';
import '../../services/tools/snap_utils.dart';
import '../../services/tools/tool.dart';
import '../../services/tools/wall_tool.dart';
import '../../services/undo_manager.dart';
import '../../models/scene_objects/camera.dart';
import '../../models/scene_objects/furniture.dart';
import '../../models/scene_objects/opening.dart';
import '../../models/scene_objects/wall.dart';
import '../../models/project/camera_point.dart';
import '../../models/project/shot.dart';
import '../../models/geometry/point.dart';
import '../../models/geometry/point3d.dart';
import '../../models/scene_objects/actor_path.dart';
import '../../services/fly_state.dart';
import '../../services/mise_playback.dart';
import '../../services/shot_controller.dart';
import '../../services/light_delta_service.dart';
import '../app_section.dart';
import 'canvas_painter.dart';
import 'canvas_state.dart';

/// Перечисление доступных инструментов редактора.
enum ActiveTool {
  select,
  wall,
  door,
  window,
  fixture,
  actor,
  camera,

  /// Путь актёра: клик добавляет точку маршрута выбранного актёра (Этап 4).
  actorPath,

  /// Пауза в пути: клик по точке добавляет секунду паузы.
  pathPause,

  /// Поворот в пути: клик по точке фиксирует явное направление взгляда.
  pathRotate,
}

/// Провайдер активного инструмента редактора.
///
/// По умолчанию — инструмент выбора (select).
final activeToolProvider =
    StateProvider<ActiveTool>((ref) => ActiveTool.select);

/// Провайдер активного инструмента измерения.
///
/// Инструмент создаётся при активации и удаляется при деактивации.
/// Callback [onAnnotationPlaced] добавляет аннотацию в сцену.
final measurementToolProvider = StateProvider<MeasurementTool?>((ref) => null);

/// Провайдер активности инструмента быстрого наброска (Quick Sketch Mode).
///
/// true = инструмент активен (Req 74.1).
final sketchToolActiveProvider = StateProvider<bool>((ref) => false);

/// Провайдер активности инструмента заметок (Req 34.1).
///
/// true = инструмент заметок активен. Клик по холсту создаёт заметку.
final noteToolActiveProvider = StateProvider<bool>((ref) => false);

/// Провайдер текущей позиции курсора в мировых координатах (метры).
///
/// Обновляется при движении мыши по холсту; null если курсор вне холста.
/// Используется в [_StatusBar] для отображения координат.
final cursorWorldPositionProvider = StateProvider<Offset?>((ref) => null);

/// Инструмент размещения мебели (Этап 2); создаётся выбором пресета в тулбаре.
final furnitureToolProvider = StateProvider<FurnitureTool?>((ref) => null);

/// Точный ввод длины стены во время рисования (Этап 2): текст у курсора,
/// null — ввод не идёт. Цифры набирает обработчик клавиатуры.
final wallLengthInputProvider = StateProvider<String?>((ref) => null);

/// Режим калибровки подложки (Этап 2): следующие два клика по холсту — точки.
final underlayCalibrationProvider = StateProvider<bool>((ref) => false);

/// Уже поставленные точки калибровки (мировые координаты).
final calibrationPointsProvider =
    StateProvider<List<Offset>>((ref) => const []);

/// Синглтоны инструментов.
const _sketchTool = SketchTool();
const _noteTool = NoteTool();
const _wallTool = WallTool();
const _doorTool = OpeningTool(openingType: OpeningType.door);
const _windowTool = OpeningTool(openingType: OpeningType.window);
const _fixtureTool = FixtureTool();
const _actorTool = ActorTool();
const _cameraTool = CameraTool();

/// Создаёт и активирует инструмент измерения, используя [ref] для
/// записи аннотаций в SceneState с поддержкой undo.
MeasurementTool createMeasurementTool(WidgetRef ref) {
  return MeasurementTool(
    onAnnotationPlaced: (annotation) {
      final current = ref.read(sceneControllerProvider);
      ref.read(undoManagerProvider.notifier).recordAction(current);
      ref
          .read(sceneControllerProvider.notifier)
          .update((s) => s.addMeasurementAnnotation(annotation));
    },
  );
}

/// Основной виджет холста с поддержкой пана, зума и рендеринга сцены.
///
/// Реализует требования:
/// - 1.1–1.3: Сетка, зум, пан
/// - 2.7: Рендеринг стен
/// - 3.6: Рендеринг проёмов
/// - 4.6: Фоновое изображение ниже всех объектов
/// - 7.6, 8.1–8.5: Рендеринг приборов
/// - 5.2, 6.2: Рендеринг актёров и камер
class CanvasView extends ConsumerStatefulWidget {
  const CanvasView({super.key});

  @override
  ConsumerState<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends ConsumerState<CanvasView> {
  Offset? _cursorWorldPosition;
  Offset? _lastPanPosition;

  // Drag state for moving objects
  bool _isDraggingObject = false;
  Offset? _dragStartWorld;

  // Drag концов стен и проёмов вдоль стены (Этап 2)
  String? _dragWallId;
  bool _dragWallIsStart = false;
  String? _dragOpeningId;

  // Drag точки маршрута актёра (Этап 4)
  ({String actorId, String pointId})? _draggingPathPoint;

  /// Идёт ли сейчас перетаскивание любого объекта (панорама холста не должна перехватывать).
  bool get _anyObjectDrag =>
      _isDraggingObject ||
      _draggingPathPoint != null ||
      _draggingCameraPointId != null ||
      _dragWallId != null ||
      _dragOpeningId != null;

  // Drag точки камеры кадра в плане (Шаг 5)
  String? _draggingCameraPointId;
  String? _selectedCameraPointId;
  bool _cameraPointGestureRecorded = false;
  bool _camWheelRecorded = false;
  Timer? _camWheelTimer;

  @override
  void dispose() {
    _camWheelTimer?.cancel();
    super.dispose();
  }

  /// Кэш загруженного фонового изображения
  ui.Image? _bgImage;
  String? _bgImagePath;

  @override
  Widget build(BuildContext context) {
    final viewport = ref.watch(canvasControllerProvider);
    final scene = ref.watch(sceneControllerProvider);
    final selection = ref.watch(selectionControllerProvider);
    final activeTool = ref.watch(activeToolProvider);
    final measurementTool = ref.watch(measurementToolProvider);
    final sketchActive = ref.watch(sketchToolActiveProvider);
    final noteActive = ref.watch(noteToolActiveProvider);
    final furnitureTool = ref.watch(furnitureToolProvider);
    final wallLengthInput = ref.watch(wallLengthInputProvider);
    final calibrationPoints = ref.watch(calibrationPointsProvider);
    final section = ref.watch(appSectionProvider);
    final isBoard = section == AppSection.board;
    final cameraPathPoints = isBoard
        ? (ref.watch(shotControllerProvider).currentShot?.cameraPoints ??
            const <CameraPoint>[])
        : const <CameraPoint>[];
    // Свободная камера полёта на плане — синхронно с 3D (Шаг 4/5).
    final flyRuntime = ref.watch(flyRuntimeProvider);
    final flyPose = flyRuntime.pose;
    final flyCamera = flyRuntime.active && flyPose != null
        ? Camera(
            id: '__fly__',
            name: 'Полёт',
            position: Point3D(flyPose.x, flyPose.y, flyPose.z),
            rotation: flyPose.yaw,
            focalLength: flyPose.focal,
          )
        : null;
    final isMise = section == AppSection.mise;
    final playback = ref.watch(misePlaybackProvider);
    // Позы проигрывания для холста: sample даёт план-конвенцию поворота,
    // холст рисует стрелку (cos, −sin) — инвертируем знак.
    final actorPoses = <String, ({double x, double y, double rotation})>{};
    final actorReplicaLabels = <String, String>{};
    if (isMise) {
      for (final path in scene.actorPaths) {
        final s = sampleActorPath(path, playback.time);
        if (s != null) {
          actorPoses[path.actorId] = (
            x: s.x,
            y: s.y,
            rotation: normalizeDeg(s.rotation),
          );
        }
      }
      // Облачка реплик в 2D (R5): активная реплика актёра на текущем времени.
      if (scene.replicaBubblesEnabled) {
        for (final actor in scene.actors) {
          for (final r in scene.replicas) {
            if (r.characterName == actor.name &&
                playback.time >= r.start &&
                playback.time < r.start + r.duration) {
              actorReplicaLabels[actor.id] = r.text;
              break;
            }
          }
        }
      }
    }

    // Уровни света по LightKey текущего кадра на время ползунка (Фаза 4):
    // яркость конусов на плане следует ключам анимации света.
    final lightStructure = ref.watch(shotControllerProvider);
    final lightShot =
        shotAtGlobalTime(lightStructure.currentScene?.shots ?? const [],
                playback.time) ??
            lightStructure.currentShot;
    final lightLevels = lightShot == null
        ? const <String, double>{}
        : {
            for (final e in computeEffectiveLightLevels(
              lightShot.lightKeys,
              scene.fixtures,
              playback.time - lightShot.miseStart,
            ))
              e.id: e.power,
          };

    // Загружаем фоновое изображение при изменении пути
    _loadBackgroundImageIfNeeded(scene.backgroundImagePath);

    // Курсор зависит от активного инструмента
    MouseCursor cursor;
    if (measurementTool != null || furnitureTool != null) {
      cursor = SystemMouseCursors.precise;
    } else if (sketchActive) {
      cursor = SystemMouseCursors.precise;
    } else if (noteActive) {
      cursor = SystemMouseCursors.precise;
    } else {
      switch (activeTool) {
        case ActiveTool.select:
          cursor = SystemMouseCursors.basic;
        case ActiveTool.wall:
          cursor = SystemMouseCursors.precise;
        case ActiveTool.door:
        case ActiveTool.window:
          cursor = SystemMouseCursors.click;
        case ActiveTool.fixture:
        case ActiveTool.actor:
        case ActiveTool.camera:
          cursor = SystemMouseCursors.click;
        case ActiveTool.actorPath:
        case ActiveTool.pathPause:
        case ActiveTool.pathRotate:
          cursor = SystemMouseCursors.precise;
      }
    }

    return MouseRegion(
      cursor: cursor,
      onHover: (event) => _onMouseHover(event, viewport),
      onExit: (_) {
        setState(() => _cursorWorldPosition = null);
        ref.read(cursorWorldPositionProvider.notifier).state = null;
      },
      child: Listener(
        onPointerCancel: (_) {
          ref.read(undoManagerProvider.notifier).endGesture();
          _isDraggingObject = false;
          _dragStartWorld = null;
          _dragWallId = null;
          _dragOpeningId = null;
          _draggingPathPoint = null;
          _draggingCameraPointId = null;
          _cameraPointGestureRecorded = false;
        },
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            final currentTool = ref.read(activeToolProvider);
            final selection = ref.read(selectionControllerProvider);

            // Прокрутка колёсиком на выбранном приборе/камере — поворот
            if (currentTool == ActiveTool.select && selection.isSingle) {
              final sel = selection.single!;
              if (sel.type == SelectionType.fixture ||
                  sel.type == SelectionType.camera ||
                  sel.type == SelectionType.actor ||
                  sel.type == SelectionType.furniture) {
                final delta =
                    event.scrollDelta.dy > 0 ? -5.0 : 5.0; // 5° на клик
                final sc = ref.read(sceneControllerProvider);
                final autoKeyframe = ref.read(autoKeyframeServiceProvider);
                // Индекс мог устареть — разрешаем по id (AUDIT C2).
                final resolvedIndex = resolveSelectionIndex(sc, sel);

                if (sel.type == SelectionType.fixture &&
                    resolvedIndex != null) {
                  final f = sc.fixtures[resolvedIndex];
                  final newRotation = (f.rotation + delta) % 360;
                  ref
                      .read(sceneControllerProvider.notifier)
                      .update((s) => s.updateFixtureAt(
                            resolvedIndex,
                            f.copyWith(rotation: newRotation),
                          ));
                  autoKeyframe.onPropertyChanged(f.id, 'rotation', newRotation);
                } else if (sel.type == SelectionType.camera &&
                    resolvedIndex != null) {
                  final c = sc.cameras[resolvedIndex];
                  final newRotation = (c.rotation + delta) % 360;
                  ref
                      .read(sceneControllerProvider.notifier)
                      .update((s) => s.updateCameraAt(
                            resolvedIndex,
                            c.copyWith(rotation: newRotation),
                          ));
                  autoKeyframe.onPropertyChanged(c.id, 'rotation', newRotation);
                  // Автоточка yaw в Раскадровке (Шаг 5): серия поворотов — одна запись.
                  if (ref.read(appSectionProvider) == AppSection.board) {
                    final shot =
                        ref.read(shotControllerProvider).currentShot;
                    if (shot != null) {
                      final t = ref.read(misePlaybackProvider).time;
                      const uuid = Uuid();
                      ref.read(shotControllerProvider.notifier).updateShot(
                            shot.id,
                            (s) {
                              final point = CameraPoint(
                                id: uuid.v4(),
                                time: t,
                                x: c.position.x,
                                y: c.position.y,
                                height: c.position.z,
                                yaw: normalizeDeg(newRotation),
                                tilt: c.tilt,
                                focalLength: c.focalLength,
                              );
                              final pts = [...s.cameraPoints];
                              final existing = pts.indexWhere(
                                  (e) => (e.time - t).abs() < 0.05);
                              if (existing >= 0) {
                                pts[existing] =
                                    point.copyWith(id: pts[existing].id);
                              } else {
                                pts.add(point);
                              }
                              pts.sort((a, b) => a.time.compareTo(b.time));
                              return s.copyWith(cameraPoints: pts);
                            },
                            record: !_camWheelRecorded,
                          );
                      _camWheelRecorded = true;
                      _camWheelTimer?.cancel();
                      _camWheelTimer =
                          Timer(const Duration(milliseconds: 900), () {
                        _camWheelRecorded = false;
                      });
                    }
                  }
                } else if (sel.type == SelectionType.actor &&
                    resolvedIndex != null) {
                  final a = sc.actors[resolvedIndex];
                  final newRotation = (a.rotation + delta) % 360;
                  ref
                      .read(sceneControllerProvider.notifier)
                      .update((s) {
                    var updated = s.updateActorAt(
                        resolvedIndex, a.copyWith(rotation: newRotation));
                    // Автоточка поворота в Мизансцене (Шаг 5).
                    if (ref.read(appSectionProvider) == AppSection.mise) {
                      final t = ref.read(misePlaybackProvider).time;
                      const uuid = Uuid();
                      updated = updated.upsertActorPath(ActorPath(
                        actorId: a.id,
                        points: pointsWithActorMove(
                          updated.pathForActor(a.id)?.points ?? const [],
                          time: t,
                          x: a.position.x,
                          y: a.position.y,
                          startX: a.position.x,
                          startY: a.position.y,
                          startId: uuid.v4(),
                          pointId: uuid.v4(),
                          rotation: normalizeDeg(newRotation),
                        ),
                      ));
                    }
                    return updated;
                  });
                  autoKeyframe.onPropertyChanged(a.id, 'rotation', newRotation);
                } else if (sel.type == SelectionType.furniture &&
                    resolvedIndex != null &&
                    !sc.furniture[resolvedIndex].locked) {
                  final item = sc.furniture[resolvedIndex];
                  final newRotation = (item.rotation + delta) % 360;
                  ref
                      .read(sceneControllerProvider.notifier)
                      .update((s) => s.updateFurnitureAt(
                            resolvedIndex,
                            item.copyWith(rotation: newRotation),
                          ));
                }
                // Повернули только если объект нашёлся по id; иначе — зум.
                if (resolvedIndex != null) return;
              }
            }

            // Иначе — зум холста
            ref.read(canvasControllerProvider.notifier).zoomAtPoint(
                  event.scrollDelta.dy,
                  event.localPosition,
                );
          }
        },
        onPointerDown: (event) {
          // Один undo-снимок на жест, а не на каждое pointer-move (AUDIT C6).
          ref.read(undoManagerProvider.notifier).beginGesture();
          final measTool = ref.read(measurementToolProvider);
          if (measTool != null) {
            _dispatchToMeasurementTool(
              () => measTool.onPointerDown(
                  event, _buildToolContext(viewport, scene)),
              measTool,
            );
            return;
          }
          if (ref.read(noteToolActiveProvider)) {
            final ctx = _buildToolContext(viewport, scene);
            final before = ref.read(sceneControllerProvider);
            ref
                .read(undoManagerProvider.notifier)
                .recordActionOncePerGesture(before);
            _noteTool.onPointerDown(event, ctx);
            return;
          }
          if (ref.read(underlayCalibrationProvider)) {
            final size0 = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size0);
            _handleCalibrationClick(snapToGrid01(world));
            return;
          }
          final furnTool = ref.read(furnitureToolProvider);
          if (furnTool != null) {
            furnTool.onPointerDown(
                event, _buildToolContext(viewport, scene));
            return;
          }
          final pathTool = ref.read(activeToolProvider);
          if (isMise &&
              (pathTool == ActiveTool.actorPath ||
                  pathTool == ActiveTool.pathPause ||
                  pathTool == ActiveTool.pathRotate)) {
            final size0 = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size0);
            _handlePathToolDown(pathTool, snapToGrid01(world), scene);
            return;
          }
          if (ref.read(sketchToolActiveProvider)) {
            _sketchTool.onPointerDown(
                event, _buildToolContext(viewport, scene));
            setState(() {});
            return;
          }
          // Диспатч к активному инструменту
          final currentTool = ref.read(activeToolProvider);
          if (currentTool == ActiveTool.select) {
            _hitTestAndSelect(event, viewport, scene);
            return;
          }
          _dispatchActiveTool(
            currentTool,
            (tool) =>
                tool.onPointerDown(event, _buildToolContext(viewport, scene)),
          );
        },
        onPointerMove: (event) {
          final measTool = ref.read(measurementToolProvider);
          if (measTool != null) {
            _dispatchToMeasurementTool(
              () => measTool.onPointerMove(
                  event, _buildToolContext(viewport, scene)),
              measTool,
            );
            return;
          }
          if (ref.read(sketchToolActiveProvider)) {
            _sketchTool.onPointerMove(
                event, _buildToolContext(viewport, scene));
            setState(() {});
            return;
          }
          // Drag точки камеры кадра в плане (Шаг 5)
          if (_draggingCameraPointId != null) {
            final size = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size);
            _dragCameraPoint(snapToGrid01(world));
            return;
          }
          // Drag точки маршрута (Этап 4)
          if (isMise && _draggingPathPoint != null) {
            final size = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size);
            _dragPathPoint(snapToGrid01(world));
            return;
          }
          // Drag конца стены / проёма вдоль стены (Этап 2)
          if (ref.read(activeToolProvider) == ActiveTool.select &&
              (_dragWallId != null || _dragOpeningId != null)) {
            final size = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size);
            _dragWallOrOpening(world);
            return;
          }
          // Drag объекта в режиме select
          if (ref.read(activeToolProvider) == ActiveTool.select &&
              _isDraggingObject &&
              _dragStartWorld != null) {
            final size = context.size ?? const Size(800, 600);
            final world = viewport.screenToWorld(event.localPosition, size);
            final delta = world - _dragStartWorld!;
            _dragStartWorld = world;
            _moveSelectedObjects(delta, ref.read(sceneControllerProvider));
            return;
          }
          _dispatchActiveTool(
            ref.read(activeToolProvider),
            (tool) =>
                tool.onPointerMove(event, _buildToolContext(viewport, scene)),
          );
        },
        onPointerUp: (event) {
          ref.read(undoManagerProvider.notifier).endGesture();
          _isDraggingObject = false;
          _dragStartWorld = null;
          _dragWallId = null;
          _dragOpeningId = null;
          _draggingPathPoint = null;
          _draggingCameraPointId = null;
          _cameraPointGestureRecorded = false;
          if (ref.read(sketchToolActiveProvider)) {
            _sketchTool.onPointerUp(event, _buildToolContext(viewport, scene));
            setState(() {});
            return;
          }
          _dispatchActiveTool(
            ref.read(activeToolProvider),
            (tool) =>
                tool.onPointerUp(event, _buildToolContext(viewport, scene)),
          );
        },
        child: GestureDetector(
          onPanStart: (details) {
            // Pan только если нет активного объект-drag и нет спец-инструментов
            final tool = ref.read(activeToolProvider);
            if (ref.read(measurementToolProvider) == null &&
                !ref.read(sketchToolActiveProvider) &&
                !ref.read(noteToolActiveProvider) &&
                tool == ActiveTool.select &&
                !_anyObjectDrag) {
              _lastPanPosition = details.localPosition;
            }
          },
          onPanUpdate: (details) {
            final tool = ref.read(activeToolProvider);
            if (_anyObjectDrag) return; // drag объекта — не двигаем viewport
            if (_lastPanPosition != null &&
                ref.read(measurementToolProvider) == null &&
                !ref.read(sketchToolActiveProvider) &&
                !ref.read(noteToolActiveProvider) &&
                tool == ActiveTool.select) {
              final delta = details.localPosition - _lastPanPosition!;
              ref.read(canvasControllerProvider.notifier).pan(delta);
              _lastPanPosition = details.localPosition;
            }
          },
          onPanEnd: (_) => _lastPanPosition = null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              return RepaintBoundary(
                key: canvasRepaintKey,
                child: CustomPaint(
                  size: size,
                  painter: CanvasPainter(
                    viewport: viewport,
                    scene: scene,
                    selectedIds: {
                      ...selection.selectedIds,
                      if (_selectedCameraPointId != null)
                        _selectedCameraPointId!,
                    },
                    backgroundImage: _bgImage,
                    cursorWorldPosition: _cursorWorldPosition,
                    activeFloorId: scene.activeFloorId,
                    activeMeasurementTool: measurementTool,
                    sketchPath:
                        sketchActive ? SketchTool.currentSketchPath : const [],
                    wallLengthInput: wallLengthInput,
                    calibrationPoints: calibrationPoints,
                    showActorPaths: isMise,
                    actorPoses: actorPoses,
                    cameraPathPoints: cameraPathPoints,
                    flyCamera: flyCamera,
                    actorReplicaLabels: actorReplicaLabels,
                    showGrid: scene.showGrid,
                    gridStepM: scene.snapStepM,
                    lightLevels: lightLevels,
                  ),
                  child: const SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ── Hit-test & drag ────────────────────────────────────────────────────────

  /// Выполняет hit-test по сцене и выделяет объект под курсором.
  void _hitTestAndSelect(
      PointerDownEvent event, CanvasViewport viewport, SceneState scene) {
    final size = context.size ?? const Size(800, 600);
    final world = viewport.screenToWorld(event.localPosition, size);
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    _isDraggingObject = false;
    _dragStartWorld = world;
    final section = ref.read(appSectionProvider);

    // Точки маршрутов актёров — в Мизансцене, в приоритете (Этап 4)
    if (ref.read(appSectionProvider) == AppSection.mise) {
      for (final path in scene.actorPaths) {
        for (var i = 0; i < path.points.length; i++) {
          final p = path.points[i];
          if (_dist2D(Offset(p.x, p.y), world) < 0.3) {
            _selectObject(
                SelectedObject(
                    id: p.id, type: SelectionType.pathPoint, index: i),
                isCtrl);
            if (!isCtrl) {
              _draggingPathPoint = (actorId: path.actorId, pointId: p.id);
            }
            return;
          }
        }
      }
    }

    // Точки камеры кадра — в Раскадровке, в приоритете над объектами (Шаг 5)
    if (ref.read(appSectionProvider) == AppSection.board) {
      final shot = ref.read(shotControllerProvider).currentShot;
      if (shot != null) {
        for (final p in shot.cameraPoints) {
          if (_dist2D(Offset(p.x, p.y), world) < 0.3) {
            setState(() => _selectedCameraPointId = p.id);
            if (!isCtrl) {
              _draggingCameraPointId = p.id;
              _cameraPointGestureRecorded = false;
            }
            return;
          }
        }
      }
    }

    // Приборы — только во вкладке «Свет» (Шаг 5, изоляция вкладок)
    for (var i = 0;
        section == AppSection.light && i < scene.fixtures.length;
        i++) {
      final f = scene.fixtures[i];
      if (_dist2D(Offset(f.position.x, f.position.y), world) < 0.4) {
        _selectObject(
            SelectedObject(id: f.id, type: SelectionType.fixture, index: i),
            isCtrl);
        _isDraggingObject = true;
        return;
      }
    }
    // Камеры — только во вкладке «Раскадровка»
    for (var i = 0;
        section == AppSection.board && i < scene.cameras.length;
        i++) {
      final c = scene.cameras[i];
      if (_dist2D(Offset(c.position.x, c.position.y), world) < 0.35) {
        _selectObject(
            SelectedObject(id: c.id, type: SelectionType.camera, index: i),
            isCtrl);
        _isDraggingObject = true;
        return;
      }
    }
    // Актёры — только во вкладке «Мизансцена»
    for (var i = 0;
        section == AppSection.mise && i < scene.actors.length;
        i++) {
      final a = scene.actors[i];
      if (_dist2D(Offset(a.position.x, a.position.y), world) < 0.35) {
        _selectObject(
            SelectedObject(id: a.id, type: SelectionType.actor, index: i),
            isCtrl);
        _isDraggingObject = true;
        return;
      }
    }
    // Стойки — только во вкладке «Свет»
    for (var i = 0;
        section == AppSection.light && i < scene.stands.length;
        i++) {
      final s = scene.stands[i];
      if (_dist2D(Offset(s.position.x, s.position.y), world) < 0.3) {
        _selectObject(
            SelectedObject(id: s.id, type: SelectionType.stand, index: i),
            isCtrl);
        _isDraggingObject = true;
        return;
      }
    }
    // Мебель — только во вкладке «Локация»: попадание в повёрнутый прямоугольник (Этап 2)
    for (var i = 0;
        section == AppSection.location && i < scene.furniture.length;
        i++) {
      final item = scene.furniture[i];
      if (_insideFurniture(item, world)) {
        _selectObject(
            SelectedObject(id: item.id, type: SelectionType.furniture, index: i),
            isCtrl);
        _isDraggingObject = !item.locked;
        return;
      }
    }
    // Заметки (радиус 0.3 м)
    for (var i = 0; i < scene.notes.length; i++) {
      final n = scene.notes[i];
      if (_dist2D(Offset(n.position.x, n.position.y), world) < 0.3) {
        _selectObject(
            SelectedObject(id: n.id, type: SelectionType.note, index: i),
            isCtrl);
        return;
      }
    }
    // Стены — только во вкладке «Локация»: сначала концы, затем отрезок
    for (var i = 0;
        section == AppSection.location && i < scene.walls.length;
        i++) {
      final w = scene.walls[i];
      if (w.id == '__preview__') continue;
      final dStart = _dist2D(Offset(w.start.x, w.start.y), world);
      final dEnd = _dist2D(Offset(w.end.x, w.end.y), world);
      if (dStart < 0.25 || dEnd < 0.25) {
        _selectObject(
            SelectedObject(id: w.id, type: SelectionType.wall, index: i),
            isCtrl);
        if (!w.locked && !isCtrl) {
          _dragWallId = w.id;
          _dragWallIsStart = dStart <= dEnd;
        }
        return;
      }
      if (_distToSegment(
              world, Offset(w.start.x, w.start.y), Offset(w.end.x, w.end.y)) <
          0.15) {
        _selectObject(
            SelectedObject(id: w.id, type: SelectionType.wall, index: i),
            isCtrl);
        return;
      }
    }
    // Проёмы — только во вкладке «Локация» (дистанция до точки на стене < 0.2 м)
    for (var i = 0;
        section == AppSection.location && i < scene.openings.length;
        i++) {
      final o = scene.openings[i];
      Wall? wall;
      for (final w in scene.walls) {
        if (w.id == o.wallId) {
          wall = w;
          break;
        }
      }
      if (wall == null) continue;
      final len = wall.length;
      if (len < 1e-6) continue;
      final t = o.position / len;
      final ox = wall.start.x + t * (wall.end.x - wall.start.x);
      final oy = wall.start.y + t * (wall.end.y - wall.start.y);
      if (_dist2D(Offset(ox, oy), world) < 0.25) {
        _selectObject(
            SelectedObject(id: o.id, type: SelectionType.opening, index: i),
            isCtrl);
        if (!o.locked && !isCtrl) _dragOpeningId = o.id;
        return;
      }
    }
    // Ничего не нажали — снимаем выделение
    if (!isCtrl)
      ref.read(selectionControllerProvider.notifier).clearSelection();
  }

  void _selectObject(SelectedObject obj, bool isCtrl) {
    if (isCtrl) {
      ref.read(selectionControllerProvider.notifier).toggleSelection(obj);
    } else {
      ref.read(selectionControllerProvider.notifier).selectOne(obj);
    }
    setState(() {});
  }

  double _dist2D(Offset a, Offset b) => (a - b).distance;

  double _distToSegment(Offset p, Offset a, Offset b) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq < 1e-10) return (p - a).distance;
    final t = ((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq;
    final tc = t.clamp(0.0, 1.0);
    return (p - Offset(a.dx + tc * dx, a.dy + tc * dy)).distance;
  }

  /// Точка внутри повёрнутого прямоугольника мебели (Этап 2).
  bool _insideFurniture(Furniture item, Offset world) {
    final rad = item.rotation * math.pi / 180;
    final dx = world.dx - item.position.x;
    final dy = world.dy - item.position.y;
    final lx = dx * math.cos(rad) + dy * math.sin(rad);
    final ly = -dx * math.sin(rad) + dy * math.cos(rad);
    return lx.abs() <= item.size.width / 2 + 0.05 &&
        ly.abs() <= item.size.height / 2 + 0.05;
  }

  /// Инструменты маршрута в Мизансцене (Этап 4): точка / пауза / поворот.
  void _handlePathToolDown(ActiveTool tool, Offset world, SceneState scene) {
    final undo = ref.read(undoManagerProvider.notifier);
    const uuid = Uuid();
    if (tool == ActiveTool.actorPath) {
      final sel = ref.read(selectionControllerProvider).single;
      if (sel == null || sel.type != SelectionType.actor) return;
      final actorIdx = resolveSelectionIndex(scene, sel);
      if (actorIdx == null) return;
      final actor = scene.actors[actorIdx];
      final existing = scene.pathForActor(actor.id);
      final pts = <PathPoint>[...(existing?.points ?? const [])];
      if (pts.isEmpty) {
        pts.add(PathPoint(
            id: uuid.v4(), x: actor.position.x, y: actor.position.y, time: 0));
      }
      pts.add(PathPoint(id: uuid.v4(), x: world.dx, y: world.dy, time: 0));
      undo.recordActionOncePerGesture(scene);
      ref.read(sceneControllerProvider.notifier).update((s) =>
          s.upsertActorPath(
              ActorPath(actorId: actor.id, points: retimePoints(pts))));
      setState(() {});
      return;
    }
    ({ActorPath path, int index, double dist})? best;
    for (final path in scene.actorPaths) {
      for (var i = 0; i < path.points.length; i++) {
        final d =
            _dist2D(Offset(path.points[i].x, path.points[i].y), world);
        if (best == null || d < best.dist) best = (path: path, index: i, dist: d);
      }
    }
    if (best == null || best.dist > 0.4) return;
    final path = best.path;
    final pts = [...path.points];
    final i = best.index;
    if (tool == ActiveTool.pathPause) {
      pts[i] = pts[i].copyWith(pauseAfter: pts[i].pauseAfter + 1);
    } else {
      final s = sampleActorPath(path, pts[i].time);
      pts[i] = pts[i].copyWith(
          rotation: s == null ? pts[i].rotation : normalizeDeg(s.rotation));
    }
    undo.recordActionOncePerGesture(scene);
    ref.read(sceneControllerProvider.notifier).update((s) => s.upsertActorPath(
        ActorPath(actorId: path.actorId, points: retimePoints(pts))));
    ref.read(selectionControllerProvider.notifier).selectOne(SelectedObject(
        id: pts[i].id, type: SelectionType.pathPoint, index: i));
    setState(() {});
  }

  /// Перетаскивание точки маршрута с пересчётом времён.
  void _dragPathPoint(Offset world) {
    final drag = _draggingPathPoint;
    if (drag == null) return;
    final scene = ref.read(sceneControllerProvider);
    final path = scene.pathForActor(drag.actorId);
    if (path == null) return;
    final pts = [
      for (final p in path.points)
        p.id == drag.pointId ? p.copyWith(x: world.dx, y: world.dy) : p,
    ];
    ref.read(undoManagerProvider.notifier).recordActionOncePerGesture(scene);
    ref.read(sceneControllerProvider.notifier).update((s) =>
        s.upsertActorPath(
            ActorPath(actorId: drag.actorId, points: retimePoints(pts))));
    setState(() {});
  }

  /// Перетаскивание точки камеры кадра в плане (Шаг 5), один жест = одна запись.
  void _dragCameraPoint(Offset world) {
    final pointId = _draggingCameraPointId;
    if (pointId == null) return;
    final structure = ref.read(shotControllerProvider);
    final shot = structure.currentShot;
    if (shot == null) return;
    ref.read(shotControllerProvider.notifier).updateShot(
          shot.id,
          (s) => s.copyWith(cameraPoints: [
            for (final p in s.cameraPoints)
              p.id == pointId ? p.copyWith(x: world.dx, y: world.dy) : p,
          ]),
          record: !_cameraPointGestureRecorded,
        );
    _cameraPointGestureRecorded = true;
    setState(() {});
  }

  /// Drag конца стены или проёма вдоль стены (Этап 2). Снап 0.1 м, угол кратно
  /// 45° от неподвижного конца (Shift отключает ограничение угла, как в WallTool).
  void _dragWallOrOpening(Offset world) {
    final scene = ref.read(sceneControllerProvider);
    final snapped = snapToGrid(world, scene.snapStepM);
    if (_dragWallId != null) {
      final idx = scene.walls.indexWhere((w) => w.id == _dragWallId);
      if (idx < 0) return;
      final w = scene.walls[idx];
      if (w.locked) return;
      var target = snapped;
      final other = _dragWallIsStart ? w.end : w.start;
      if (!HardwareKeyboard.instance.isShiftPressed) {
        target = constrainDirection45(
            Offset(other.x, other.y), target);
      }
      final newPoint = Point(target.dx, target.dy);
      ref
          .read(undoManagerProvider.notifier)
          .recordActionOncePerGesture(scene);
      ref.read(sceneControllerProvider.notifier).update((s) {
        final i = s.walls.indexWhere((x) => x.id == _dragWallId);
        if (i < 0) return s;
        final wall = s.walls[i];
        return s.updateWallAt(
            i,
            _dragWallIsStart
                ? wall.copyWith(start: newPoint)
                : wall.copyWith(end: newPoint));
      });
      setState(() {});
      return;
    }
    if (_dragOpeningId != null) {
      final idx = scene.openings.indexWhere((o) => o.id == _dragOpeningId);
      if (idx < 0) return;
      final o = scene.openings[idx];
      if (o.locked) return;
      final wallIdx = scene.walls.indexWhere((w) => w.id == o.wallId);
      if (wallIdx < 0) return;
      final pos = openingPositionAlongWall(scene.walls[wallIdx], world, o.width);
      ref
          .read(undoManagerProvider.notifier)
          .recordActionOncePerGesture(scene);
      ref.read(sceneControllerProvider.notifier).update((s) {
        final i = s.openings.indexWhere((x) => x.id == _dragOpeningId);
        if (i < 0) return s;
        return s.updateOpeningAt(i, s.openings[i].copyWith(position: pos));
      });
      setState(() {});
    }
  }

  /// Клик калибровки подложки (Этап 2): две точки + диалог реального расстояния.
  Future<void> _handleCalibrationClick(Offset world) async {
    final points = [...ref.read(calibrationPointsProvider), world];
    ref.read(calibrationPointsProvider.notifier).state = points;
    if (points.length < 2) return;
    final dist = (points[1] - points[0]).distance;
    ref.read(calibrationPointsProvider.notifier).state = const [];
    ref.read(underlayCalibrationProvider.notifier).state = false;
    if (!mounted || dist < 0.05) return;

    final ctrl = TextEditingController();
    final real = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Калибровка подложки'),
        content: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'Вы отметили ${dist.toStringAsFixed(2)} м на плане. '
                  'Укажите настоящее расстояние между этими точками:'),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Расстояние, м',
                  suffixText: 'м',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          ElevatedButton(
            onPressed: () => Navigator.pop(
                ctx, double.tryParse(ctrl.text.replaceAll(',', '.'))),
            child: const Text('Применить'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (real == null || real <= 0 || !mounted) return;
    final sceneNow = ref.read(sceneControllerProvider);
    final newScale = calibratedBackgroundScale(
      currentScale: sceneNow.backgroundImageScale,
      distanceMeters: dist,
      realDistanceMeters: real,
    );
    ref.read(undoManagerProvider.notifier).recordAction(sceneNow);
    ref.read(sceneControllerProvider.notifier).update(
        (s) => s.copyWith(backgroundImageScale: newScale));
  }

  /// Перемещает все выбранные объекты на [delta] (мировые координаты).
  void _moveSelectedObjects(Offset delta, SceneState scene) {
    final selected = ref.read(selectionControllerProvider).selected;
    if (selected.isEmpty) return;
    // Один снимок на всё перетаскивание, до первого движения.
    ref
        .read(undoManagerProvider.notifier)
        .recordActionOncePerGesture(ref.read(sceneControllerProvider));
    ref.read(sceneControllerProvider.notifier).update((s) {
      var updated = s;
      for (final sel in selected) {
        // Разрешаем индекс по id в актуальном состоянии (AUDIT C2):
        // сохранённый sel.index мог устареть после удалений.
        final idx = resolveSelectionIndex(updated, sel);
        if (idx == null) continue;
        switch (sel.type) {
          case SelectionType.fixture:
            final f = updated.fixtures[idx];
            updated = updated.updateFixtureAt(
                idx,
                f.copyWith(
                    position: f.position.copyWith(
                        x: f.position.x + delta.dx,
                        y: f.position.y + delta.dy)));
          case SelectionType.camera:
            final c = updated.cameras[idx];
            updated = updated.updateCameraAt(
                idx,
                c.copyWith(
                    position: c.position.copyWith(
                        x: c.position.x + delta.dx,
                        y: c.position.y + delta.dy)));
          case SelectionType.actor:
            final a = updated.actors[idx];
            final newX = a.position.x + delta.dx;
            final newY = a.position.y + delta.dy;
            updated = updated.updateActorAt(
                idx, a.copyWith(position: Point(newX, newY)));
            // Перетаскивание в Мизансцене ставит точку маршрута на текущем
            // времени таймлайна (Шаг 5, замечание пользователя).
            if (ref.read(appSectionProvider) == AppSection.mise) {
              final t = ref.read(misePlaybackProvider).time;
              final path = updated.pathForActor(a.id);
              const uuid = Uuid();
              updated = updated.upsertActorPath(ActorPath(
                actorId: a.id,
                points: pointsWithActorMove(
                  path?.points ?? const [],
                  time: t,
                  x: newX,
                  y: newY,
                  startX: a.position.x,
                  startY: a.position.y,
                  startId: uuid.v4(),
                  pointId: uuid.v4(),
                ),
              ));
            }
          case SelectionType.stand:
            final st = updated.stands[idx];
            updated = updated.updateStandAt(
                idx,
                st.copyWith(
                    position: Point(
                        st.position.x + delta.dx, st.position.y + delta.dy)));
          case SelectionType.furniture:
            final item = updated.furniture[idx];
            if (!item.locked) {
              updated = updated.updateFurnitureAt(
                  idx,
                  item.copyWith(
                      position: Point(item.position.x + delta.dx,
                          item.position.y + delta.dy)));
            }
          default:
            break;
        }
      }
      return updated;
    });

    // Auto-keyframe: record position for each moved object
    final autoKf = ref.read(autoKeyframeServiceProvider);
    final updatedScene = ref.read(sceneControllerProvider);
    for (final sel in selected) {
      final idx = resolveSelectionIndex(updatedScene, sel);
      if (idx == null) continue;
      switch (sel.type) {
        case SelectionType.fixture:
          final f = updatedScene.fixtures[idx];
          autoKf.onPropertyChanged(f.id, 'position.x', f.position.x);
          autoKf.onPropertyChanged(f.id, 'position.y', f.position.y);
        case SelectionType.camera:
          final c = updatedScene.cameras[idx];
          autoKf.onPropertyChanged(c.id, 'position.x', c.position.x);
          autoKf.onPropertyChanged(c.id, 'position.y', c.position.y);
        case SelectionType.actor:
          final a = updatedScene.actors[idx];
          autoKf.onPropertyChanged(a.id, 'position.x', a.position.x);
          autoKf.onPropertyChanged(a.id, 'position.y', a.position.y);
        default:
          break;
      }
    }

    setState(() {});
  }

  /// Диспатчит событие к активному инструменту.
  void _dispatchActiveTool(
      ActiveTool activeTool, void Function(Tool tool) action) {
    Tool? tool;
    switch (activeTool) {
      case ActiveTool.select:
        return; // select обрабатывается через GestureDetector pan
      case ActiveTool.wall:
        tool = _wallTool;
      case ActiveTool.door:
        tool = _doorTool;
      case ActiveTool.window:
        tool = _windowTool;
      case ActiveTool.fixture:
        tool = _fixtureTool;
      case ActiveTool.actor:
        tool = _actorTool;
      case ActiveTool.camera:
        tool = _cameraTool;
      case ActiveTool.actorPath:
      case ActiveTool.pathPause:
      case ActiveTool.pathRotate:
        return; // обрабатываются раньше в onPointerDown (Мизансцена)
    }
    action(tool);
    setState(() {});
  }

  /// Создаёт ToolContext для инструмента измерения.
  ToolContext _buildToolContext(CanvasViewport viewport, SceneState scene) {
    final size = context.size ?? const Size(800, 600);
    return ToolContext(
      scene: scene,
      updateScene: (newScene) {
        if (newScene != scene) {
          ref
              .read(undoManagerProvider.notifier)
              .recordActionOncePerGesture(scene);
          ref.read(sceneControllerProvider.notifier).setState(newScene);
        }
        setState(() {});
      },
      canvasSize: size,
      screenToWorld: (p) => viewport.screenToWorld(p, size),
      worldToScreen: (p) => viewport.worldToScreen(p, size),
      onObjectPlaced: (objectId, objectType) {
        ref
            .read(autoKeyframeServiceProvider)
            .onObjectPlaced(objectId, objectType);
      },
    );
  }

  /// Диспатчит событие к инструменту и перерисовывает холст.
  void _dispatchToMeasurementTool(VoidCallback action, MeasurementTool tool) {
    action();
    // Проверяем, была ли добавлена аннотация через onAnnotationPlaced callback —
    // это обрабатывается внутри инструмента через updateScene.
    setState(() {});
  }

  void _onMouseHover(PointerHoverEvent event, CanvasViewport viewport) {
    final size = context.size;
    if (size != null) {
      final worldPos = viewport.screenToWorld(event.localPosition, size);
      setState(() => _cursorWorldPosition = worldPos);
      // Share cursor position with status bar via provider
      ref.read(cursorWorldPositionProvider.notifier).state = worldPos;
    }
  }

  /// Загружает фоновое изображение из файла если путь изменился.
  void _loadBackgroundImageIfNeeded(String? path) {
    if (path == _bgImagePath) return;
    _bgImagePath = path;

    if (path == null) {
      if (_bgImage != null) setState(() => _bgImage = null);
      return;
    }

    _loadImage(path);
  }

  Future<void> _loadImage(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (mounted) {
        setState(() => _bgImage = frame.image);
      }
    } catch (_) {
      if (mounted) setState(() => _bgImage = null);
    }
  }
}
