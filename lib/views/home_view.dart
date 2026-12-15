import 'dart:io';
import 'dart:typed_data';

import '../theme/app_theme.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../controllers/canvas_controller.dart';
import '../controllers/cloud_sync_provider.dart';
import '../controllers/panel_size_controller.dart';
import '../models/geometry/point.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/wall.dart';
import '../models/scene_objects/fixture.dart';
import '../models/project/script_scene.dart';
import '../services/script_import_service.dart';
import '../services/script_assembly_service.dart';
import '../services/shot_thumbnail_store.dart';
import '../services/director_pdf_exporter.dart';
import '../services/light_statement_service.dart';
import '../services/animatic_service.dart';
import '../services/catalog_service.dart';
import 'widgets/catalog_pack_section.dart';
import '../services/automation_server.dart';
import 'dialogs/animatic_export_dialog.dart';
import 'dialogs/shot_prompt_dialog.dart';
import 'dialogs/ai_agent_dialog.dart';
import 'dialogs/help_dialog.dart';
import '../services/gel_service.dart';
import '../services/calendar_exporter.dart';
import '../services/dmx_patch_exporter.dart';
import '../services/keyboard_shortcuts.dart';
import '../services/library_manager.dart';
import '../services/plan_exporter.dart';
import '../services/production_schedule.dart';
import '../services/project_serializer.dart';
import '../services/scene_controller.dart';
import '../services/self_test.dart';
import '../services/selection_controller.dart';
import '../services/shot_controller.dart';
import '../services/shot_list_exporter.dart';
import '../services/shot_list_generator.dart';
import '../services/example_project.dart';
import '../services/object_actions.dart';
import '../services/tools/furniture_tool.dart';
import '../services/location_templates.dart';
import '../services/setup_templates.dart';
import '../services/tools/snap_utils.dart';
import '../services/undo_manager.dart';
import '../services/auto_keyframe_service.dart';
import '../services/animation_engine.dart';
import '../models/animation/keyframe.dart';
import 'canvas/canvas_view.dart';
import 'dialogs/animation_export_dialog.dart';
import 'dialogs/dxf_import_dialog.dart';
import '../services/dxf_wall_converter.dart';
import 'properties/actor_properties_panel.dart';
import 'properties/camera_properties_panel.dart';
import 'properties/background_image_panel.dart';
import '../models/scene_objects/actor_pose.dart';
import '../models/scene_objects/body_block.dart';
import '../models/scene_state.dart';
import '../models/scene_objects/character_record.dart';
import '../models/scene_objects/replica.dart';
import '../services/mise_playback.dart';
import 'properties/character_properties_panel.dart';
import 'properties/fixture_properties_panel.dart';
import 'properties/furniture_properties_panel.dart';
import 'properties/stand_properties_panel.dart';
import 'properties/opening_properties_panel.dart';
import 'properties/shot_properties_panel.dart';
import 'properties/path_point_panel.dart';
import 'properties/wall_properties_panel.dart';
import '../services/fly_state.dart'
    show storyboardInsideShotProvider, selectedBodyBlockProvider;
import 'view3d/view3d_widget.dart';
import 'widgets/mise_timeline.dart';
import 'widgets/cards_sections.dart';
import 'widgets/shot_filmstrip.dart';
import 'properties/note_properties_panel.dart';
import 'widgets/onboarding_overlay.dart';
import 'widgets/split_view_panel.dart';
import 'widgets/resize_handle.dart';
import 'app_section.dart';
import 'panels/floor_selector_panel.dart';
import '../services/split_view_controller.dart';

// Provider for timeline expanded state
final _timelineExpandedProvider = StateProvider<bool>((ref) => true);

/// Стартовый экран показан, пока проект пуст и не закрыт вручную (Фаза 1).

/// Выбранный персонаж на вкладке «Персонажи» (R5, C1).
final selectedCharacterProvider = StateProvider<String?>((ref) => null);

/// Main application screen.
class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // В автоматизации онбординг не показываем: маршрут диалога перекрывал
      // бы все скрины и ломал бы детерминированность smoke-прогонов.
      if (mounted && !automationModeEnabled()) {
        showOnboardingIfNeeded(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final splitState = ref.watch(splitViewControllerProvider);
    final selection = ref.watch(selectionControllerProvider);
    ref.watch(_timelineExpandedProvider);
    final panelSizes = ref.watch(panelSizeControllerProvider);
    final section = ref.watch(appSectionProvider);
    final showLeftPanel = ref.watch(showLeftPanelProvider);
    final showRightPanelToggle = ref.watch(showRightPanelProvider);
    final showBottomPanel = ref.watch(showBottomPanelProvider);
    final viewMode = ref.watch(viewModeProvider);
    final storyboardBottomMode = ref.watch(storyboardBottomModeProvider);
    final insideShot = ref.watch(storyboardInsideShotProvider);
    final show3D = viewMode != ViewMode.plan;
    final welcomeDismissed = ref.watch(welcomeDismissedProvider);
    final layoutScene = ref.watch(sceneControllerProvider);
    final showRightPanel = selection.isSingle &&
        (section == AppSection.location ||
            section == AppSection.mise ||
            section == AppSection.board ||
            section == AppSection.setups ||
            section == AppSection.light);
    final locationIsEmpty = layoutScene.walls.isEmpty &&
        layoutScene.openings.isEmpty &&
        layoutScene.furniture.isEmpty;

    return AppKeyboardShortcuts(
      onSave: () => _saveProject(context),
      onOpen: () => _openProject(context),
      onNew: () => _newProject(context),
      onToggleMeasure: () {
        final current = ref.read(measurementToolProvider);
        if (current != null) {
          ref.read(measurementToolProvider.notifier).state = null;
        } else {
          ref.read(measurementToolProvider.notifier).state =
              createMeasurementTool(ref);
        }
      },
      onToggleSketch: () {
        final active = ref.read(sketchToolActiveProvider);
        ref.read(sketchToolActiveProvider.notifier).state = !active;
      },
      child: Scaffold(
        backgroundColor: AppTheme.canvasBackground,
        body: _ConflictSnackbarListener(
          child: Column(
            children: [
              // Menu bar
              _MenuBar(
                onOpenAiAgent: () => _openAiAgentDialog(context),
                onSave: () => _saveProject(context),
                onOpen: () => _openProject(context),
                onNew: () => _newProject(context),
                onImportDxf: () => _importDxf(context),
                onExportPlan: () => _printPlan(context),
                onExportTiled: () => _printTiledPlan(context),
                onExportDmx: () => _exportDmxPatch(context),
                onExportShots: () => _exportShotList(context),
                onExportCalendar: () => _exportCalendar(context),
                onExportAnimation: () => _exportAnimation(context),
                onShowOnboarding: () {
                  showOnboardingIfNeeded(context, forceShow: true);
                },
              ),
              // Вкладки этапов препродакшна (Этап 1 редизайна)
              const _SectionTabs(),
              const _HintBar(),
              // Toolbar
              const _Toolbar(),
              // Main body - with resizable panels
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left panel — содержимое зависит от раздела
                    if (section != AppSection.export && showLeftPanel) ...[
                      SizedBox(
                        width: panelSizes.leftPanelWidth,
                        child: _SectionLeftPanel(
                          section: section,
                          onImportDxf: () => _importDxf(context),
                          onRoomBySize: () => _showRoomBySizeDialog(context),
                          onCalibrateUnderlay: () {
                            ref
                                .read(calibrationPointsProvider.notifier)
                                .state = const [];
                            ref
                                .read(underlayCalibrationProvider.notifier)
                                .state = true;
                          },
                        ),
                      ),
                      HorizontalResizeHandle(
                        onResize: (delta) {
                          ref
                              .read(panelSizeControllerProvider.notifier)
                              .setLeftPanelWidth(
                                  panelSizes.leftPanelWidth + delta);
                        },
                      ),
                    ],
                    // Center: содержимое зависит от раздела
                    Expanded(
                      child: section == AppSection.script
                          ? const _ScriptSectionView()
                          : section == AppSection.export
                              ? _ExportSectionView(
                                  onExportDirectorPdf: () =>
                                      _exportDirectorPdf(context),
                                  onExportLightStatement: () =>
                                      _exportLightStatement(context),
                                  onExportAnimatic: () =>
                                      _openAnimaticDialog(context),
                                  onExportShotPrompt: () =>
                                      _openShotPromptDialog(context),
                                  onOpenAiAgent: () =>
                                      _openAiAgentDialog(context),
                                  onOpenHelp: () => _openHelpDialog(context),
                                  onExportPlan: () => _printPlan(context),
                                  onExportTiled: () =>
                                      _printTiledPlan(context),
                                  onExportDmx: () =>
                                      _exportDmxPatch(context),
                                  onExportShots: () =>
                                      _exportShotList(context),
                                  onExportCalendar: () =>
                                      _exportCalendar(context),
                                  onExportAnimation: () =>
                                      _exportAnimation(context),
                                )
                              : Column(
                                  children: [
                                    if (section == AppSection.location)
                                      const FloorSelectorPanel(),
                                    Expanded(
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: section ==
                                                    AppSection.characters
                                                ? const _CharacterPreview()
                                                : splitState.isActive
                                                ? const SplitViewPanel()
                                                : (show3D &&
                                                        (section ==
                                                                AppSection
                                                                    .mise ||
                                                            section ==
                                                                AppSection
                                                                    .board ||
                                                            section ==
                                                                AppSection
                                                                    .location))
                                                    ? (viewMode ==
                                                            ViewMode.both
                                                        ? const Row(children: [
                                                            Expanded(
                                                                child:
                                                                    _CanvasDropTarget(
                                                                        child:
                                                                            CanvasView())),
                                                            VerticalDivider(
                                                                width: 1,
                                                                thickness: 1,
                                                                color: Color(
                                                                    0xFF3A3A3A)),
                                                            Expanded(
                                                                child:
                                                                    View3DWidget()),
                                                          ])
                                                        : const View3DWidget())
                                                    : const _CanvasDropTarget(
                                                        child: CanvasView()),
                                          ),
                                          if (section ==
                                                  AppSection.location &&
                                              locationIsEmpty &&
                                              !show3D)
                                            _LocationEmptyState(
                                              onRoomBySize: () =>
                                                  _showRoomBySizeDialog(
                                                      context),
                                              onWallTool: () => ref
                                                  .read(activeToolProvider
                                                      .notifier)
                                                  .state = ActiveTool.wall,
                                              onImportDxf: () =>
                                                  _importDxf(context),
                                            ),
                                          if (!welcomeDismissed &&
                                              section != AppSection.script &&
                                              section != AppSection.export &&
                                              layoutScene.walls.isEmpty &&
                                              layoutScene.openings.isEmpty &&
                                              layoutScene.furniture.isEmpty &&
                                              layoutScene.actors.isEmpty &&
                                              layoutScene.fixtures.isEmpty &&
                                              layoutScene.cameras.isEmpty)
                                            Positioned.fill(
                                              child: _WelcomeOverlay(
                                                onNewProject: () => ref
                                                    .read(
                                                        welcomeDismissedProvider
                                                            .notifier)
                                                    .state = true,
                                                onOpen: () {
                                                  ref
                                                      .read(
                                                          welcomeDismissedProvider
                                                              .notifier)
                                                      .state = true;
                                                  _openProject(context);
                                                },
                                                onOpenExample: () {
                                                  final before = ref.read(
                                                      sceneControllerProvider);
                                                  ref
                                                      .read(undoManagerProvider
                                                          .notifier)
                                                      .recordAction(before);
                                                  final example =
                                                      buildExampleProject();
                                                  ref
                                                      .read(
                                                          sceneControllerProvider
                                                              .notifier)
                                                      .setState(example);
                                                  ref
                                                      .read(
                                                          shotControllerProvider
                                                              .notifier)
                                                      .loadFromJson(
                                                          buildExampleStructure(
                                                              example));
                                                  // В кадре — только его камера (Шаг 5).
                                                  // В кадре — только его камера: напрямую
                                                  // ставим снапшот кадра, без switchToShot
                                                  // (тот сохранил бы живую сцену с 3 камерами).
                                                  final firstShot = ref
                                                      .read(
                                                          shotControllerProvider)
                                                      .currentScene
                                                      ?.shots
                                                      .firstOrNull;
                                                  if (firstShot != null) {
                                                    ref
                                                        .read(
                                                            sceneControllerProvider
                                                                .notifier)
                                                        .setState(firstShot
                                                            .sceneState);
                                                  }
                                                  ref
                                                      .read(
                                                          welcomeDismissedProvider
                                                              .notifier)
                                                      .state = true;
                                                },
                                              ),
          ),
        ],
                                      ),
                                    ),
                                    const _StatusBar(),
                                    // Timeline виден только в «Мизансцене»
                                    if (section == AppSection.mise &&
                                        showBottomPanel) ...[
                                      VerticalResizeHandle(
                                        onResize: (delta) {
                                          ref
                                              .read(panelSizeControllerProvider
                                                  .notifier)
                                              .setTimelineHeight(
                                                  panelSizes.timelineHeight -
                                                      delta);
                                        },
                                      ),
                                      SizedBox(
                                        height: panelSizes.timelineHeight,
                                child: const MiseTimelineWidget(
                                  showShotBlocks: false, miseOnly: true),
                                      ),
                                    ],
                                    // Лента кадров видна только в «Раскадровке» (Шаг 2)
                                    if (section == AppSection.board &&
                                        showBottomPanel)
                                      SizedBox(
                                        height:
                                            insideShot ||
                                                    storyboardBottomMode ==
                                                        'timeline'
                                                ? 245
                                                : 148,
                                        child: const ShotFilmstrip(),
                                      ),
                                  ],
                                ),
                    ),
                    // Right panel: inspector (только в разделах с холстом)
                    if (showRightPanel && showRightPanelToggle) ...[
                      HorizontalResizeHandle(
                        onResize: (delta) {
                          ref
                              .read(panelSizeControllerProvider.notifier)
                              .setRightPanelWidth(
                                  panelSizes.rightPanelWidth - delta);
                        },
                      ),
                      SizedBox(
                        width: panelSizes.rightPanelWidth,
                        child: ClipRect(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                  minWidth: panelSizes.rightPanelWidth),
                              child: SizedBox(
                                width: panelSizes.rightPanelWidth,
                                height: MediaQuery.of(context).size.height,
                                child: SingleChildScrollView(
                                  child: _PropertiesPanel(
                                      selection: selection),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── File actions ──────────────────────────────────────────────────────────

  Future<void> _saveProject(BuildContext context) async {
    final service = ref.read(projectServiceProvider);
    try {
      if (service.currentFilePath == null) {
        final dir = await service.defaultSaveDirectory;
        final result = await FilePicker.platform.saveFile(
          dialogTitle: 'Сохранить проект',
          fileName: service.defaultFileName,
          initialDirectory: dir,
          type: FileType.custom,
          allowedExtensions: ['gpd'],
        );
        if (result == null) return;
        await service.save(filePath: result);
      } else {
        await service.save();
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка сохранения: $e');
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Проект сохранён'), duration: Duration(seconds: 2)),
      );
    }
  }

  Future<void> _openProject(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Открыть проект',
      type: FileType.custom,
      allowedExtensions: ['gpd'],
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null) return;
    try {
      await ref.read(projectServiceProvider).load(path);
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка загрузки: $e');
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Проект загружен'), duration: Duration(seconds: 2)),
      );
    }
  }

  void _newProject(BuildContext context) {
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новый проект'),
        content:
            const Text('Создать новый проект? Несохранённые изменения будут потеряны.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Создать')),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true) {
        ref.read(projectServiceProvider).newProject();
        ref.read(selectionControllerProvider.notifier).clearSelection();
        // Reset animation
        ref.read(sceneAnimationProvider.notifier).state =
            const SceneAnimation();
      }
    });
  }

  Future<void> _printPlan(BuildContext context) async {
    try {
      await ref
          .read(planExporterProvider)
          .printPlan(canvasRepaintKey, title: "Gaffer's Spark — Lighting Plan");
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка печати: $e');
    }
  }

  Future<void> _printTiledPlan(BuildContext context) async {
    final result = await showDialog<_TiledPrintConfig>(
        context: context, builder: (ctx) => const _TiledPrintDialog());
    if (result == null) return;
    try {
      await ref.read(planExporterProvider).printTiled(
            canvasRepaintKey,
            title: "Gaffer's Spark — Lighting Plan",
            tilesX: result.tilesX,
            tilesY: result.tilesY,
            paperSize: result.paperSize,
            overlapFraction: result.overlapFraction,
          );
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка тайловой печати: $e');
    }
  }

  Future<void> _exportDmxPatch(BuildContext context) async {
    final config = await showDialog<_DmxExportConfig>(
        context: context, builder: (ctx) => const _DmxExportDialog());
    if (config == null) return;
    String? path;
    switch (config.format) {
      case DmxExportFormat.csv:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'Патч DMX (CSV)',
            fileName: 'dmx_patch.csv',
            type: FileType.custom,
            allowedExtensions: ['csv']);
      case DmxExportFormat.grandMa2Xml:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'Патч DMX (grandMA2)',
            fileName: 'dmx_patch_ma2.xml',
            type: FileType.custom,
            allowedExtensions: ['xml']);
      case DmxExportFormat.grandMa3Xml:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'Патч DMX (grandMA3)',
            fileName: 'dmx_patch_ma3.xml',
            type: FileType.custom,
            allowedExtensions: ['xml']);
      case DmxExportFormat.excel:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'Патч DMX (Excel)',
            fileName: 'dmx_patch.xlsx',
            type: FileType.custom,
            allowedExtensions: ['xlsx']);
    }
    if (path == null) return;
    try {
      await ref.read(dmxPatchExporterProvider).export(path, config.format);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Патч DMX экспортирован'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка DMX: $e');
    }
  }

  Future<void> _exportShotList(BuildContext context) async {
    final config = await showDialog<_ShotListExportConfig>(
        context: context, builder: (ctx) => const _ShotListExportDialog());
    if (config == null) return;
    final generator = ref.read(shotListGeneratorProvider);
    final exporter = ref.read(shotListExporterProvider);
    final projectStructure = ref.read(shotControllerProvider);
    try {
      final entries = <ShotEntry>[];
      for (final scene in projectStructure.scenes) {
        for (final shot in scene.shots) {
          entries.add(ShotEntry(shot: shot, sceneNumber: scene.name));
        }
      }
      final document = await generator.generate(entries);
      switch (config.format) {
        case ShotListExportFormat.excel:
          final path = await FilePicker.platform.saveFile(
              dialogTitle: 'Список кадров (Excel)',
              fileName: 'shot_list.xlsx',
              type: FileType.custom,
              allowedExtensions: ['xlsx']);
          if (path == null) return;
          await exporter.exportToExcel(document, path);
        case ShotListExportFormat.pdf:
          final path = await FilePicker.platform.saveFile(
              dialogTitle: 'Список кадров (PDF)',
              fileName: 'shot_list.pdf',
              type: FileType.custom,
              allowedExtensions: ['pdf']);
          if (path == null) return;
          await exporter.exportToPdf(document, path);
        case ShotListExportFormat.batchPdf:
          final path = await FilePicker.platform.saveFile(
              dialogTitle: 'PDF-альбом кадров',
              fileName: 'shot_album.pdf',
              type: FileType.custom,
              allowedExtensions: ['pdf']);
          if (path == null) return;
          await exporter.exportBatchAlbum(document, path);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Список кадров экспортирован'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка экспорта: $e');
    }
  }

  Future<void> _importDxf(BuildContext context) async {
    final result = await showDialog<DxfImportResult>(
        context: context, builder: (ctx) => const DxfImportDialog());
    if (result == null || result.walls.isEmpty) return;
    ref.read(dxfImportApplierProvider).apply(result.walls);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Импортировано стен: ${result.walls.length}'),
          duration: const Duration(seconds: 3)));
    }
  }

  /// Диалог «Комната по размерам» (Этап 1): создаёт прямоугольную комнату
  /// из четырёх стен одним undo-действием. Полная настройка — Этап 2.
  Future<void> _showRoomBySizeDialog(BuildContext context) async {
    final lengthCtrl = TextEditingController(text: '6.0');
    final widthCtrl = TextEditingController(text: '4.0');
    final heightCtrl = TextEditingController(text: '2.7');
    final thicknessCtrl = TextEditingController(text: '0.1');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Комната по размерам'),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _roomField('Длина, м', lengthCtrl),
              _roomField('Ширина, м', widthCtrl),
              _roomField('Высота стен, м', heightCtrl),
              _roomField('Толщина стен, м', thicknessCtrl),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Создать комнату')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    double parse(TextEditingController c, double fallback) =>
        double.tryParse(c.text.trim().replaceAll(',', '.')) ?? fallback;
    final length = parse(lengthCtrl, 6).clamp(0.5, 100).toDouble();
    final width = parse(widthCtrl, 4).clamp(0.5, 100).toDouble();
    final height = parse(heightCtrl, 2.7).clamp(0.5, 20).toDouble();
    final thickness = parse(thicknessCtrl, 0.1).clamp(0.02, 2).toDouble();

    final uuid = const Uuid();
    Wall wall(Point a, Point b) => Wall(
          id: uuid.v4(),
          start: a,
          end: b,
          height: height,
          thickness: thickness,
        );
    final walls = [
      wall(const Point(0, 0), Point(length, 0)),
      wall(Point(length, 0), Point(length, width)),
      wall(Point(length, width), Point(0, width)),
      wall(Point(0, width), const Point(0, 0)),
    ];

    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update((s) {
      var updated = s;
      for (final w in walls) {
        updated = updated.addWall(w);
      }
      return updated;
    });
  }

  /// Режиссёрский PDF (Фаза 2, шаг 2.7): миниатюры из кэша 3D, планы —
  /// рендер CanvasPainter по снимкам кадров, шрифт Roboto с кириллицей.
  Future<void> _exportDirectorPdf(BuildContext context) async {
    final structure = ref.read(shotControllerProvider);
    final totalShots =
        structure.scenes.fold<int>(0, (sum, s) => sum + s.shots.length);
    if (totalShots == 0) {
      _showError(context,
          'Режиссёрский PDF: в проекте нет кадров. Сначала создайте кадры в раскадровке.');
      return;
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Режиссёрский PDF',
      fileName: 'director.pdf',
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (path == null) return;
    try {
      final store = await ref.read(shotThumbnailStoreProvider.future);
      final thumbnails = <String, Uint8List>{};
      final plans = <String, Uint8List>{};
      for (final scene in structure.scenes) {
        for (final shot in scene.shots) {
          final bytes =
              await store.load(shot.id, shotThumbnailSignature(shot));
          if (bytes != null) thumbnails[shot.id] = bytes;
          final plan = await renderShotPlanPng(shot);
          if (plan != null) plans[shot.id] = plan;
        }
      }
      final rows = buildDirectorRows(structure,
          thumbnails: thumbnails, plans: plans);
      final (regular, bold) = await loadDirectorFonts();
      final title = _currentProjectTitle();
      final bytes = await renderDirectorPdf(rows,
          projectTitle: title, regular: regular, bold: bold);
      await File(path).writeAsBytes(bytes, flush: true);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Режиссёрский PDF сохранён'),
              duration: Duration(seconds: 2)),
        );
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка режиссёрского PDF: $e');
    }
  }

  String _currentProjectTitle() {
    final filePath = ref.read(projectServiceProvider).currentFilePath;
    if (filePath == null) return 'Проект';
    return filePath
        .split(RegExp(r'[\\/]'))
        .last
        .replaceFirst(RegExp(r'\.gpd$', caseSensitive: false), '');
  }

  /// Световая ведомость по кадрам (Фаза 4, шаг 12): Excel или PDF на выбор.
  Future<void> _exportLightStatement(BuildContext context) async {
    final gels = await ref.read(gelsLibraryProvider.future);
    final rows = buildLightStatementRows(
      ref.read(shotControllerProvider),
      gelsById: {for (final g in gels) g.id: g},
    );
    if (rows.isEmpty) {
      _showError(context,
          'Световая ведомость: в кадрах проекта нет приборов. Добавьте приборы на вкладке «Свет».');
      return;
    }
    if (!context.mounted) return;
    final format = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Световая ведомость по кадрам'),
        content: Text('Строк: ${rows.length} (прибор × кадр). Формат файла:'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Отмена')),
          OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop('xlsx'),
              child: const Text('Excel')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop('pdf'),
              child: const Text('PDF')),
        ],
      ),
    );
    if (format == null || !context.mounted) return;
    final isPdf = format == 'pdf';
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Световая ведомость по кадрам',
      fileName: isPdf ? 'light-statement.pdf' : 'light-statement.xlsx',
      type: FileType.custom,
      allowedExtensions: [format],
    );
    if (path == null) return;
    try {
      if (isPdf) {
        final bytes = await buildLightStatementPdf(rows,
            projectTitle: _currentProjectTitle());
        await File(path).writeAsBytes(bytes, flush: true);
      } else {
        await exportLightStatementToExcel(rows, path);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Световая ведомость сохранена'),
              duration: Duration(seconds: 2)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        _showError(context, 'Ошибка световой ведомости: $e');
      }
    }
  }

  Future<void> _openAnimaticDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) =>
          const AnimaticExportDialog(initialScope: AnimaticScope.project),
    );
  }

  Future<void> _openShotPromptDialog(BuildContext context) async {
    final structure = ref.read(shotControllerProvider);
    final shotId = structure.currentShot?.id ??
        structure.scenes
            .where((s) => s.shots.isNotEmpty)
            .firstOrNull
            ?.shots
            .firstOrNull
            ?.id;
    if (shotId == null) {
      _showError(context,
          'Промпт для нейросети: в проекте нет кадров. Сначала создайте кадры в раскадровке.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => ShotPromptDialog(initialShotId: shotId),
    );
  }

  Future<void> _openAiAgentDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const AiAgentDialog(),
    );
  }

  Future<void> _openHelpDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const HelpDialog(),
    );
  }

  Future<void> _exportAnimation(BuildContext context) async {
    await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const AnimationExportDialog());
  }

  Future<void> _exportCalendar(BuildContext context) async {
    final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Расписание (.ics)',
        fileName: 'schedule.ics',
        type: FileType.custom,
        allowedExtensions: ['ics']);
    if (path == null) return;
    try {
      final schedule = ref.read(productionScheduleProvider);
      await ref.read(calendarExporterProvider).saveICSFile(schedule, path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Расписание экспортировано'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Ошибка: $e');
    }
  }

  void _showError(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
        backgroundColor: Colors.red.shade900));
  }
}

// ── Canvas drop target ────────────────────────────────────────────────────

class _CanvasDropTarget extends ConsumerWidget {
  final Widget child;
  const _CanvasDropTarget({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DragTarget<FixtureLibraryEntry>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final localPos = box.globalToLocal(details.offset);
        final viewport = ref.read(canvasControllerProvider);
        final size = box.size;
        final world = viewport.screenToWorld(localPos, size);

        const snap = 0.1;
        final wx = (world.dx / snap).round() * snap;
        final wy = (world.dy / snap).round() * snap;

        const uuid = Uuid();
        final entry = details.data;
        final fixture = Fixture(
          id: uuid.v4(),
          model: entry.model,
          manufacturer: entry.manufacturer,
          position: Point3D(wx, wy, 3.0),
          photometricData: entry.photometricData,
        );
        final before = ref.read(sceneControllerProvider);
        ref.read(undoManagerProvider.notifier).recordAction(before);
        ref
            .read(sceneControllerProvider.notifier)
            .update((s) => s.addFixture(fixture));
        // Auto-keyframe: create default track if no tracks exist
        ref
            .read(autoKeyframeServiceProvider)
            .onObjectPlaced(fixture.id, 'fixture');
      },
      builder: (context, candidateData, rejectedData) {
        final isHovering = candidateData.isNotEmpty;
        return Stack(
          children: [
            child,
            if (isHovering)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border:
                          Border.all(color: const Color(0xFFFFD54F), width: 2),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ── Menu bar ──────────────────────────────────────────────────────────────

class _MenuBar extends ConsumerWidget {
  final VoidCallback onOpenAiAgent;
  final VoidCallback onSave;
  final VoidCallback onOpen;
  final VoidCallback onNew;
  final VoidCallback onImportDxf;
  final VoidCallback onExportPlan;
  final VoidCallback onExportTiled;
  final VoidCallback onExportDmx;
  final VoidCallback onExportShots;
  final VoidCallback onExportCalendar;
  final VoidCallback onExportAnimation;
  final VoidCallback onShowOnboarding;

  const _MenuBar({
    required this.onOpenAiAgent,
    required this.onSave,
    required this.onOpen,
    required this.onNew,
    required this.onImportDxf,
    required this.onExportPlan,
    required this.onExportTiled,
    required this.onExportDmx,
    required this.onExportShots,
    required this.onExportCalendar,
    required this.onExportAnimation,
    required this.onShowOnboarding,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const style = TextStyle(fontSize: 12, color: Color(0xFFCCCCCC));

    Widget menuBtn(String label, List<PopupMenuEntry<String>> items,
        void Function(String) onSelected) {
      return PopupMenuButton<String>(
        onSelected: onSelected,
        itemBuilder: (_) => items,
        offset: const Offset(0, 28),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(label, style: style),
        ),
      );
    }

    return Container(
      height: 30,
      color: AppTheme.surface,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Image.asset('assets/branding/logo.png', height: 26, fit: BoxFit.contain),
          const SizedBox(width: 7),
          const Text("Gaffer's Spark",
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppTheme.primary)),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'ИИ-агент',
            icon: const Icon(Icons.auto_awesome_outlined,
                size: 16, color: AppTheme.primaryBright),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onOpenAiAgent,
          ),
          const SizedBox(width: 10),
          // File menu
          menuBtn('Файл', [
            const PopupMenuItem(value: 'new', child: Text('Новый  Ctrl+N')),
            const PopupMenuItem(value: 'open', child: Text('Открыть…  Ctrl+O')),
            const PopupMenuItem(value: 'save', child: Text('Сохранить  Ctrl+S')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'import_dxf', child: Text('Импорт DXF…')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'export_plan', child: Text('План (PNG/PDF)…')),
            const PopupMenuItem(
                value: 'export_tiled', child: Text('Тайловый план…')),
            const PopupMenuItem(value: 'export_dmx', child: Text('Патч DMX…')),
            const PopupMenuItem(
                value: 'export_shots', child: Text('Список кадров…')),
            const PopupMenuItem(
                value: 'export_calendar', child: Text('Расписание (.ics)…')),
            const PopupMenuItem(
                value: 'export_animation', child: Text('Анимация (MP4)…')),
          ], (v) {
            switch (v) {
              case 'new':
                onNew();
              case 'open':
                onOpen();
              case 'save':
                onSave();
              case 'import_dxf':
                onImportDxf();
              case 'export_plan':
                onExportPlan();
              case 'export_tiled':
                onExportTiled();
              case 'export_dmx':
                onExportDmx();
              case 'export_shots':
                onExportShots();
              case 'export_calendar':
                onExportCalendar();
              case 'export_animation':
                onExportAnimation();
            }
          }),
          // Edit menu
          menuBtn('Правка', [
            PopupMenuItem(
                value: 'undo',
                enabled: ref.watch(undoManagerProvider).canUndo,
                child: const Text('Отменить  Ctrl+Z')),
            PopupMenuItem(
                value: 'redo',
                enabled: ref.watch(undoManagerProvider).canRedo,
                child: const Text('Повторить  Ctrl+Y')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'deselect', child: Text('Снять выделение')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'delete', child: Text('Удалить  Delete')),
          ], (v) {
            switch (v) {
              case 'undo':
                ref.read(undoManagerProvider.notifier).undo();
              case 'redo':
                ref.read(undoManagerProvider.notifier).redo();
              case 'deselect':
                ref.read(selectionControllerProvider.notifier).clearSelection();
            }
          }),
          // View menu
          menuBtn('Вид', [
            PopupMenuItem(
                value: 'view3d',
                child: Text(
                    '${ref.watch(viewModeProvider) != ViewMode.plan ? '✓ ' : ''}3D-вид  F4')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'zoom_reset', child: Text('Сбросить масштаб  0')),
            const PopupMenuItem(value: 'zoom_in', child: Text('Увеличить  +')),
            const PopupMenuItem(value: 'zoom_out', child: Text('Уменьшить  -')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'split', child: Text('Сравнить сцены')),
          ], (v) {
            switch (v) {
              case 'view3d':
                ref.read(viewModeProvider.notifier).state =
                    nextViewModeOnF4(ref.read(viewModeProvider));
              case 'zoom_reset':
                ref.read(canvasControllerProvider.notifier).resetZoom();
              case 'zoom_in':
                ref
                    .read(canvasControllerProvider.notifier)
                    .setZoom(ref.read(canvasControllerProvider).zoom * 1.25);
              case 'zoom_out':
                ref
                    .read(canvasControllerProvider.notifier)
                    .setZoom(ref.read(canvasControllerProvider).zoom * 0.8);
              case 'split':
                ref.read(splitViewControllerProvider.notifier).toggle();
            }
          }),
          // Tools menu
          menuBtn('Инструменты', [
            const PopupMenuItem(value: 'select', child: Text('Выделение  V')),
            const PopupMenuItem(value: 'wall', child: Text('Стена  W')),
            const PopupMenuItem(value: 'door', child: Text('Дверь  D')),
            const PopupMenuItem(value: 'window', child: Text('Окно  O')),
            const PopupMenuItem(value: 'fixture', child: Text('Прибор  F')),
            const PopupMenuItem(value: 'actor', child: Text('Актёр  A')),
            const PopupMenuItem(value: 'camera', child: Text('Камера  C')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'measure', child: Text('Измерение  M')),
            const PopupMenuItem(value: 'sketch', child: Text('Эскиз  S')),
            const PopupMenuItem(value: 'note', child: Text('Заметка  N')),
          ], (v) {
            switch (v) {
              case 'select':
                ref.read(activeToolProvider.notifier).state = ActiveTool.select;
              case 'wall':
                ref.read(activeToolProvider.notifier).state = ActiveTool.wall;
              case 'door':
                ref.read(activeToolProvider.notifier).state = ActiveTool.door;
              case 'window':
                ref.read(activeToolProvider.notifier).state = ActiveTool.window;
              case 'fixture':
                ref.read(activeToolProvider.notifier).state =
                    ActiveTool.fixture;
              case 'actor':
                ref.read(activeToolProvider.notifier).state = ActiveTool.actor;
              case 'camera':
                ref.read(activeToolProvider.notifier).state = ActiveTool.camera;
              case 'measure':
                final cur = ref.read(measurementToolProvider);
                ref.read(measurementToolProvider.notifier).state =
                    cur != null ? null : createMeasurementTool(ref);
              case 'sketch':
                ref.read(sketchToolActiveProvider.notifier).state =
                    !ref.read(sketchToolActiveProvider);
              case 'note':
                ref.read(noteToolActiveProvider.notifier).state =
                    !ref.read(noteToolActiveProvider);
            }
          }),
          // Help menu
          menuBtn('Справка', [
            const PopupMenuItem(value: 'onboarding', child: Text('Обучение…')),
            PopupMenuItem(
                value: 'diagnostics',
                child: Text(
                    '${ref.watch(showDiagnosticsProvider) ? '✓ ' : ''}Диагностика 3D')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                enabled: false,
                child: Text('Синхронизация: в разработке')),
            const PopupMenuItem(
                enabled: false,
                child: Text('Монитор откалиброван')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'about', child: Text("О программе Gaffer's Spark")),
          ], (v) {
            switch (v) {
              case 'onboarding':
                onShowOnboarding();
              case 'diagnostics':
                ref.read(showDiagnosticsProvider.notifier).state =
                    !ref.read(showDiagnosticsProvider);
              case 'about':
                showAboutDialog(
                    context: context,
                    applicationName: "Gaffer's Spark",
                    applicationVersion: '1.0.0',
                    applicationLegalese: 'Редактор схем освещения для кино и ТВ');
            }
          }),
          const Spacer(),
        ],
      ),
    );
  }
}

// ── Toolbar ───────────────────────────────────────────────────────────────

/// Сегментная кнопка переключателя вида «План | 3D | Оба» (Фаза 1).
Widget _viewSeg(String label, ViewMode mode, ViewMode current, WidgetRef ref) {
  final active = mode == current;
  return Tooltip(
    message: switch (mode) {
      ViewMode.plan => 'Только план (F4)',
      ViewMode.view3d => 'Только 3D (F4)',
      ViewMode.both => 'План и 3D рядом',
    },
    child: InkWell(
      onTap: () => ref.read(viewModeProvider.notifier).state = mode,
      child: Container(
        width: 46,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0x332E7CC2) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                color: active
                    ? const Color(0xFFFFD9A0)
                    : const Color(0xFFC9C9C9))),
      ),
    ),
  );
}

class _Toolbar extends ConsumerWidget {
  const _Toolbar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(appSectionProvider);
    final activeTool = ref.watch(activeToolProvider);
    final undoState = ref.watch(undoManagerProvider);
    final isMeasuring = ref.watch(measurementToolProvider) != null;
    final isSketchActive = ref.watch(sketchToolActiveProvider);
    final isNoteActive = ref.watch(noteToolActiveProvider);
    final furnitureTool = ref.watch(furnitureToolProvider);
    final selection = ref.watch(selectionControllerProvider);
    final viewMode = ref.watch(viewModeProvider);
    final splitState = ref.watch(splitViewControllerProvider);

    void setTool(ActiveTool tool) {
      ref.read(activeToolProvider.notifier).state = tool;
      ref.read(measurementToolProvider.notifier).state = null;
      ref.read(noteToolActiveProvider.notifier).state = false;
      ref.read(sketchToolActiveProvider.notifier).state = false;
      ref.read(furnitureToolProvider.notifier).state = null;
    }

    final primary = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.secondary;

    Widget toolBtn(IconData icon, String label, ActiveTool tool) {
      final isActive = activeTool == tool &&
          !isMeasuring &&
          !isSketchActive &&
          !isNoteActive &&
          furnitureTool == null;
      final color = isActive ? primary : AppTheme.textSecondary;
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: () => setTool(tool),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isActive
                  ? primary.withValues(alpha: 0.2)
                  : Colors.transparent,
              border: Border(
                bottom: BorderSide(
                    color: isActive ? primary : Colors.transparent, width: 2),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: color),
          ),
        ),
      );
    }

    Widget toggleBtn(
        IconData icon, String label, bool isActive, VoidCallback onTap) {
      final color = isActive ? secondary : AppTheme.textSecondary;
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            color:
                isActive ? color.withValues(alpha: 0.15) : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: color),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      height: 40,
      color: AppTheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
          if (section != AppSection.script &&
              section != AppSection.export)
            toolBtn(Icons.open_with, 'Выделение (V)', ActiveTool.select),
          if (section == AppSection.location)
            toolBtn(Icons.straighten, 'Стена (W)', ActiveTool.wall),
          if (section == AppSection.location)
            toolBtn(
                Icons.door_front_door_outlined, 'Дверь (D)', ActiveTool.door),
          if (section == AppSection.location)
            toolBtn(
                Icons.window_outlined, 'Окно (O)', ActiveTool.window),
          if (section == AppSection.location)
            PopupMenuButton<(String, double, double, double)>(
              tooltip: furnitureTool == null
                  ? 'Мебель'
                  : 'Мебель: ${furnitureTool.furnitureName}',
              onSelected: (preset) {
                ref.read(activeToolProvider.notifier).state =
                    ActiveTool.select;
                ref.read(measurementToolProvider.notifier).state = null;
                ref.read(noteToolActiveProvider.notifier).state = false;
                ref.read(sketchToolActiveProvider.notifier).state = false;
                ref.read(furnitureToolProvider.notifier).state =
                    FurnitureTool(
                  furnitureName: preset.$1,
                  widthM: preset.$2,
                  depthM: preset.$3,
                  objectHeightM: preset.$4,
                );
              },
              itemBuilder: (ctx) => [
                for (final p in FurnitureTool.presets)
                  PopupMenuItem(
                    value: p,
                    child: Text(
                        '${p.$1} · ${p.$2.toStringAsFixed(2)}×${p.$3.toStringAsFixed(2)} м'),
                  ),
              ],
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: furnitureTool != null
                      ? primary.withValues(alpha: 0.2)
                      : Colors.transparent,
                  border: Border(
                    bottom: BorderSide(
                      color: furnitureTool != null
                          ? primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.chair_outlined,
                    size: 18,
                    color: furnitureTool != null
                        ? primary
                        : const Color(0xFFC9C9C9)),
              ),
            ),
          if (section == AppSection.light || section == AppSection.setups)
            toolBtn(
                Icons.lightbulb_outline, 'Прибор (F)', ActiveTool.fixture),
          if (section == AppSection.mise)
            toolBtn(Icons.person_outline, 'Актёр (A)', ActiveTool.actor),
          if (section == AppSection.mise)
            toolBtn(Icons.route, 'Путь актёра (P)', ActiveTool.actorPath),
          if (section == AppSection.mise)
            toolBtn(Icons.pause_circle_outline, 'Пауза в пути — клик по точке',
                ActiveTool.pathPause),
          if (section == AppSection.mise)
            toolBtn(Icons.rotate_right, 'Поворот в точке пути',
                ActiveTool.pathRotate),
          if (section == AppSection.board)
            toolBtn(
                Icons.camera_alt_outlined, 'Камера (C)', ActiveTool.camera),
          if (section == AppSection.location)
            Container(
                width: 1,
                height: 24,
                color: const Color(0xFF38332A),
                margin: const EdgeInsets.symmetric(horizontal: 6)),
          if (section == AppSection.location)
            toggleBtn(Icons.square_foot_outlined, 'Измерение (M)', isMeasuring,
                () {
              if (isMeasuring) {
                ref.read(measurementToolProvider.notifier).state = null;
              } else {
                ref.read(measurementToolProvider.notifier).state =
                    createMeasurementTool(ref);
              }
            }),
          if (section == AppSection.location)
            toggleBtn(Icons.edit_outlined, 'Эскиз (S)', isSketchActive, () {
              ref.read(sketchToolActiveProvider.notifier).state =
                  !isSketchActive;
            }),
          if (section == AppSection.location)
            toggleBtn(Icons.sticky_note_2_outlined, 'Заметка (N)',
                isNoteActive, () {
              ref.read(noteToolActiveProvider.notifier).state = !isNoteActive;
            }),
          Container(
              width: 1,
              height: 24,
              color: const Color(0xFF38332A),
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          if (undoState.canUndo)
            Tooltip(
              message: 'Отменить  Ctrl+Z',
              child: IconButton(
                icon: const Icon(Icons.undo, size: 18),
                onPressed: () =>
                    ref.read(undoManagerProvider.notifier).undo(),
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          if (undoState.canRedo)
            Tooltip(
              message: 'Повторить  Ctrl+Y',
              child: IconButton(
                icon: const Icon(Icons.redo, size: 18),
                onPressed: () =>
                    ref.read(undoManagerProvider.notifier).redo(),
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          if (section != AppSection.script && section != AppSection.export)
            Tooltip(
              message: 'Дублировать выделение  Ctrl+D',
              child: IconButton(
                onPressed: selection.isEmpty
                    ? null
                    : () {
                        final current =
                            ref.read(sceneControllerProvider);
                        final (nextScene, copies) =
                            duplicateSelectedObjects(
                                current, selection.selected);
                        if (copies.isEmpty) return;
                        ref
                            .read(undoManagerProvider.notifier)
                            .recordAction(current);
                        ref
                            .read(sceneControllerProvider.notifier)
                            .setState(nextScene);
                        ref
                            .read(
                                selectionControllerProvider.notifier)
                            .selectMultiple(copies);
                      },
                icon: const Icon(Icons.copy, size: 18),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          if (selection.isMulti)
            Tooltip(
              message: 'Выровнять выделенные по первому (вертикально)',
              child: IconButton(
                onPressed: () {
                  final current = ref.read(sceneControllerProvider);
                  ref
                      .read(undoManagerProvider.notifier)
                      .recordAction(current);
                  ref.read(sceneControllerProvider.notifier).setState(
                        alignSelectedObjects(current, selection.selected,
                            alignX: true),
                      );
                },
                icon: const Icon(Icons.align_horizontal_left, size: 18),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          if (selection.isMulti)
            Tooltip(
              message: 'Выровнять выделенные по первому (горизонтально)',
              child: IconButton(
                onPressed: () {
                  final current = ref.read(sceneControllerProvider);
                  ref
                      .read(undoManagerProvider.notifier)
                      .recordAction(current);
                  ref.read(sceneControllerProvider.notifier).setState(
                        alignSelectedObjects(current, selection.selected,
                            alignX: false),
                      );
                },
                icon: const Icon(Icons.align_vertical_top, size: 18),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          const SizedBox(width: 24),
          Container(
              width: 1,
              height: 24,
              color: const Color(0xFF38332A),
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          if (section == AppSection.location ||
              section == AppSection.mise ||
              section == AppSection.board)
            // Переключатель вида: План | 3D | Оба
            Container(
              height: 30,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF38332A)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _viewSeg('План', ViewMode.plan, viewMode, ref),
                  _viewSeg('3D', ViewMode.view3d, viewMode, ref),
                  _viewSeg('Оба', ViewMode.both, viewMode, ref),
                ],
              ),
            ),
          if (section != AppSection.export)
            TextButton.icon(
              onPressed: () {
                final next = AppSection.values[section.index + 1];
                ref.read(appSectionProvider.notifier).state = next;
              },
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: Text(
                  'Далее: ${AppSection.values[section.index + 1].label}',
                  style: const TextStyle(fontSize: 12.5)),
              style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
            ),
          // Масштаб НЕ дублируем здесь: единственный индикатор — в статус-строке.
          Tooltip(
            message: 'Вписать вид (0)',
            child: IconButton(
              icon: const Icon(Icons.fit_screen, size: 16),
              onPressed: () =>
                  ref.read(canvasControllerProvider.notifier).resetZoom(),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
            ),
          ),
          if (section == AppSection.board || section == AppSection.light) ...[
            Container(
                width: 1,
                height: 24,
                color: const Color(0xFF38332A),
                margin: const EdgeInsets.symmetric(horizontal: 6)),
            Tooltip(
              message: 'Сравнить сцены',
              child: IconButton(
                onPressed: () =>
                    ref.read(splitViewControllerProvider.notifier).toggle(),
                icon: Icon(Icons.compare,
                    size: 18, color: splitState.isActive ? primary : null),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
          ],
        ),
      ),
    );
  }
}

// ── Library panel ─────────────────────────────────────────────────────────

class _LibraryPanel extends ConsumerStatefulWidget {
  const _LibraryPanel();

  @override
  ConsumerState<_LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends ConsumerState<_LibraryPanel> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(fixturesLibraryProvider);

    return Column(
      children: [
        // Search bar
        Padding(
          padding: const EdgeInsets.all(6),
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              hintText: 'Поиск приборов…',
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 16),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 14),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      })
                  : null,
            ),
            onChanged: (v) => setState(() => _query = v.toLowerCase()),
          ),
        ),
        // Fixture list
        Expanded(
          child: library.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
                child: Text('Ошибка: $e', style: const TextStyle(fontSize: 11))),
            data: (entries) {
              final filtered = _query.isEmpty
                  ? entries
                  : entries
                      .where((e) =>
                          e.model.toLowerCase().contains(_query) ||
                          e.manufacturer.toLowerCase().contains(_query))
                      .toList();

              // Group by manufacturer
              final groups = <String, List<FixtureLibraryEntry>>{};
              for (final e in filtered) {
                groups.putIfAbsent(e.manufacturer, () => []).add(e);
              }

              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final mfr in groups.keys)
                    _FixtureGroup(manufacturer: mfr, entries: groups[mfr]!),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FixtureGroup extends StatefulWidget {
  final String manufacturer;
  final List<FixtureLibraryEntry> entries;

  const _FixtureGroup({required this.manufacturer, required this.entries});

  @override
  State<_FixtureGroup> createState() => _FixtureGroupState();
}

class _FixtureGroupState extends State<_FixtureGroup> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            color: const Color(0xFF1E1E1E),
            child: Row(
              children: [
                Icon(_expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 14, color: Colors.white38),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(widget.manufacturer,
                      style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white54,
                          fontWeight: FontWeight.w600)),
                ),
                Text('${widget.entries.length}',
                    style:
                        const TextStyle(fontSize: 10, color: Colors.white24)),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final entry in widget.entries) _FixtureItem(entry: entry),
      ],
    );
  }
}

class _FixtureItem extends StatelessWidget {
  final FixtureLibraryEntry entry;
  const _FixtureItem({required this.entry});

  @override
  Widget build(BuildContext context) {
    return Draggable<FixtureLibraryEntry>(
      data: entry,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFFB454),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(entry.model,
              style: const TextStyle(fontSize: 11, color: Colors.white)),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.4,
        child: _buildTile(),
      ),
      child: _buildTile(),
    );
  }

  Widget _buildTile() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: const Color(0xFF38332A)))),
      child: Row(
        children: [
          const Icon(Icons.lightbulb_outline,
              size: 12, color: Color(0xFFFFD54F)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.model,
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white70)),
                if (entry.photometricData.lumens > 0)
                  Text('${entry.photometricData.lumens.round()} lm',
                      style:
                          const TextStyle(fontSize: 9, color: Colors.white38)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Scene navigator ───────────────────────────────────────────────────────

class _SceneNavigator extends ConsumerWidget {
  const _SceneNavigator();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(shotControllerProvider);
    final currentShotId = project.currentShotId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Container(
          height: 28,
          color: const Color(0xFF1A1A1A),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              const Icon(Icons.movie_filter_outlined,
                  size: 12, color: Colors.white38),
              const SizedBox(width: 4),
              const Text('Сцены',
                  style: TextStyle(
                      fontSize: 10,
                      color: Colors.white38,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8)),
              const Spacer(),
              InkWell(
                onTap: () => ref
                    .read(shotControllerProvider.notifier)
                    .addScene('Сцена ${project.scenes.length + 1}'),
                child: const Icon(Icons.add, size: 14, color: Colors.white38),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final scene in project.scenes) ...[
                _SceneRow(scene: scene),
                for (final shot in scene.shots)
                  _ShotRow(
                    shot: shot,
                    sceneId: scene.id,
                    isActive: shot.id == currentShotId,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SceneRow extends ConsumerWidget {
  final dynamic scene;
  const _SceneRow({required this.scene});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      onSecondaryTap: () => _showContextMenu(context, ref),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        color: const Color(0xFF1E1E1E),
        child: Row(
          children: [
            const Icon(Icons.folder_outlined, size: 12, color: Colors.white38),
            const SizedBox(width: 4),
            Expanded(
              child: Text(scene.name,
                  style: const TextStyle(
                      fontSize: 10,
                      color: Colors.white54,
                      fontWeight: FontWeight.w500)),
            ),
            InkWell(
              onTap: () {
                // First switch to this scene, then add a shot
                ref
                    .read(shotControllerProvider.notifier)
                    .switchToScene(scene.id);
                ref
                    .read(shotControllerProvider.notifier)
                    .addShot(number: '${scene.shots.length + 1}');
              },
              child: const Icon(Icons.add, size: 12, color: Colors.white24),
            ),
          ],
        ),
      ),
    );
  }

  void _showContextMenu(BuildContext context, WidgetRef ref) {
    final ctrl = TextEditingController(text: scene.name);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать сцену'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (ctrl.text.trim().isNotEmpty) {
                ref
                    .read(shotControllerProvider.notifier)
                    .renameScene(scene.id, ctrl.text.trim());
              }
            },
            child: const Text('Переименовать'),
          ),
        ],
      ),
    );
  }
}

class _ShotRow extends ConsumerWidget {
  final dynamic shot;
  final String sceneId;
  final bool isActive;

  const _ShotRow(
      {required this.shot, required this.sceneId, required this.isActive});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primary = Theme.of(context).colorScheme.primary;
    // Show shot number + description (Shot has .number, not .name)
    final label =
        shot.description != null && (shot.description as String).isNotEmpty
            ? 'Shot ${shot.number} — ${shot.description}'
            : 'Shot ${shot.number}';
    return InkWell(
      onTap: () {
        ref.read(shotControllerProvider.notifier).switchToShot(shot.id);
        // Also load animation from the shot
        if (shot.animation != null) {
          ref.read(sceneAnimationProvider.notifier).state = shot.animation;
        }
      },
      child: Container(
        padding: const EdgeInsets.only(left: 20, right: 8, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color:
              isActive ? primary.withValues(alpha: 0.15) : Colors.transparent,
          border: isActive
              ? Border(left: BorderSide(color: primary, width: 2))
              : null,
        ),
        child: Row(
          children: [
            const Icon(Icons.movie_outlined, size: 11, color: Colors.white24),
            const SizedBox(width: 4),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 10, color: isActive ? primary : Colors.white38),
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Status bar ────────────────────────────────────────────────────────────

/// Диалог самопроверки при запуске: список проверок и повторный запуск.
Future<void> _showSelfTestDialog(BuildContext context, WidgetRef ref) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Проверка при запуске'),
      content: SizedBox(
        width: 460,
        child: Consumer(
          builder: (ctx2, ref2, _) {
            final selfTest = ref2.watch(startupSelfTestProvider);
            return selfTest.when(
              data: (results) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final r in results)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                              r.ok
                                  ? Icons.check_circle
                                  : Icons.error_outline,
                              size: 18,
                              color: r.ok
                                  ? const Color(0xFF7DD87D)
                                  : const Color(0xFFFF8A80)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.name,
                                    style: const TextStyle(fontSize: 13)),
                                Text(r.detail,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF9E9E9E))),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text('Не удалось выполнить проверку: $e'),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => ref.invalidate(startupSelfTestProvider),
          child: const Text('Повторить'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
}

class _StatusBar extends ConsumerWidget {
  const _StatusBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cursorPos = ref.watch(cursorWorldPositionProvider);
    final viewport = ref.watch(canvasControllerProvider);

    return Container(
      height: 24,
      color: const Color(0xFF252525),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (cursorPos != null) ...[
            const Icon(Icons.my_location, size: 11, color: Color(0xFF666666)),
            const SizedBox(width: 4),
            Text(
              'X: ${cursorPos.dx.toStringAsFixed(2)}  '
              'Y: ${cursorPos.dy.toStringAsFixed(2)} m',
              style: const TextStyle(
                  fontSize: 10,
                  color: Color(0xFF888888),
                  fontFamily: 'monospace'),
            ),
          ],
          const Spacer(),
          // Самопроверка при запуске: индикатор и диалог по клику.
          Builder(builder: (ctx) {
            final selfTest = ref.watch(startupSelfTestProvider);
            final (label, color) = selfTest.when(
              data: (results) {
                final failed =
                    results.where((r) => !r.ok).length;
                return failed == 0
                    ? ('Самопроверка OK (${results.length})',
                        const Color(0xFF7DD87D))
                    : ('Самопроверка: ошибок $failed из ${results.length}',
                        const Color(0xFFFFD54F));
              },
              loading: () => ('Проверка при запуске…', const Color(0xFF888888)),
              error: (e, _) =>
                  ('Самопроверка недоступна', const Color(0xFFFF8A80)),
            );
            return InkWell(
              onTap: () => _showSelfTestDialog(ctx, ref),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                        label.startsWith('Самопроверка OK')
                            ? Icons.verified_user
                            : Icons.health_and_safety_outlined,
                        size: 12,
                        color: color),
                    const SizedBox(width: 4),
                    Text(label,
                        style: TextStyle(fontSize: 10, color: color)),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(width: 8),
          Text(
            'Масштаб: ${(viewport.zoom * 100).round()}%',
            style: const TextStyle(fontSize: 10, color: Color(0xFF666666)),
          ),
        ],
      ),
    );
  }
}

// ── Properties panel (inspector) ──────────────────────────────────────────

class _PropertiesPanel extends ConsumerWidget {
  final SelectionState selection;
  const _PropertiesPanel({required this.selection});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final isSketchActive = ref.watch(sketchToolActiveProvider);
    final isBoard = ref.watch(appSectionProvider) == AppSection.board;
    final isCharacters =
        ref.watch(appSectionProvider) == AppSection.characters;
    final selectedCharId = ref.watch(selectedCharacterProvider);
    final boardShotId = ref.watch(shotControllerProvider).currentShotId;

    if (isSketchActive) return const SizedBox.shrink();

    Widget? panel;

    if (selection.isSingle) {
      // Индекс мог устареть — разрешаем объект по id (AUDIT C2). Если
      // объекта с этим id в сцене больше нет, панель не показываем.
      final resolved = resolveSelection(scene, selection.selected);
      final obj = resolved.length == 1 ? resolved.single : null;
      if (obj != null) {
        switch (obj.type) {
          case SelectionType.wall:
            panel = WallPropertiesPanel(wallIndex: obj.index);
          case SelectionType.opening:
            panel = OpeningPropertiesPanel(openingIndex: obj.index);
          case SelectionType.fixture:
            panel = FixturePropertiesPanel(fixtureIndex: obj.index);
          case SelectionType.actor:
            panel = ActorPropertiesPanel(actorIndex: obj.index);
          case SelectionType.camera:
            panel = CameraPropertiesPanel(cameraIndex: obj.index);
          case SelectionType.note:
            panel = NotePropertiesPanel(noteIndex: obj.index);
          case SelectionType.furniture:
            panel = FurniturePropertiesPanel(furnitureIndex: obj.index);
          case SelectionType.stand:
            panel = StandPropertiesPanel(standIndex: obj.index);
          case SelectionType.pathPoint:
            final path = scene.actorPaths
                .where((p) => p.points.any((pt) => pt.id == obj.id))
                .firstOrNull;
            if (path != null) {
              panel = PathPointPropertiesPanel(
                  actorId: path.actorId, pointId: obj.id);
            }
        }
      }
    }

    if (panel == null && isCharacters && selectedCharId != null) {
      panel = CharacterPropertiesPanel(characterId: selectedCharId);
    }
    if (panel == null && isBoard && boardShotId != null) {
      panel = ShotPropertiesPanel(shotId: boardShotId);
    }
    if (panel == null) return const SizedBox.shrink();

    return SizedBox(width: double.infinity, child: panel);
  }
}

// ── Conflict snackbar listener ────────────────────────────────────────────

class _ConflictSnackbarListener extends ConsumerWidget {
  final Widget child;
  const _ConflictSnackbarListener({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(conflictNotificationProvider, (_, asyncConflict) {
      asyncConflict.whenData((conflict) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(conflict.message),
              duration: const Duration(seconds: 4),
              backgroundColor: const Color(0xFF4A1919),
            ),
          );
        }
      });
    });
    return child;
  }
}

// ── Enums for dialogs ─────────────────────────────────────────────────────

/// Export formats for the shot list.
enum ShotListExportFormat { excel, pdf, batchPdf }

// ── Tiled print dialog ────────────────────────────────────────────────────

class _TiledPrintConfig {
  final int tilesX;
  final int tilesY;
  final PrintPaperSize paperSize;
  final double overlapFraction;

  const _TiledPrintConfig({
    required this.tilesX,
    required this.tilesY,
    required this.paperSize,
    required this.overlapFraction,
  });
}

class _TiledPrintDialog extends StatefulWidget {
  const _TiledPrintDialog();

  @override
  State<_TiledPrintDialog> createState() => _TiledPrintDialogState();
}

class _TiledPrintDialogState extends State<_TiledPrintDialog> {
  int _tilesX = 2;
  int _tilesY = 2;
  PrintPaperSize _paperSize = PrintPaperSize.a4;
  double _overlap = 0.05;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Тайловый план'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Столбцы', style: TextStyle(fontSize: 12)),
                      Slider(
                        value: _tilesX.toDouble(),
                        min: 1,
                        max: 6,
                        divisions: 5,
                        label: '$_tilesX',
                        onChanged: (v) => setState(() => _tilesX = v.round()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Строки', style: TextStyle(fontSize: 12)),
                      Slider(
                        value: _tilesY.toDouble(),
                        min: 1,
                        max: 6,
                        divisions: 5,
                        label: '$_tilesY',
                        onChanged: (v) => setState(() => _tilesY = v.round()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            DropdownButtonFormField<PrintPaperSize>(
              initialValue: _paperSize,
              decoration: const InputDecoration(labelText: 'Paper size'),
              items: const [
                DropdownMenuItem(value: PrintPaperSize.a4, child: Text('A4')),
                DropdownMenuItem(value: PrintPaperSize.a3, child: Text('A3')),
                DropdownMenuItem(
                    value: PrintPaperSize.letter, child: Text('Letter')),
                DropdownMenuItem(
                    value: PrintPaperSize.tabloid, child: Text('Tabloid')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _paperSize = v);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Overlap: ', style: TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: _overlap,
                    min: 0.0,
                    max: 0.2,
                    onChanged: (v) => setState(() => _overlap = v),
                  ),
                ),
                Text('${(_overlap * 100).round()}%',
                    style: const TextStyle(fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена')),
        ElevatedButton(
          onPressed: () => Navigator.pop(
            context,
            _TiledPrintConfig(
                tilesX: _tilesX,
                tilesY: _tilesY,
                paperSize: _paperSize,
                overlapFraction: _overlap),
          ),
          child: const Text('Print'),
        ),
      ],
    );
  }
}

// ── DMX export dialog ─────────────────────────────────────────────────────

class _DmxExportConfig {
  final DmxExportFormat format;
  const _DmxExportConfig(this.format);
}

class _DmxExportDialog extends StatefulWidget {
  const _DmxExportDialog();

  @override
  State<_DmxExportDialog> createState() => _DmxExportDialogState();
}

class _DmxExportDialogState extends State<_DmxExportDialog> {
  DmxExportFormat _format = DmxExportFormat.csv;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Export DMX Patch'),
      content: DropdownButtonFormField<DmxExportFormat>(
        initialValue: _format,
        decoration: const InputDecoration(labelText: 'Format'),
        items: const [
          DropdownMenuItem(value: DmxExportFormat.csv, child: Text('CSV')),
          DropdownMenuItem(
              value: DmxExportFormat.grandMa2Xml, child: Text('grandMA2 XML')),
          DropdownMenuItem(
              value: DmxExportFormat.grandMa3Xml, child: Text('grandMA3 XML')),
          DropdownMenuItem(value: DmxExportFormat.excel, child: Text('Excel')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _format = v);
        },
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена')),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _DmxExportConfig(_format)),
          child: const Text('Export'),
        ),
      ],
    );
  }
}

// ── Shot list export dialog ───────────────────────────────────────────────

class _ShotListExportConfig {
  final ShotListExportFormat format;
  const _ShotListExportConfig(this.format);
}

class _ShotListExportDialog extends StatefulWidget {
  const _ShotListExportDialog();

  @override
  State<_ShotListExportDialog> createState() => _ShotListExportDialogState();
}

class _ShotListExportDialogState extends State<_ShotListExportDialog> {
  ShotListExportFormat _format = ShotListExportFormat.excel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Экспорт списка кадров'),
      content: DropdownButtonFormField<ShotListExportFormat>(
        initialValue: _format,
        decoration: const InputDecoration(labelText: 'Format'),
        items: const [
          DropdownMenuItem(
              value: ShotListExportFormat.excel, child: Text('Excel')),
          DropdownMenuItem(value: ShotListExportFormat.pdf, child: Text('PDF')),
          DropdownMenuItem(
              value: ShotListExportFormat.batchPdf,
              child: Text('PDF-альбом (все кадры)')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _format = v);
        },
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена')),
        ElevatedButton(
          onPressed: () =>
              Navigator.pop(context, _ShotListExportConfig(_format)),
          child: const Text('Экспорт'),
        ),
      ],
    );
  }
}

// ── Этап 1 редизайна: вкладки разделов и их панели ─────────────────────────

Widget _roomField(String label, TextEditingController controller) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
          labelText: label, border: const OutlineInputBorder(), isDense: true),
    ),
  );
}

/// Вкладки этапов препродакшна: Сценарий → Локация → Мизансцена →
/// Раскадровка → Свет → Экспорт.
class _SectionTabs extends ConsumerWidget {
  const _SectionTabs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(appSectionProvider);

    void selectSection(AppSection s) {
      ref.read(appSectionProvider.notifier).state = s;
      // Инструмент чужого раздела не должен остаться активным.
      ref.read(activeToolProvider.notifier).state = ActiveTool.select;
      ref.read(measurementToolProvider.notifier).state = null;
      ref.read(noteToolActiveProvider.notifier).state = false;
      ref.read(sketchToolActiveProvider.notifier).state = false;
    }

    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(
        children: [
          // Вкладки прокручиваются по горизонтали при узком окне;
          // тумблеры панелей справа всегда на виду (канон монтажных программ).
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
          for (final s in AppSection.values) ...[
            InkWell(
              onTap: () => selectSection(s),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: s == section
                      ? AppTheme.surfaceVariant
                      : Colors.transparent,
                  border: Border(
                    top: BorderSide(
                        color: s == section
                            ? AppTheme.primary
                            : Colors.transparent,
                        width: 2),
                    left: const BorderSide(color: const Color(0xFF38332A)),
                    right: const BorderSide(color: const Color(0xFF38332A)),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${s.number}',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: s == section
                                ? AppTheme.primary
                                : AppTheme.textDisabled)),
                    const SizedBox(width: 6),
                    Text(s.label,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: s == section
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: s == section
                                ? AppTheme.textTitle
                                : AppTheme.textSecondary)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 2),
          ],
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Рабочая раскладка',
            icon: Icon(Icons.view_module_outlined,
                size: 17, color: AppTheme.textSecondary),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            onSelected: (preset) {
              void setAll(bool l, bool r, bool b) {
                ref.read(showLeftPanelProvider.notifier).state = l;
                ref.read(showRightPanelProvider.notifier).state = r;
                ref.read(showBottomPanelProvider.notifier).state = b;
              }

              switch (preset) {
                case 'montage':
                  ref.read(appSectionProvider.notifier).state =
                      AppSection.board;
                  ref.read(viewModeProvider.notifier).state = ViewMode.both;
                  setAll(true, true, true);
                case 'light':
                  ref.read(appSectionProvider.notifier).state =
                      AppSection.light;
                  setAll(true, true, false);
                case 'review':
                  ref.read(viewModeProvider.notifier).state = ViewMode.both;
                  setAll(false, false, false);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'montage', child: Text('Монтажная')),
              PopupMenuItem(value: 'light', child: Text('Свет')),
              PopupMenuItem(value: 'review', child: Text('Обзор (без панелей)')),
            ],
          ),
          _PanelToggleButton(
            icon: const Icon(Icons.view_sidebar_outlined, size: 17),
            tooltip: 'Левая панель',
            provider: showLeftPanelProvider,
          ),
          _PanelToggleButton(
            icon: Transform.scale(
              scaleX: -1,
              child: const Icon(Icons.view_sidebar_outlined, size: 17),
            ),
            tooltip: 'Панель свойств',
            provider: showRightPanelProvider,
          ),
          _PanelToggleButton(
            icon: const Icon(Icons.table_rows_outlined, size: 17),
            tooltip: 'Нижняя панель',
            provider: showBottomPanelProvider,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// Кнопка-переключатель панели в ряду вкладок (как тулбар панелей в монтажных
/// программах): золото — панель видна, приглушённый — скрыта.
class _PanelToggleButton extends ConsumerWidget {
  final Widget icon;
  final String tooltip;
  final StateProvider<bool> provider;

  const _PanelToggleButton({
    required this.icon,
    required this.tooltip,
    required this.provider,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(provider);
    return IconButton(
      icon: icon,
      tooltip: tooltip,
      color: on ? AppTheme.primary : AppTheme.textDisabled,
      onPressed: () => ref.read(provider.notifier).state = !on,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
    );
  }
}

/// Строка «Сейчас: …» — одно предложение-подсказка текущего шага.
class _HintBar extends ConsumerWidget {
  const _HintBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(appSectionProvider);
    final scene = ref.watch(sceneControllerProvider);
    final locationEmpty = scene.walls.isEmpty &&
        scene.openings.isEmpty &&
        scene.furniture.isEmpty;
    final text = section == AppSection.location && locationEmpty
        ? 'создайте комнату по размерам или нарисуйте стену (W).'
        : section.hint;

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF2E2A23))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text.rich(
        TextSpan(children: [
          const TextSpan(
              text: 'Сейчас: ',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: AppTheme.primary)),
          TextSpan(
              text: text.isEmpty ? text : text[0].toUpperCase() + text.substring(1),
              style: const TextStyle(color: AppTheme.textPrimary)),
        ]),
        style: const TextStyle(fontSize: 13),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Левая панель активного раздела.
class _SectionLeftPanel extends StatelessWidget {
  final AppSection section;
  final VoidCallback onImportDxf;
  final VoidCallback onRoomBySize;
  final VoidCallback onCalibrateUnderlay;

  const _SectionLeftPanel({
    required this.section,
    required this.onImportDxf,
    required this.onRoomBySize,
    required this.onCalibrateUnderlay,
  });

  @override
  Widget build(BuildContext context) {
    final Widget child = switch (section) {
      AppSection.script => const _SceneNavigator(),
      AppSection.location => _LocationLeftPanel(
          onImportDxf: onImportDxf,
          onRoomBySize: onRoomBySize,
          onCalibrateUnderlay: onCalibrateUnderlay),
      AppSection.characters => const _CharactersPanel(),
      AppSection.mise => const _ActorsPanel(),
      AppSection.board => const _ShotsPanel(),
      AppSection.setups => const _SetupsPanel(),
      AppSection.light => const _LibraryPanel(),
      AppSection.export => const SizedBox.shrink(),
    };
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF222222),
        border: Border(right: BorderSide(color: const Color(0xFF38332A))),
      ),
      child: child,
    );
  }
}

/// Левая панель «Локации»: этажи и быстрые действия. Каталога приборов здесь нет.
class _LocationLeftPanel extends ConsumerWidget {
  final VoidCallback onImportDxf;
  final VoidCallback onRoomBySize;
  final VoidCallback onCalibrateUnderlay;
  const _LocationLeftPanel(
      {required this.onImportDxf,
      required this.onRoomBySize,
      required this.onCalibrateUnderlay});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final calibrating = ref.watch(underlayCalibrationProvider);
    final doors = scene.openings
        .where((o) => o.type.name == 'door')
        .length;
    final windows = scene.openings
        .where((o) => o.type.name == 'window')
        .length;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Шаг 1: Основа ──────────────────────────────────────────
          Material(color: Colors.transparent, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: true,
            title: const Text('Основа',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            children: [
              DropdownButtonFormField<String>(
                value: scene.activeFloorId ?? '',
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Этаж',
                  labelStyle:
                      TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                      value: '', child: Text('Все этажи')),
                  for (final f in scene.floors)
                    DropdownMenuItem(
                        value: f.id,
                        child: Text(
                            '${f.name} · ${f.elevationM.toStringAsFixed(1)} м')),
                ],
                onChanged: (v) => ref
                    .read(sceneControllerProvider.notifier)
                    .update((s) => v == null || v.isEmpty
                        ? s.copyWith(clearActiveFloorId: true)
                        : s.setActiveFloor(v)),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: onRoomBySize,
                  child: const Text('Комната по размерам…')),
              const SizedBox(height: 6),
              OutlinedButton(
                  onPressed: onImportDxf, child: const Text('Импорт DXF…')),
              const SizedBox(height: 6),
            ],
          )),
          // ── Тип локации, сетка и шаг привязки (R7) ──────────────────
          Material(color: Colors.transparent, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: true,
            title: const Text('Тип и сетка',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            children: [
              DropdownButtonFormField<String>(
                value: scene.locationType,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Тип локации',
                  labelStyle:
                      TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'interior', child: Text('Интерьер')),
                  DropdownMenuItem(
                      value: 'exterior', child: Text('Натура')),
                  DropdownMenuItem(
                      value: 'studio', child: Text('Павильон')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  ref.read(undoManagerProvider.notifier).recordAction(scene);
                  ref.read(sceneControllerProvider.notifier).update(
                      (s) => s.copyWith(locationType: v));
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Сетка на плане',
                    style: TextStyle(fontSize: 12.5)),
                value: scene.showGrid,
                onChanged: (v) {
                  ref.read(undoManagerProvider.notifier).recordAction(scene);
                  ref.read(sceneControllerProvider.notifier).update(
                      (s) => s.copyWith(showGrid: v));
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Шаг привязки',
                    style: TextStyle(
                        fontSize: 11, color: const Color(0xFF9E9E9E))),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                children: [
                  for (final step in locationSnapSteps)
                    ChoiceChip(
                      label: Text('${step.toString().replaceAll('0.', '.')} м',
                          style: const TextStyle(fontSize: 12)),
                      selected: scene.snapStepM == step,
                      onSelected: (_) {
                        ref
                            .read(undoManagerProvider.notifier)
                            .recordAction(scene);
                        ref.read(sceneControllerProvider.notifier).update(
                            (s) => s.copyWith(snapStepM: step));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          )),
          // ── Шаблоны локаций (R7) ────────────────────────────────────
          Material(color: Colors.transparent, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: false,
            title: const Text('Шаблоны локаций',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            children: [
              const Text(
                  'Применение заменяет стены, проёмы и мебель сцены '
                  '(актёры, камеры и приборы остаются). Действие отменяется.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF9E9E9E))),
              const SizedBox(height: 6),
              for (final t in locationTemplates)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: OutlinedButton.icon(
                    onPressed: () {
                      ref.read(undoManagerProvider.notifier).recordAction(scene);
                      ref.read(sceneControllerProvider.notifier).update(
                          (s) => applyLocationTemplate(s, t));
                    },
                    icon: const Icon(Icons.maps_home_work_outlined,
                        size: 16),
                    label: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('${t.name} — ${t.description}',
                          style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ),
            ],
          )),
          // ── Шаг 2: Двери и окна ────────────────────────────────────
          Material(color: Colors.transparent, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: true,
            title: const Text('Двери и окна',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            children: [
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        ref.read(activeToolProvider.notifier).state =
                            ActiveTool.door,
                    icon: const Icon(Icons.door_front_door_outlined, size: 16),
                    label: const Text('Дверь (D)'),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        ref.read(activeToolProvider.notifier).state =
                            ActiveTool.window,
                    icon: const Icon(Icons.window_outlined, size: 16),
                    label: const Text('Окно (O)'),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text('Дверей: $doors · Окон: $windows',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF9E9E9E))),
              const SizedBox(height: 6),
            ],
          )),
          // ── Шаг 3: Мебель ──────────────────────────────────────────
          Material(color: Colors.transparent, child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: true,
            title: const Text('Мебель',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in FurnitureTool.presets)
                    OutlinedButton(
                      onPressed: () {
                        ref.read(activeToolProvider.notifier).state =
                            ActiveTool.select;
                        ref.read(measurementToolProvider.notifier).state =
                            null;
                        ref.read(noteToolActiveProvider.notifier).state =
                            false;
                        ref.read(sketchToolActiveProvider.notifier).state =
                            false;
                        ref.read(furnitureToolProvider.notifier).state =
                            FurnitureTool(
                          furnitureName: p.$1,
                          widthM: p.$2,
                          depthM: p.$3,
                          objectHeightM: p.$4,
                        );
                        // В 3D-режиме тот же предмет ставится призраком по земле (R7).
                        if (ref.read(viewModeProvider) != ViewMode.plan) {
                          ref.read(placeFurniture3DProvider.notifier).state =
                              PlaceFurnitureRequest(
                            name: p.$1,
                            widthM: p.$2,
                            depthM: p.$3,
                            heightM: p.$4,
                            stepM: scene.snapStepM,
                          );
                        }
                      },
                      child: Text(p.$1, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          )),
          const Text(
              'Выберите предмет и кликните план — он встанет в точку курсора '
              'с шагом привязки выше. Esc — инструмент «Выделение».',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF9E9E9E))),
          const SizedBox(height: 14),
          const Text('ПЛАН-ПОДЛОЖКА',
              style: TextStyle(
                  fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
          const SizedBox(height: 6),
          const BackgroundImagePanel(),
          if (scene.backgroundImagePath != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onCalibrateUnderlay,
              icon: const Icon(Icons.straighten, size: 16),
              label: Text(calibrating
                  ? 'Кликните две точки на плане…'
                  : 'Калибровать по двум точкам…'),
            ),
          ],
          const SizedBox(height: 14),
          const CatalogPackSection(),
          const SizedBox(height: 6),
          Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Карточки локаций и реквизита',
                  style:
                      TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              children: const [
                LocationCardsSection(),
                PropCardsSection(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Левая панель «Сетапов» (R8): каталог шаблонов сборок, параметры выбранного
/// шаблона и генератор ферм. Готовый сетап материализуется в стойку+прибор
/// (+раму) сцены и дальше правится во вкладке «Свет».
class _SetupsPanel extends ConsumerStatefulWidget {
  const _SetupsPanel();

  @override
  ConsumerState<_SetupsPanel> createState() => _SetupsPanelState();
}

class _SetupsPanelState extends ConsumerState<_SetupsPanel> {
  int _templateIndex = 0;
  double? _height;
  double _tilt = 0;
  double _rotation = 0;
  final _trussLenCtrl = TextEditingController(text: '6');
  double _trussHeight = 4.5;

  @override
  void dispose() {
    _trussLenCtrl.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sceneControllerProvider);
    final library = ref.watch(fixturesLibraryProvider);
    final template = setupTemplates[_templateIndex];
    final height = (_height ?? template.defaultHeightM)
        .clamp(template.standMinM, template.standMaxM);
    final entries = library.valueOrNull ?? const <FixtureLibraryEntry>[];
    final entry = entries
        .where((e) => e.model == template.fixtureModel)
        .firstOrNull;

    Widget sliderRow(String label, double value, double min, double max,
        String unit, ValueChanged<double> onChanged) {
      return Row(children: [
        SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 11.5, color: Color(0xFF9E9E9E)))),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) / 0.1).round().clamp(2, 120),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
            width: 52,
            child: Text('${value.toStringAsFixed(1)}$unit',
                style: const TextStyle(fontSize: 11.5))),
      ]);
    }

    final trussLen = double.tryParse(
            _trussLenCtrl.text.trim().replaceAll(',', '.')) ??
        0;
    final segments = trussSegments(trussLen);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('СБОРКИ СВЕТА',
              style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFF9E9E9E),
                  letterSpacing: 0.8)),
          const SizedBox(height: 6),
          for (var i = 0; i < setupTemplates.length; i++)
            InkWell(
              onTap: () => setState(() {
                _templateIndex = i;
                _height = setupTemplates[i].defaultHeightM;
              }),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: i == _templateIndex
                      ? AppTheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(setupTemplates[i].name,
                        style: const TextStyle(fontSize: 13)),
                    Text(setupTemplates[i].description,
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF9E9E9E))),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          if (library.isLoading)
            const Text('Загрузка каталога приборов…',
                style: TextStyle(fontSize: 12))
          else if (entry == null)
            Text(
                'Прибор «${template.fixtureModel}» не найден в каталоге '
                'приложения — сборку добавить нельзя.',
                style: const TextStyle(fontSize: 12, color: Colors.orange)),
          sliderRow('Высота стойки', height, template.standMinM,
              template.standMaxM, ' м', (v) => setState(() => _height = v)),
          sliderRow('Наклон прибора', _tilt, -60, 60, '°',
              (v) => setState(() => _tilt = v)),
          sliderRow('Поворот', _rotation, 0, 360, '°',
              (v) => setState(() => _rotation = v)),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: entry == null
                ? null
                : () {
                    final sceneNow = ref.read(sceneControllerProvider);
                    final pos = nextSetupPosition(sceneNow);
                    final result = buildSetup(
                      scene: sceneNow,
                      template: template,
                      entry: entry,
                      standHeightM: height,
                      tiltDeg: _tilt,
                      rotationDeg: _rotation,
                      x: pos.x,
                      y: pos.y,
                      newId: () => const Uuid().v4(),
                    );
                    ref
                        .read(undoManagerProvider.notifier)
                        .recordAction(sceneNow);
                    ref.read(sceneControllerProvider.notifier).update(
                        (_) => result.scene);
                    _snack(result.warnings.isEmpty
                        ? 'Сетап «${template.name}» добавлен в сцену: '
                            'прибор на высоте ${height.toStringAsFixed(1)} м. '
                            'Правки — во вкладке «Свет».'
                        : result.warnings.join('; '));
                  },
            icon: const Icon(Icons.add_location_alt_outlined, size: 16),
            label: const Text('Добавить сетап в сцену'),
          ),
          const SizedBox(height: 16),
          const Text('КОНСТРУКТОР ФЕРМ',
              style: TextStyle(
                  fontSize: 11,
                  color: Color(0xFF9E9E9E),
                  letterSpacing: 0.8)),
          const SizedBox(height: 6),
          TextField(
            controller: _trussLenCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Длина пролёта, м',
              labelStyle:
                  TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          sliderRow('Высота башен', _trussHeight, 0.8, 6.0, ' м',
              (v) => setState(() => _trussHeight = v)),
          Text(
              segments.isEmpty
                  ? 'Укажите длину больше нуля.'
                  : 'Секции: ${segments.map((s) => s.toString().replaceAll('.0', '')).join(' + ')} м '
                      '— башни на стыках (${segments.length + 1} шт.). '
                      'Башни, балки и клампы — моделями каталога пака, '
                      'настраиваются ползунками рига в панели прибора.',
              style: const TextStyle(
                  fontSize: 11.5, color: Color(0xFF9E9E9E))),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: trussLen <= 0
                ? null
                : () {
                    final sceneNow = ref.read(sceneControllerProvider);
                    final pos = nextSetupPosition(sceneNow);
                    final entries =
                        ref.read(catalogEntriesProvider).valueOrNull ??
                            const [];
                    String? stemOf(String stem) =>
                        entries.any((e) => e.stem == stem) ? stem : null;
                    final beamStems = <int, String>{
                      if (stemOf('49_truss_quad_1000') case final s?)
                        1000: s,
                      if (stemOf('50_truss_quad_2000') case final s?)
                        2000: s,
                    };
                    final result = buildTruss(
                      scene: sceneNow,
                      totalLengthM: trussLen,
                      heightM: _trussHeight,
                      x: pos.x,
                      y: pos.y,
                      newId: () => const Uuid().v4(),
                      towerCatalogStem: stemOf('16_crank_stand') ??
                          stemOf('12_combo_stand'),
                      clampCatalogStem: stemOf('57_truss_clamp_coupler'),
                      beamStemsByMm: beamStems,
                    );
                    ref
                        .read(undoManagerProvider.notifier)
                        .recordAction(sceneNow);
                    ref.read(sceneControllerProvider.notifier).update(
                        (_) => result.scene);
                    _snack(result.warnings.isEmpty
                        ? 'Ферма добавлена: ${result.towerCount} башен '
                            'по ${trussLen.toStringAsFixed(1)} м.'
                        : result.warnings.join('; '));
                  },
            icon: const Icon(Icons.view_column_outlined, size: 16),
            label: const Text('Добавить ферму'),
          ),
        ],
      ),
    );
  }
}

/// Левая панель «Мизансцены»: актёры текущей сцены.
/// Левая панель «Персонажей» (R5, C1): список, создание вручную и по имени из сценария.
class _CharactersPanel extends ConsumerStatefulWidget {
  const _CharactersPanel();

  @override
  ConsumerState<_CharactersPanel> createState() => _CharactersPanelState();
}

class _CharactersPanelState extends ConsumerState<_CharactersPanel> {
  final _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _create(String name, {String? actorId}) {
    final scene = ref.read(sceneControllerProvider);
    final actor = actorId == null
        ? null
        : scene.actors.where((a) => a.id == actorId).firstOrNull;
    final character = CharacterRecord(
      id: const Uuid().v4(),
      name: name.isEmpty ? 'Персонаж' : name,
      gender: actor?.modelVariant == 'm' ? 'm' : 'f',
      height: actor?.height ?? 1.7,
      actorId: actorId,
    );
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s
              .upsertCharacter(character)
              .copyWith(actors: [
            for (final a in s.actors)
              a.id == actorId
                  ? a.copyWith(
                      characterId: character.id,
                      modelVariant: character.gender,
                      height: character.height,
                    )
                  : a,
          ]),
        );
    ref.read(selectedCharacterProvider.notifier).state = character.id;
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    final selectedId = ref.watch(selectedCharacterProvider);

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        );

    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        const Text('ПЕРСОНАЖИ',
            style: TextStyle(
                fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () =>
              _create(scene.actors.firstOrNull?.name ?? 'Персонаж',
                  actorId: scene.actors.firstOrNull?.id),
          icon: const Icon(Icons.person_add_outlined, size: 16),
          label: const Text('Создать из первого актёра'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _nameCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: deco('Имя из сценария'),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) {
              _create(v.trim());
              _nameCtrl.clear();
            }
          },
        ),
        const SizedBox(height: 6),
        OutlinedButton(
          onPressed: () {
            final v = _nameCtrl.text.trim();
            if (v.isEmpty) return;
            _create(v);
            _nameCtrl.clear();
          },
          child: const Text('Создать по имени'),
        ),
        const SizedBox(height: 12),
        if (scene.characters.isEmpty)
          const Text('Персонажей нет. Создайте первого.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E)))
        else
          for (final ch in scene.characters)
            InkWell(
              onTap: () =>
                  ref.read(selectedCharacterProvider.notifier).state = ch.id,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: selectedId == ch.id
                      ? AppTheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 13,
                      backgroundColor: Color(ch.topColor),
                      child: Text(
                        ch.name.isEmpty ? '?' : ch.name[0].toUpperCase(),
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(ch.name,
                            style: const TextStyle(fontSize: 13))),
                    Text('${ch.height.toStringAsFixed(2)} м',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF9E9E9E))),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Превью персонажа в центре вкладки (R5, C1): цветной аватар и сводка параметров.
class _CharacterPreview extends ConsumerWidget {
  const _CharacterPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final selectedId = ref.watch(selectedCharacterProvider);
    final character = scene.characters
        .where((c) => c.id == selectedId)
        .firstOrNull;
    if (character == null) {
      return const Center(
        child: Text('Выберите персонажа слева или создайте нового.',
            style: TextStyle(fontSize: 13, color: Color(0xFF9E9E9E))),
      );
    }
    Widget swatch(String label, int argb) => Column(
          children: [
            CircleAvatar(radius: 14, backgroundColor: Color(argb)),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF9E9E9E))),
          ],
        );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 64,
            backgroundColor: Color(character.topColor),
            child: Icon(
                character.gender == 'm' ? Icons.man : Icons.woman,
                size: 72,
                color: Color(character.skinColor)),
          ),
          const SizedBox(height: 14),
          Text(character.name,
              style:
                  const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
              '${character.gender == 'm' ? 'Мужчина' : 'Женщина'} · ${character.height.toStringAsFixed(2)} м · ${character.build}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF9E9E9E))),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              swatch('Кожа', character.skinColor),
              const SizedBox(width: 14),
              swatch('Волосы', character.hairColor),
              const SizedBox(width: 14),
              swatch('Верх', character.topColor),
              const SizedBox(width: 14),
              swatch('Низ', character.bottomColor),
              const SizedBox(width: 14),
              swatch('Обувь', character.shoeColor),
            ],
          ),
        ],
      ),
    );
  }
}

/// Панель блоков анимации частей тела (R6): создание, список, редактор ключей.
class _BodyBlocksPanel extends ConsumerWidget {
  const _BodyBlocksPanel();

  static const _groupLabels = {
    'arms': 'Руки',
    'legs': 'Ноги',
    'head': 'Голова и торс',
  };
  static const _groupColors = {
    'arms': Color(0xFFFF9800),
    'legs': Color(0xFF57AB5A),
    'head': Color(0xFFB07FE8),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final selection = ref.watch(selectionControllerProvider);
    final actor = selection.isSingle &&
            selection.single!.type == SelectionType.actor
        ? scene.actors
            .where((a) => a.id == selection.single!.id)
            .firstOrNull
        : null;
    final selectedBlockId = ref.watch(selectedBodyBlockProvider);
    final selectedBlock = scene.bodyBlocks
        .where((b) => b.id == selectedBlockId)
        .firstOrNull;

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        );

    void recordAndUpdate(SceneState Function(SceneState) transform) {
      final before = ref.read(sceneControllerProvider);
      ref.read(undoManagerProvider.notifier).recordAction(before);
      ref.read(sceneControllerProvider.notifier).update(transform);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('АНИМАЦИЯ ТЕЛА',
            style: TextStyle(
                fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
        const SizedBox(height: 6),
        if (actor == null)
          const Text('Выберите актёра на плане, чтобы добавить блок анимации.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E)))
        else ...[
          Text('Блоки: ${actor.name}',
              style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final g in ['arms', 'legs', 'head'])
                OutlinedButton(
                  onPressed: () {
                    final block = BodyBlock(
                      id: const Uuid().v4(),
                      actorId: actor.id,
                      group: g,
                      start: ref.read(misePlaybackProvider).time,
                      duration: 3,
                      keys: const [BodyPoseKey(time: 0)],
                    );
                    recordAndUpdate((s) => s.upsertBodyBlock(block));
                    ref.read(selectedBodyBlockProvider.notifier).state =
                        block.id;
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                  child: Text('+ ${_groupLabels[g]}',
                      style: const TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final b in scene.bodyBlocks.where((b) => b.actorId == actor.id))
            InkWell(
              onTap: () =>
                  ref.read(selectedBodyBlockProvider.notifier).state = b.id,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: selectedBlockId == b.id
                      ? AppTheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Icon(Icons.circle,
                        size: 10,
                        color: _groupColors[b.group] ?? Colors.white24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          '${_groupLabels[b.group]} · ${b.start.toStringAsFixed(1)} с · ${b.duration.toStringAsFixed(1)} с',
                          style: const TextStyle(fontSize: 12.5)),
                    ),
                    IconButton(
                      tooltip: 'Удалить блок',
                      icon: const Icon(Icons.delete_outline, size: 16),
                      onPressed: () {
                        recordAndUpdate((s) => s.removeBodyBlock(b.id));
                        ref.read(selectedBodyBlockProvider.notifier).state =
                            null;
                      },
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ),
          if (selectedBlock != null &&
              selectedBlock.actorId == actor.id) ...[
            const SizedBox(height: 8),
            Text('Блок «${_groupLabels[selectedBlock.group]}»',
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextFormField(
                  key: ValueKey('bb-start-${selectedBlock.id}-${selectedBlock.start}'),
                  initialValue: selectedBlock.start.toStringAsFixed(1),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: deco('Начало, с'),
                  onFieldSubmitted: (v) {
                    final parsed =
                        double.tryParse(v.replaceAll(',', '.')) ?? selectedBlock.start;
                    recordAndUpdate((s) => s.upsertBodyBlock(
                        selectedBlock.copyWith(start: parsed)));
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  key: ValueKey('bb-dur-${selectedBlock.id}-${selectedBlock.duration}'),
                  initialValue: selectedBlock.duration.toStringAsFixed(1),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: deco('Длительность, с'),
                  onFieldSubmitted: (v) {
                    final parsed = double.tryParse(v.replaceAll(',', '.')) ??
                        selectedBlock.duration;
                    recordAndUpdate((s) => s.upsertBodyBlock(selectedBlock
                        .copyWith(duration: parsed.clamp(0.5, 600).toDouble())));
                  },
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Builder(builder: (ctx) {
              final pose =
                  selectedBlock.keys.firstOrNull?.pose ?? ActorPose.neutral;
              final rows = switch (selectedBlock.group) {
                'arms' => [
                    ('Плечо L', pose.shoulderL, 'shoulder', 0.0,
                        (p, v) => p.copyWith(shoulderL: v)),
                    ('Плечо R', pose.shoulderR, 'shoulder', 0.0,
                        (p, v) => p.copyWith(shoulderR: v)),
                    ('Локоть L', pose.elbowL, 'elbow', 0.0,
                        (p, v) => p.copyWith(elbowL: v)),
                    ('Локоть R', pose.elbowR, 'elbow', 0.0,
                        (p, v) => p.copyWith(elbowR: v)),
                  ],
                'legs' => [
                    ('Бедро L', pose.hipL, 'hip', 0.0,
                        (p, v) => p.copyWith(hipL: v)),
                    ('Бедро R', pose.hipR, 'hip', 0.0,
                        (p, v) => p.copyWith(hipR: v)),
                    ('Колено L', pose.kneeL, 'knee', 0.0,
                        (p, v) => p.copyWith(kneeL: v)),
                    ('Колено R', pose.kneeR, 'knee', 0.0,
                        (p, v) => p.copyWith(kneeR: v)),
                  ],
                _ => [
                    ('Голова ↕', pose.headPitch, 'headPitch', 0.0,
                        (p, v) => p.copyWith(headPitch: v)),
                    ('Голова ↔', pose.headYaw, 'headYaw', 0.0,
                        (p, v) => p.copyWith(headYaw: v)),
                    ('Торс', pose.torsoPitch, 'torsoPitch', 0.0,
                        (p, v) => p.copyWith(torsoPitch: v)),
                  ],
              };
              return Column(
                children: [
                  for (final (label, value, limKey, _, setter) in rows)
                    Builder(builder: (ctx2) {
                      final lim = ActorPose.limits[limKey]!;
                      return Row(
                        children: [
                          SizedBox(
                              width: 64,
                              child: Text(label,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF9E9E9E)))),
                          Expanded(
                            child: Slider(
                              value: value.clamp(lim.$1, lim.$2),
                              min: lim.$1,
                              max: lim.$2,
                              divisions:
                                  ((lim.$2 - lim.$1) / 5).round().clamp(4, 72),
                              onChangeStart: (_) => ref
                                  .read(undoManagerProvider.notifier)
                                  .recordAction(
                                      ref.read(sceneControllerProvider)),
                              onChanged: (v) {
                                final newPose = setter(pose, v).clamped();
                                final keys = selectedBlock.keys.isEmpty
                                    ? [BodyPoseKey(time: 0, pose: newPose)]
                                    : [
                                        selectedBlock.keys.first
                                            .copyWithPose(newPose),
                                        ...selectedBlock.keys.skip(1),
                                      ];
                                ref
                                    .read(sceneControllerProvider.notifier)
                                    .update((s) => s.upsertBodyBlock(
                                        selectedBlock.copyWith(keys: keys)));
                              },
                            ),
                          ),
                          SizedBox(
                              width: 36,
                              child: Text('${value.round()}°',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 11))),
                        ],
                      );
                    }),
                ],
              );
            }),
          ],
        ],
      ],
    );
  }
}

/// Панель реплик сцены в «Мизансцене» (R5): список, добавление на таймлайн,
/// скорость речи. Реплики редактируются только здесь (в раскадровке — чтение).
class _ReplicaScenePanel extends ConsumerStatefulWidget {
  const _ReplicaScenePanel();

  @override
  ConsumerState<_ReplicaScenePanel> createState() => _ReplicaScenePanelState();
}

class _ReplicaScenePanelState extends ConsumerState<_ReplicaScenePanel> {
  final _textCtrl = TextEditingController();
  String? _characterName;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _add({required bool afterLast}) {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    final scene = ref.read(sceneControllerProvider);
    final character = _characterName ??
        (scene.actors.isNotEmpty ? scene.actors.first.name : '');
    final start = afterLast
        ? (scene.replicas.isEmpty
            ? ref.read(misePlaybackProvider).time
            : scene.replicas
                .map((r) => r.start + r.duration)
                .reduce((a, b) => a > b ? a : b))
        : ref.read(misePlaybackProvider).time;
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.upsertReplica(Replica(
            id: const Uuid().v4(),
            text: text,
            characterName: character,
            start: start,
            duration: estimateReplicaDuration(text,
                wordsPerSecond: s.replicaWordsPerSecond),
          )),
        );
    setState(() => _textCtrl.clear());
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('РЕПЛИКИ СЦЕНЫ',
            style: TextStyle(
                fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
        const SizedBox(height: 6),
        if (scene.replicas.isEmpty)
          const Text('Реплик нет. Добавьте реплику ниже — она встанет на таймлайн.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E)))
        else
          for (final r in scene.replicas)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${r.characterName.isEmpty ? '?' : r.characterName} · ${r.start.toStringAsFixed(1)} с: ${r.text}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Удалить реплику',
                    icon: const Icon(Icons.delete_outline, size: 16),
                    onPressed: () {
                      final before = ref.read(sceneControllerProvider);
                      ref
                          .read(undoManagerProvider.notifier)
                          .recordAction(before);
                      ref.read(sceneControllerProvider.notifier).update(
                          (s) => s.removeReplica(r.id));
                    },
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
        const SizedBox(height: 8),
        TextField(
          controller: _textCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: deco('Текст реплики'),
          onSubmitted: (_) => _add(afterLast: false),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _characterName ??
              (scene.actors.isNotEmpty ? scene.actors.first.name : ''),
          isDense: true,
          decoration: deco('Персонаж'),
          items: [
            for (final a in scene.actors)
              DropdownMenuItem(value: a.name, child: Text(a.name)),
            if (scene.actors.isEmpty)
              const DropdownMenuItem(value: '', child: Text('Без актёра')),
          ],
          onChanged: (v) => setState(() => _characterName = v),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _add(afterLast: false),
              child: const Text('На таймлайн'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () => _add(afterLast: true),
              child: const Text('Следующая'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('wps-${scene.replicaWordsPerSecond}'),
          initialValue: scene.replicaWordsPerSecond.toStringAsFixed(1),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 12.5),
          decoration: deco('Слов в секунду'),
          onFieldSubmitted: (v) {
            final parsed = double.tryParse(v.replaceAll(',', '.'));
            if (parsed == null || parsed <= 0) return;
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                (s) => s.copyWith(replicaWordsPerSecond: parsed));
          },
        ),
      ],
    );
  }
}

class _ActorsPanel extends ConsumerWidget {
  const _ActorsPanel();

  static const _palette = [
    Color(0xFFE5534B),
    Color(0xFFFFB300),
    Color(0xFF57AB5A),
    Color(0xFFD29922),
    Color(0xFFB07FE8),
    Color(0xFFE88BB0),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final structure = ref.watch(shotControllerProvider);
    final currentScene = structure.currentScene;
    final shotsCtrl = ref.read(shotControllerProvider.notifier);

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: Color(0xFF9E9E9E)),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        );

    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        // ── Сцена: селектор и настройки (R3) ─────────────────────────
        const Text('СЦЕНА',
            style: TextStyle(
                fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
        const SizedBox(height: 6),
        if (structure.scenes.isNotEmpty && currentScene != null) ...[
          DropdownButtonFormField<String>(
            value: currentScene.id,
            isDense: true,
            decoration: deco('Сцена'),
            items: [
              for (final s in structure.scenes)
                DropdownMenuItem(value: s.id, child: Text(s.name)),
            ],
            onChanged: (v) {
              if (v != null) shotsCtrl.switchToScene(v);
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: ValueKey('scene-name-${currentScene.id}-${currentScene.name}'),
            initialValue: currentScene.name,
            style: const TextStyle(fontSize: 12.5),
            decoration: deco('Название'),
            onFieldSubmitted: (v) {
              if (v.trim().isNotEmpty) {
                shotsCtrl.updateSceneSettings(currentScene.id,
                    name: v.trim());
              }
            },
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextFormField(
                key: ValueKey(
                    'scene-dur-${currentScene.id}-${currentScene.durationSeconds}'),
                initialValue:
                    currentScene.durationSeconds.toStringAsFixed(0),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 12.5),
                decoration: deco('Длительность, с'),
                onFieldSubmitted: (v) {
                  final parsed =
                      double.tryParse(v.replaceAll(',', '.')) ?? 60;
                  shotsCtrl.updateSceneSettings(currentScene.id,
                      durationSeconds: parsed.clamp(1, 3600).toDouble());
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: currentScene.fps,
                isDense: true,
                decoration: deco('FPS'),
                items: const [
                  DropdownMenuItem(value: 24, child: Text('24')),
                  DropdownMenuItem(value: 25, child: Text('25')),
                  DropdownMenuItem(value: 30, child: Text('30')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    shotsCtrl.updateSceneSettings(currentScene.id, fps: v);
                  }
                },
              ),
            ),
          ]),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: currentScene.timeOfDay,
            isDense: true,
            decoration: deco('Время суток'),
            items: const [
              DropdownMenuItem(value: 'day', child: Text('День')),
              DropdownMenuItem(value: 'morning', child: Text('Утро')),
              DropdownMenuItem(value: 'evening', child: Text('Вечер')),
              DropdownMenuItem(value: 'night', child: Text('Ночь')),
            ],
            onChanged: (v) {
              if (v != null) {
                shotsCtrl.updateSceneSettings(currentScene.id, timeOfDay: v);
              }
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: currentScene.defaultFormat,
            isDense: true,
            decoration: deco('Формат по умолчанию'),
            items: const [
              DropdownMenuItem(value: '16:9', child: Text('16:9')),
              DropdownMenuItem(value: '2.39:1', child: Text('2.39:1')),
              DropdownMenuItem(value: '1.85:1', child: Text('1.85:1')),
              DropdownMenuItem(value: '4:3', child: Text('4:3')),
              DropdownMenuItem(value: '9:16', child: Text('9:16')),
              DropdownMenuItem(value: '1:1', child: Text('1:1')),
            ],
            onChanged: (v) {
              if (v != null) {
                shotsCtrl.updateSceneSettings(currentScene.id,
                    defaultFormat: v);
              }
            },
          ),
        ],
        const SizedBox(height: 14),
        const Text('АКТЁРЫ',
            style: TextStyle(
                fontSize: 11, color: Color(0xFF9E9E9E), letterSpacing: 0.8)),
        const SizedBox(height: 4),
        if (scene.actors.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
                'Актёров нет. Нажмите «Актёр (A)» и кликните по плану, чтобы поставить первого.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E))),
          )
        else
          for (var i = 0; i < scene.actors.length; i++)
            InkWell(
            onTap: () => ref
                .read(selectionControllerProvider.notifier)
                .selectOne(SelectedObject(
                    id: scene.actors[i].id,
                    type: SelectionType.actor,
                    index: i)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
              child: Row(
                children: [
                  Icon(Icons.circle,
                      size: 12,
                      color: _palette[i % _palette.length]),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(scene.actors[i].name,
                          style: const TextStyle(fontSize: 13))),
                  Text('рост ${scene.actors[i].height.toStringAsFixed(2)} м',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF9E9E9E))),
                ],
              ),
            ),
          ),
        const SizedBox(height: 14),
        const _ReplicaScenePanel(),
        const SizedBox(height: 14),
        const _BodyBlocksPanel(),
      ],
    );
  }
}

/// Левая панель «Раскадровки»: сцены и кадры.
class _ShotsPanel extends ConsumerWidget {
  const _ShotsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(shotControllerProvider);
    if (project.scenes.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Text('Кадров нет. Добавьте кадр кнопкой «+ Кадр» на панели инструментов.',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E))),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(6),
      children: [
        for (final scene in project.scenes) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Text(scene.name,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFCCCCCC))),
          ),
          if (scene.shots.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('кадров нет',
                  style: TextStyle(fontSize: 12, color: Color(0xFF9E9E9E))),
            ),
          for (final shot in scene.shots)
            InkWell(
              onTap: () => ref
                  .read(shotControllerProvider.notifier)
                  .switchToShot(shot.id),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: shot.id == project.currentShotId
                      ? AppTheme.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('${shot.number} · ${shot.description}',
                    style: const TextStyle(fontSize: 13), maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ],
    );
  }
}

/// Центр раздела «Сценарий»: заголовок сцены и блоки (действие/реплика/
/// ремарка) с ручной правкой — Фаза 2 (шаги 2.2–2.3). Все правки идут
/// через ShotController в общую историю undo; живая правка текста — одна
/// запись на фокус-сессию поля. Импорт файлов — шаг 2.4.
class _ScriptSectionView extends ConsumerStatefulWidget {
  const _ScriptSectionView();

  @override
  ConsumerState<_ScriptSectionView> createState() => _ScriptSectionViewState();
}

class _ScriptSectionViewState extends ConsumerState<_ScriptSectionView> {
  final _headingCtrl = TextEditingController();
  final _headingFocus = FocusNode();
  bool _headingRecorded = false;
  String? _sceneId;

  @override
  void initState() {
    super.initState();
    _headingFocus.addListener(() {
      if (_headingFocus.hasFocus) _headingRecorded = false;
    });
  }

  @override
  void dispose() {
    _headingCtrl.dispose();
    _headingFocus.dispose();
    super.dispose();
  }

  /// Импорт сценария с предпросмотром (Фаза 2, шаг 2.4): проект меняется
  /// только после подтверждения, одним шагом undo.
  Future<void> _importScript() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Импорт сценария',
      type: FileType.custom,
      allowedExtensions: ['txt', 'fdx', 'docx'],
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null || !mounted) return;
    final ScriptImportPreview preview;
    try {
      preview = await ScriptImportService.parseFile(File(path));
    } on FormatException catch (e) {
      if (mounted) _showImportError(e.message);
      return;
    } catch (e) {
      if (mounted) _showImportError('Не удалось прочитать файл: $e');
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт сценария'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Файл: ${preview.sourceName}'),
              const SizedBox(height: 8),
              Text('Сцен: ${preview.scenes.length} · блоков: '
                  '${preview.blockCount} · реплик: ${preview.dialogueCount}'),
              const SizedBox(height: 10),
              for (final s in preview.scenes.take(8))
                Text('• ${s.heading} — блоков: ${s.blocks.length}',
                    style: const TextStyle(fontSize: 12.5)),
              if (preview.scenes.length > 8)
                const Text('…', style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              const Text(
                  'Сцены будут добавлены в конец проекта. Повторный импорт '
                  'создаст дубли. Действие отменяется одним Ctrl+Z.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E))),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Добавить в проект')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref
          .read(shotControllerProvider.notifier)
          .importScriptScenes(preview.scenes);
    }
  }

  /// Сборка сцены из сценария с предпросмотром (Фаза 2, шаг 2.6):
  /// план считается чистой функцией, проект меняется после подтверждения.
  Future<void> _assembleFromScript() async {
    final structure = ref.read(shotControllerProvider);
    final script = structure.currentScriptScene;
    if (script == null) return;
    final paired =
        structure.scenes.where((s) => s.id == script.id).firstOrNull;
    if (paired == null) return;
    final plan = planScriptAssembly(
      script: script,
      scene: ref.read(sceneControllerProvider),
      pairedScene: paired,
    );
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Собрать сцену из сценария'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (plan.isEmpty)
              Text(script.blocks.isEmpty
                  ? 'В сцене нет блоков для сборки.'
                  : 'Новых блоков для сборки нет — всё уже собрано '
                      '(пропущено: ${plan.skippedDuplicates}).')
            else ...[
              Text('Персонажей: +${plan.newCharacters.length}'),
              Text('Актёров: +${plan.newActors.length}'),
              Text('Реплик: +${plan.newReplicas.length}'),
              Text('Маркеров: +${plan.newMarkers.length}'),
              Text('Кадров: +${plan.newShots.length}'),
              if (plan.skippedDuplicates > 0)
                Text('Пропущено уже собранных блоков: '
                    '${plan.skippedDuplicates}'),
              const SizedBox(height: 10),
              const Text(
                  'Новые кадры появятся в этой сцене раскадровки. '
                  'Отмена — одним Ctrl+Z.',
                  style:
                      TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E))),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed:
                  plan.isEmpty ? null : () => Navigator.of(ctx).pop(true),
              child: const Text('Собрать')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref
          .read(shotControllerProvider.notifier)
          .applyScriptAssembly(script.id, plan);
    }
  }

  void _showImportError(String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт сценария'),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Понятно')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    final scriptScene = structure.currentScriptScene ??
        (structure.scriptScenes.isEmpty ? null : structure.scriptScenes.first);

    if (scriptScene == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Сценария пока нет',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              const Text(
                  'Сцену и её блоки можно создать и править вручную — или импортировать сценарий из файла кнопкой ниже.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF9E9E9E))),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () => ref
                    .read(shotControllerProvider.notifier)
                    .addScene('Сцена ${structure.scenes.length + 1}'),
                child: const Text('＋ Сцена вручную'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _importScript,
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text('Импорт сценария (txt/fdx/docx)'),
              ),
            ],
          ),
        ),
      );
    }

    // Синхронизация текстового поля с состоянием при внешних изменениях
    // (смена сцены, undo) — только когда поле не в фокусе.
    if (_sceneId != scriptScene.id ||
        (!_headingFocus.hasFocus && _headingCtrl.text != scriptScene.heading)) {
      _sceneId = scriptScene.id;
      _headingRecorded = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _headingCtrl.text != scriptScene.heading) {
          _headingCtrl.text = scriptScene.heading;
        }
      });
    }

    final pairedScene = structure.scenes
        .where((s) => s.id == scriptScene.id)
        .firstOrNull;
    final blocks = scriptScene.sortedBlocks;
    final controller = ref.read(shotControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _headingCtrl,
            focusNode: _headingFocus,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(
              hintText: 'Заголовок сцены (ИНТ./ЭКСТ. …)',
              isDense: true,
              border: InputBorder.none,
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF38332A)),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: AppTheme.primary, width: 1.5),
              ),
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (value) {
              controller.renameScriptSceneHeading(scriptScene.id, value,
                  record: !_headingRecorded);
              _headingRecorded = true;
            },
          ),
          const SizedBox(height: 10),
          Expanded(
            child: blocks.isEmpty
                ? const Center(
                    child: Text(
                        'Блоков пока нет. Добавьте действие, реплику или ремарку кнопками ниже.',
                        style: TextStyle(color: Color(0xFF9E9E9E))),
                  )
                : ListView.builder(
                    itemCount: blocks.length,
                    itemBuilder: (_, i) => _ScriptBlockRow(
                      key: ValueKey(blocks[i].id),
                      sceneId: scriptScene.id,
                      block: blocks[i],
                      canMoveUp: i > 0,
                      canMoveDown: i < blocks.length - 1,
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final kind in kScriptBlockKinds)
                OutlinedButton.icon(
                  onPressed: () => controller.addScriptBlock(scriptScene.id, kind),
                  icon: const Icon(Icons.add, size: 15),
                  label: Text(scriptBlockKindLabel(kind),
                      style: const TextStyle(fontSize: 12.5)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _assembleFromScript,
                icon: const Icon(Icons.movie_outlined, size: 15),
                label: const Text('Собрать сцену из сценария',
                    style: TextStyle(fontSize: 12.5)),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _importScript,
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: const Text('Импорт сценария…',
                    style: TextStyle(fontSize: 12.5)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Кадров в сцене: ${pairedScene?.shots.length ?? 0}.',
                  style: const TextStyle(
                      fontSize: 12.5, color: Color(0xFF9E9E9E)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Строка блока сценария: вид, персонаж (для реплики), текст, порядок, удаление.
class _ScriptBlockRow extends ConsumerStatefulWidget {
  final String sceneId;
  final ScriptBlock block;
  final bool canMoveUp;
  final bool canMoveDown;

  const _ScriptBlockRow({
    super.key,
    required this.sceneId,
    required this.block,
    required this.canMoveUp,
    required this.canMoveDown,
  });

  @override
  ConsumerState<_ScriptBlockRow> createState() => _ScriptBlockRowState();
}

class _ScriptBlockRowState extends ConsumerState<_ScriptBlockRow> {
  late final _charCtrl = TextEditingController(text: widget.block.character);
  late final _textCtrl = TextEditingController(text: widget.block.text);
  final _charFocus = FocusNode();
  final _textFocus = FocusNode();
  bool _recorded = false;

  void _onFocus() {
    if (_charFocus.hasFocus || _textFocus.hasFocus) _recorded = false;
  }

  @override
  void initState() {
    super.initState();
    _charFocus.addListener(_onFocus);
    _textFocus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant _ScriptBlockRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.block.text != oldWidget.block.text && !_textFocus.hasFocus) {
      _textCtrl.text = widget.block.text;
    }
    if (widget.block.character != oldWidget.block.character &&
        !_charFocus.hasFocus) {
      _charCtrl.text = widget.block.character;
    }
  }

  @override
  void dispose() {
    _charCtrl.dispose();
    _textCtrl.dispose();
    _charFocus.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _changed({String? character, String? text}) {
    ref.read(shotControllerProvider.notifier).updateScriptBlock(
          widget.sceneId,
          widget.block.id,
          character: character,
          text: text,
          record: !_recorded,
        );
    _recorded = true;
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(shotControllerProvider.notifier);
    final block = widget.block;
    InputDecoration decoration(String hint) => InputDecoration(
          hintText: hint,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          filled: true,
          fillColor: const Color(0xFF26282E),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: const Color(0xFF38332A)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: const Color(0xFF38332A)),
          ),
        );

    Widget smallBtn(IconData icon, VoidCallback? onPressed) => IconButton(
          icon: Icon(icon, size: 16),
          onPressed: onPressed,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          padding: EdgeInsets.zero,
          tooltip: onPressed == null ? null : '',
        );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButton<String>(
            value: block.kind,
            isDense: true,
            dropdownColor: const Color(0xFF2A2D33),
            style: const TextStyle(fontSize: 12.5, color: Colors.white),
            underline: const SizedBox.shrink(),
            items: [
              for (final kind in kScriptBlockKinds)
                DropdownMenuItem(
                    value: kind, child: Text(scriptBlockKindLabel(kind))),
            ],
            onChanged: (value) {
              if (value == null) return;
              controller.updateScriptBlock(
                  widget.sceneId, block.id, kind: value);
              _recorded = true;
            },
          ),
          const SizedBox(width: 6),
          if (block.kind == kScriptBlockDialogue) ...[
            SizedBox(
              width: 150,
              child: TextField(
                controller: _charCtrl,
                focusNode: _charFocus,
                style: const TextStyle(fontSize: 13),
                decoration: decoration('Персонаж'),
                onChanged: (v) => _changed(character: v),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: TextField(
              controller: _textCtrl,
              focusNode: _textFocus,
              style: const TextStyle(fontSize: 13),
              maxLines: 4,
              minLines: 1,
              decoration: decoration(switch (block.kind) {
                kScriptBlockDialogue => 'Реплика…',
                kScriptBlockRemark => 'Ремарка…',
                _ => 'Действие…',
              }),
              onChanged: (v) => _changed(text: v),
            ),
          ),
          smallBtn(Icons.keyboard_arrow_up,
              widget.canMoveUp
                  ? () => controller.moveScriptBlock(
                      widget.sceneId, block.id, -1)
                  : null),
          smallBtn(Icons.keyboard_arrow_down,
              widget.canMoveDown
                  ? () =>
                      controller.moveScriptBlock(widget.sceneId, block.id, 1)
                  : null),
          smallBtn(
              Icons.delete_outline,
              () => controller.deleteScriptBlock(
                  widget.sceneId, block.id)),
        ],
      ),
    );
  }
}

/// Центр раздела «Экспорт»: существующие действия экспорта, без изменений логики.
class _ExportSectionView extends StatelessWidget {
  final VoidCallback onExportPlan;
  final VoidCallback onExportTiled;
  final VoidCallback onExportDmx;
  final VoidCallback onExportShots;
  final VoidCallback onExportCalendar;
  final VoidCallback onExportAnimation;
  final VoidCallback onExportDirectorPdf;
  final VoidCallback onExportLightStatement;
  final VoidCallback onExportAnimatic;
  final VoidCallback onExportShotPrompt;
  final VoidCallback onOpenAiAgent;
  final VoidCallback onOpenHelp;

  const _ExportSectionView({
    required this.onExportDirectorPdf,
    required this.onExportLightStatement,
    required this.onExportAnimatic,
    required this.onExportShotPrompt,
    required this.onOpenAiAgent,
    required this.onOpenHelp,
    required this.onExportPlan,
    required this.onExportTiled,
    required this.onExportDmx,
    required this.onExportShots,
    required this.onExportCalendar,
    required this.onExportAnimation,
  });

  @override
  Widget build(BuildContext context) {
    Widget row(String title, String subtitle, VoidCallback onTap,
        {bool enabled = true}) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF26282E),
          border: Border.all(color: const Color(0xFF38332A)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12.5, color: Color(0xFF9E9E9E))),
                ],
              ),
            ),
            ElevatedButton(
                onPressed: enabled ? onTap : null,
                child: const Text('Создать…')),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        row('Режиссёрский PDF', 'По кадрам: номер, миниатюра, план, крупность, камера, движение, реплики.', onExportDirectorPdf),
        row('Световая ведомость по кадрам', 'Приборы каждого кадра: мощность, CCT, гель, DMX, позиция. Excel или PDF.', onExportLightStatement),
        row('Планы и печать', 'PNG/PDF по текущей сцене.', onExportPlan),
        row('Тайловый план', 'Многостраничная печать на A4/A3.', onExportTiled),
        row('Патч DMX', 'CSV / grandMA2 / grandMA3 XML / Excel.', onExportDmx),
        row('Список кадров (shot list)', 'Excel или PDF/album.', onExportShots),
        row('Расписание съёмок (.ics)', 'Календарный файл.', onExportCalendar),
        row('Аниматик из камеры (MP4)', 'Клипы кадров из 3D: камера, движение актёров, свет по ключам. Нужен открытый 3D-вид в раскадровке.', onExportAnimatic),
        row('Промпт для нейросети (кадр)', 'Шаблонная сборка EN/RU из данных кадра + пакет референсов. Без ИИ.', onExportShotPrompt),
        row('ИИ-агент', 'Чат с инструментами проекта (сводка, промпт, сборка сцены, карточки). Мутации — только с вашего подтверждения. Нужны ключи GP_LLM_* или локальный Strata.', onOpenAiAgent),
        row('Справка и горячие клавиши', 'Клавиши, файлы проекта и честные ограничения приложения.', onOpenHelp),
        row('Анимация плана (MP4)', 'План сверху по маршрутам актёров (прежний экспортёр).', onExportAnimation),
        const SizedBox(height: 8),
        const Text(
            'Если данных для документа не хватает, приложение покажет ошибку вместо пустого файла.',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF9E9E9E))),
      ],
    );
  }
}

/// Пустое состояние «Локации»: первое действие вместо голой сетки.
/// Стартовый экран на пустом проекте (Фаза 1): что делает программа, куда нажать.
class _WelcomeOverlay extends StatelessWidget {
  final VoidCallback onNewProject;
  final VoidCallback onOpen;
  final VoidCallback onOpenExample;

  const _WelcomeOverlay({
    required this.onNewProject,
    required this.onOpen,
    required this.onOpenExample,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black54,
      alignment: Alignment.center,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560),
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF22252B),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF38332A)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Gaffer's Spark",
                style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary)),
            const SizedBox(height: 8),
            const Text(
                'Редактор схем освещения для препродакшна кино: '
                'комната → актёры → кадры → свет.',
                style: TextStyle(fontSize: 13, height: 1.4)),
            const SizedBox(height: 14),
            const Text(
                'Сценарий → Локация → Мизансцена → Раскадровка → Свет',
                style: TextStyle(fontSize: 13, color: AppTheme.primaryBright)),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ElevatedButton(
                    onPressed: onNewProject,
                    child: const Text('Новый проект')),
                OutlinedButton(
                    onPressed: onOpen, child: const Text('Открыть…')),
                OutlinedButton(
                    onPressed: onOpenExample,
                    child: const Text('Открыть пример: кухня')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationEmptyState extends StatelessWidget {
  final VoidCallback onRoomBySize;
  final VoidCallback onWallTool;
  final VoidCallback onImportDxf;

  const _LocationEmptyState({
    required this.onRoomBySize,
    required this.onWallTool,
    required this.onImportDxf,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF26282E).withValues(alpha: 0.95),
            border: Border.all(color: const Color(0xFFFFB300)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Локации ещё нет',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text(
                  'Создайте комнату по размерам или нарисуйте первую стену. Точную длину стены можно будет задать в свойствах.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFCCCCCC))),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton(
                      onPressed: onRoomBySize,
                      child: const Text('Комната по размерам…')),
                  OutlinedButton(
                      onPressed: onWallTool,
                      child: const Text('Стена (W)')),
                  OutlinedButton(
                      onPressed: onImportDxf,
                      child: const Text('Импорт DXF…')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
