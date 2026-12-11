import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../controllers/canvas_controller.dart';
import '../controllers/cloud_sync_provider.dart';
import '../controllers/panel_size_controller.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/fixture.dart';
import '../services/calendar_exporter.dart';
import '../services/dmx_patch_exporter.dart';
import '../services/keyboard_shortcuts.dart';
import '../services/library_manager.dart';
import '../services/plan_exporter.dart';
import '../services/production_schedule.dart';
import '../services/project_serializer.dart';
import '../services/scene_controller.dart';
import '../services/selection_controller.dart';
import '../services/shot_controller.dart';
import '../services/shot_list_exporter.dart';
import '../services/shot_list_generator.dart';
import '../services/undo_manager.dart';
import '../services/auto_keyframe_service.dart';
import '../services/animation_engine.dart';
import '../models/animation/keyframe.dart';
import 'canvas/canvas_view.dart';
import 'dialogs/animation_export_dialog.dart';
import 'dialogs/dxf_import_dialog.dart';
import 'properties/actor_properties_panel.dart';
import 'properties/camera_properties_panel.dart';
import 'properties/fixture_properties_panel.dart';
import 'properties/opening_properties_panel.dart';
import 'properties/wall_properties_panel.dart';
import 'properties/note_properties_panel.dart';
import 'widgets/cloud_sync_status_widget.dart';
import 'widgets/color_accuracy_indicator.dart';
import 'widgets/onboarding_overlay.dart';
import 'widgets/split_view_panel.dart';
import 'widgets/timeline_widget.dart';
import 'widgets/resize_handle.dart';
import 'panels/floor_selector_panel.dart';
import '../services/split_view_controller.dart';

// Provider for timeline expanded state
final _timelineExpandedProvider = StateProvider<bool>((ref) => true);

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
      if (mounted) showOnboardingIfNeeded(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final splitState = ref.watch(splitViewControllerProvider);
    final selection = ref.watch(selectionControllerProvider);
    final timelineExpanded = ref.watch(_timelineExpandedProvider);
    final panelSizes = ref.watch(panelSizeControllerProvider);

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
        backgroundColor: const Color(0xFF1A1A1A),
        body: _ConflictSnackbarListener(
          child: Column(
            children: [
              // Menu bar
              _MenuBar(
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
              // Toolbar
              const _Toolbar(),
              // Main body - with resizable panels
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left panel - resizable
                    SizedBox(
                      width: panelSizes.leftPanelWidth,
                      child: const _LeftPanel(),
                    ),
                    // Horizontal resize handle (left panel ↔ canvas)
                    HorizontalResizeHandle(
                      onResize: (delta) {
                        ref
                            .read(panelSizeControllerProvider.notifier)
                            .setLeftPanelWidth(
                                panelSizes.leftPanelWidth + delta);
                      },
                    ),
                    // Center: canvas + statusbar + timeline
                    Expanded(
                      child: Column(
                        children: [
                          const FloorSelectorPanel(),
                          Expanded(
                            child: splitState.isActive
                                ? const SplitViewPanel()
                                : const _CanvasDropTarget(child: CanvasView()),
                          ),
                          const _StatusBar(),
                          // Vertical resize handle (canvas ↔ timeline)
                          VerticalResizeHandle(
                            onResize: (delta) {
                              ref
                                  .read(panelSizeControllerProvider.notifier)
                                  .setTimelineHeight(
                                      panelSizes.timelineHeight - delta);
                            },
                          ),
                          // Timeline - resizable
                          SizedBox(
                            height: panelSizes.timelineHeight,
                            child: _TimelinePanel(
                              expanded: timelineExpanded,
                              onToggle: () => ref
                                  .read(_timelineExpandedProvider.notifier)
                                  .state = !timelineExpanded,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Horizontal resize handle (canvas ↔ right panel)
                    HorizontalResizeHandle(
                      onResize: (delta) {
                        ref
                            .read(panelSizeControllerProvider.notifier)
                            .setRightPanelWidth(
                                panelSizes.rightPanelWidth - delta);
                      },
                    ),
                    // Right panel: inspector - resizable
                    SizedBox(
                      width: panelSizes.rightPanelWidth,
                      child: _PropertiesPanel(selection: selection),
                    ),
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
          dialogTitle: 'Save Project',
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
      if (context.mounted) _showError(context, 'Save error: $e');
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Project saved'), duration: Duration(seconds: 2)),
      );
    }
  }

  Future<void> _openProject(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Project',
      type: FileType.custom,
      allowedExtensions: ['gpd'],
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null) return;
    try {
      await ref.read(projectServiceProvider).load(path);
    } catch (e) {
      if (context.mounted) _showError(context, 'Load error: $e');
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Project loaded'), duration: Duration(seconds: 2)),
      );
    }
  }

  void _newProject(BuildContext context) {
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Project'),
        content:
            const Text('Create a new project? Unsaved changes will be lost.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create')),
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
          .printPlan(canvasRepaintKey, title: "Gaffer's Pad — Lighting Plan");
    } catch (e) {
      if (context.mounted) _showError(context, 'Print error: $e');
    }
  }

  Future<void> _printTiledPlan(BuildContext context) async {
    final result = await showDialog<_TiledPrintConfig>(
        context: context, builder: (ctx) => const _TiledPrintDialog());
    if (result == null) return;
    try {
      await ref.read(planExporterProvider).printTiled(
            canvasRepaintKey,
            title: "Gaffer's Pad — Lighting Plan",
            tilesX: result.tilesX,
            tilesY: result.tilesY,
            paperSize: result.paperSize,
            overlapFraction: result.overlapFraction,
          );
    } catch (e) {
      if (context.mounted) _showError(context, 'Tiled print error: $e');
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
            dialogTitle: 'DMX Patch (CSV)',
            fileName: 'dmx_patch.csv',
            type: FileType.custom,
            allowedExtensions: ['csv']);
      case DmxExportFormat.grandMa2Xml:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'DMX Patch (grandMA2)',
            fileName: 'dmx_patch_ma2.xml',
            type: FileType.custom,
            allowedExtensions: ['xml']);
      case DmxExportFormat.grandMa3Xml:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'DMX Patch (grandMA3)',
            fileName: 'dmx_patch_ma3.xml',
            type: FileType.custom,
            allowedExtensions: ['xml']);
      case DmxExportFormat.excel:
        path = await FilePicker.platform.saveFile(
            dialogTitle: 'DMX Patch (Excel)',
            fileName: 'dmx_patch.xlsx',
            type: FileType.custom,
            allowedExtensions: ['xlsx']);
    }
    if (path == null) return;
    try {
      await ref.read(dmxPatchExporterProvider).export(path, config.format);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('DMX patch exported'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'DMX error: $e');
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
              dialogTitle: 'Shot List (Excel)',
              fileName: 'shot_list.xlsx',
              type: FileType.custom,
              allowedExtensions: ['xlsx']);
          if (path == null) return;
          await exporter.exportToExcel(document, path);
        case ShotListExportFormat.pdf:
          final path = await FilePicker.platform.saveFile(
              dialogTitle: 'Shot List (PDF)',
              fileName: 'shot_list.pdf',
              type: FileType.custom,
              allowedExtensions: ['pdf']);
          if (path == null) return;
          await exporter.exportToPdf(document, path);
        case ShotListExportFormat.batchPdf:
          final path = await FilePicker.platform.saveFile(
              dialogTitle: 'PDF Album',
              fileName: 'shot_album.pdf',
              type: FileType.custom,
              allowedExtensions: ['pdf']);
          if (path == null) return;
          await exporter.exportBatchAlbum(document, path);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Shot list exported'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Export error: $e');
    }
  }

  Future<void> _importDxf(BuildContext context) async {
    final result = await showDialog<DxfImportResult>(
        context: context, builder: (ctx) => const DxfImportDialog());
    if (result == null || result.walls.isEmpty) return;
    ref.read(sceneControllerProvider.notifier).update((scene) {
      var updated = scene;
      for (final wall in result.walls) {
        updated = updated.addWall(wall);
      }
      return updated;
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Imported ${result.walls.length} walls'),
          duration: const Duration(seconds: 3)));
    }
  }

  Future<void> _exportAnimation(BuildContext context) async {
    await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const AnimationExportDialog());
  }

  Future<void> _exportCalendar(BuildContext context) async {
    final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Schedule (.ics)',
        fileName: 'schedule.ics',
        type: FileType.custom,
        allowedExtensions: ['ics']);
    if (path == null) return;
    try {
      final schedule = ref.read(productionScheduleProvider);
      await ref.read(calendarExporterProvider).saveICSFile(schedule, path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Schedule exported'),
            duration: Duration(seconds: 2)));
      }
    } catch (e) {
      if (context.mounted) _showError(context, 'Error: $e');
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
      color: const Color(0xFF252525),
      child: Row(
        children: [
          const SizedBox(width: 8),
          const Text("Gaffer's Pad",
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4FC3F7))),
          const SizedBox(width: 16),
          // File menu
          menuBtn('File', [
            const PopupMenuItem(value: 'new', child: Text('New  Ctrl+N')),
            const PopupMenuItem(value: 'open', child: Text('Open…  Ctrl+O')),
            const PopupMenuItem(value: 'save', child: Text('Save  Ctrl+S')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'import_dxf', child: Text('Import DXF…')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'export_plan', child: Text('Export Plan (PNG/PDF)…')),
            const PopupMenuItem(
                value: 'export_tiled', child: Text('Tiled Print…')),
            const PopupMenuItem(value: 'export_dmx', child: Text('DMX Patch…')),
            const PopupMenuItem(
                value: 'export_shots', child: Text('Shot List…')),
            const PopupMenuItem(
                value: 'export_calendar', child: Text('Schedule (.ics)…')),
            const PopupMenuItem(
                value: 'export_animation', child: Text('Animation (MP4)…')),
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
          menuBtn('Edit', [
            PopupMenuItem(
                value: 'undo',
                enabled: ref.watch(undoManagerProvider).canUndo,
                child: const Text('Undo  Ctrl+Z')),
            PopupMenuItem(
                value: 'redo',
                enabled: ref.watch(undoManagerProvider).canRedo,
                child: const Text('Redo  Ctrl+Y')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'deselect', child: Text('Deselect All')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'delete', child: Text('Delete  Delete')),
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
          menuBtn('View', [
            const PopupMenuItem(
                value: 'zoom_reset', child: Text('Reset Zoom  0')),
            const PopupMenuItem(value: 'zoom_in', child: Text('Zoom In  +')),
            const PopupMenuItem(value: 'zoom_out', child: Text('Zoom Out  -')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'split', child: Text('Compare Scenes')),
          ], (v) {
            switch (v) {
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
          menuBtn('Tools', [
            const PopupMenuItem(value: 'select', child: Text('Select  V')),
            const PopupMenuItem(value: 'wall', child: Text('Wall  W')),
            const PopupMenuItem(value: 'door', child: Text('Door  D')),
            const PopupMenuItem(value: 'window', child: Text('Window')),
            const PopupMenuItem(value: 'fixture', child: Text('Fixture  F')),
            const PopupMenuItem(value: 'actor', child: Text('Actor  A')),
            const PopupMenuItem(value: 'camera', child: Text('Camera  C')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'measure', child: Text('Measurement  M')),
            const PopupMenuItem(value: 'sketch', child: Text('Sketch  S')),
            const PopupMenuItem(value: 'note', child: Text('Note  N')),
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
          menuBtn('Help', [
            const PopupMenuItem(value: 'onboarding', child: Text('Tutorial…')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: 'about', child: Text("About Gaffer's Pad")),
          ], (v) {
            switch (v) {
              case 'onboarding':
                onShowOnboarding();
              case 'about':
                showAboutDialog(
                    context: context,
                    applicationName: "Gaffer's Pad",
                    applicationVersion: '1.0.0',
                    applicationLegalese: 'Professional Lighting Layout Editor');
            }
          }),
          const Spacer(),
          const CloudSyncStatusIndicator(),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

// ── Toolbar ───────────────────────────────────────────────────────────────

class _Toolbar extends ConsumerWidget {
  const _Toolbar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeTool = ref.watch(activeToolProvider);
    final undoState = ref.watch(undoManagerProvider);
    final viewport = ref.watch(canvasControllerProvider);
    final isMeasuring = ref.watch(measurementToolProvider) != null;
    final isSketchActive = ref.watch(sketchToolActiveProvider);
    final isNoteActive = ref.watch(noteToolActiveProvider);
    final splitState = ref.watch(splitViewControllerProvider);

    void setTool(ActiveTool tool) {
      ref.read(activeToolProvider.notifier).state = tool;
      ref.read(measurementToolProvider.notifier).state = null;
      ref.read(noteToolActiveProvider.notifier).state = false;
      ref.read(sketchToolActiveProvider.notifier).state = false;
    }

    final primary = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.secondary;

    Widget toolBtn(IconData icon, String label, ActiveTool tool) {
      final isActive = activeTool == tool &&
          !isMeasuring &&
          !isSketchActive &&
          !isNoteActive;
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: () => setTool(tool),
          child: Container(
            width: 32,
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
            child: Icon(icon,
                size: 18, color: isActive ? primary : const Color(0xFF9E9E9E)),
          ),
        ),
      );
    }

    Widget toggleBtn(
        IconData icon, String label, bool isActive, VoidCallback onTap) {
      final color = isActive ? secondary : const Color(0xFF9E9E9E);
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          child: Container(
            width: 32,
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
      height: 40,
      color: const Color(0xFF2A2A2A),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          toolBtn(Icons.open_with, 'Select (V)', ActiveTool.select),
          toolBtn(Icons.straighten, 'Wall (W)', ActiveTool.wall),
          toolBtn(Icons.door_front_door_outlined, 'Door (D)', ActiveTool.door),
          toolBtn(Icons.window_outlined, 'Window (O)', ActiveTool.window),
          toolBtn(Icons.lightbulb_outline, 'Fixture (F)', ActiveTool.fixture),
          toolBtn(Icons.person_outline, 'Actor (A)', ActiveTool.actor),
          toolBtn(Icons.camera_alt_outlined, 'Camera (C)', ActiveTool.camera),
          Container(
              width: 1,
              height: 24,
              color: Colors.white12,
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          toggleBtn(Icons.square_foot_outlined, 'Measure (M)', isMeasuring, () {
            if (isMeasuring) {
              ref.read(measurementToolProvider.notifier).state = null;
            } else {
              ref.read(measurementToolProvider.notifier).state =
                  createMeasurementTool(ref);
            }
          }),
          toggleBtn(Icons.edit_outlined, 'Sketch (S)', isSketchActive, () {
            ref.read(sketchToolActiveProvider.notifier).state = !isSketchActive;
          }),
          toggleBtn(Icons.sticky_note_2_outlined, 'Note (N)', isNoteActive, () {
            ref.read(noteToolActiveProvider.notifier).state = !isNoteActive;
          }),
          Container(
              width: 1,
              height: 24,
              color: Colors.white12,
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          Tooltip(
            message: 'Undo  Ctrl+Z',
            child: IconButton(
              icon: const Icon(Icons.undo, size: 18),
              onPressed: undoState.canUndo
                  ? () => ref.read(undoManagerProvider.notifier).undo()
                  : null,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
            ),
          ),
          Tooltip(
            message: 'Redo  Ctrl+Y',
            child: IconButton(
              icon: const Icon(Icons.redo, size: 18),
              onPressed: undoState.canRedo
                  ? () => ref.read(undoManagerProvider.notifier).redo()
                  : null,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
            ),
          ),
          const Spacer(),
          Container(
              width: 1,
              height: 24,
              color: Colors.white12,
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          Tooltip(
            message: 'Reset zoom  0',
            child: InkWell(
              onTap: () =>
                  ref.read(canvasControllerProvider.notifier).resetZoom(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '${(viewport.zoom * 100).round()}%',
                  style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF9E9E9E),
                      fontFamily: 'monospace'),
                ),
              ),
            ),
          ),
          Tooltip(
            message: 'Fit view',
            child: IconButton(
              icon: const Icon(Icons.fit_screen, size: 16),
              onPressed: () =>
                  ref.read(canvasControllerProvider.notifier).resetZoom(),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
            ),
          ),
          Container(
              width: 1,
              height: 24,
              color: Colors.white12,
              margin: const EdgeInsets.symmetric(horizontal: 6)),
          Tooltip(
            message: 'Compare Scenes',
            child: IconButton(
              icon: Icon(Icons.compare,
                  size: 18, color: splitState.isActive ? primary : null),
              onPressed: () =>
                  ref.read(splitViewControllerProvider.notifier).toggle(),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

class _LeftPanel extends StatefulWidget {
  const _LeftPanel();

  @override
  State<_LeftPanel> createState() => _LeftPanelState();
}

class _LeftPanelState extends State<_LeftPanel> {
  static const double _navHeight = 200.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: Color(0xFF222222),
        border: Border(right: BorderSide(color: Colors.white10)),
      ),
      child: const Column(
        children: [
          Expanded(child: _LibraryPanel()),
          Divider(height: 1, color: Colors.white12),
          SizedBox(height: _navHeight, child: _SceneNavigator()),
        ],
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
              hintText: 'Search fixtures…',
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
                child: Text('Error: $e', style: const TextStyle(fontSize: 11))),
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
            color: const Color(0xFF2196F3),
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
          border: Border(bottom: BorderSide(color: Colors.white10))),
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
              const Text('Scenes',
                  style: TextStyle(
                      fontSize: 10,
                      color: Colors.white38,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8)),
              const Spacer(),
              InkWell(
                onTap: () => ref
                    .read(shotControllerProvider.notifier)
                    .addScene('Scene ${project.scenes.length + 1}'),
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
        title: const Text('Rename Scene'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (ctrl.text.trim().isNotEmpty) {
                ref
                    .read(shotControllerProvider.notifier)
                    .renameScene(scene.id, ctrl.text.trim());
              }
            },
            child: const Text('Rename'),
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

// ── Timeline panel ────────────────────────────────────────────────────────

class _TimelinePanel extends ConsumerWidget {
  final bool expanded;
  final VoidCallback onToggle;

  const _TimelinePanel({required this.expanded, required this.onToggle});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const TimelineWidget();
  }
}

// ── Status bar ────────────────────────────────────────────────────────────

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
          const CloudSyncStatusIndicator(),
          const SizedBox(width: 10),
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
          Text(
            'Zoom: ${(viewport.zoom * 100).round()}%',
            style: const TextStyle(fontSize: 10, color: Color(0xFF666666)),
          ),
          const SizedBox(width: 10),
          const ColorAccuracyIndicator(),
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

    if (isSketchActive) return const SizedBox.shrink();

    Widget? panel;

    if (selection.isSingle) {
      final obj = selection.single!;
      switch (obj.type) {
        case SelectionType.wall:
          if (obj.index < scene.walls.length) {
            panel = WallPropertiesPanel(wallIndex: obj.index);
          }
        case SelectionType.opening:
          if (obj.index < scene.openings.length) {
            panel = OpeningPropertiesPanel(openingIndex: obj.index);
          }
        case SelectionType.fixture:
          if (obj.index < scene.fixtures.length) {
            panel = FixturePropertiesPanel(fixtureIndex: obj.index);
          }
        case SelectionType.actor:
          if (obj.index < scene.actors.length) {
            panel = ActorPropertiesPanel(actorIndex: obj.index);
          }
        case SelectionType.camera:
          if (obj.index < scene.cameras.length) {
            panel = CameraPropertiesPanel(cameraIndex: obj.index);
          }
        case SelectionType.note:
          if (obj.index < scene.notes.length) {
            panel = NotePropertiesPanel(noteIndex: obj.index);
          }
        default:
          break;
      }
    }

    if (panel == null) return const SizedBox.shrink();

    return SizedBox(width: 260, child: panel);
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
      title: const Text('Tiled Print'),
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
                      const Text('Columns', style: TextStyle(fontSize: 12)),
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
                      const Text('Rows', style: TextStyle(fontSize: 12)),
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
            child: const Text('Cancel')),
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
            child: const Text('Cancel')),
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
      title: const Text('Export Shot List'),
      content: DropdownButtonFormField<ShotListExportFormat>(
        initialValue: _format,
        decoration: const InputDecoration(labelText: 'Format'),
        items: const [
          DropdownMenuItem(
              value: ShotListExportFormat.excel, child: Text('Excel')),
          DropdownMenuItem(value: ShotListExportFormat.pdf, child: Text('PDF')),
          DropdownMenuItem(
              value: ShotListExportFormat.batchPdf,
              child: Text('PDF Album (all shots)')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _format = v);
        },
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () =>
              Navigator.pop(context, _ShotListExportConfig(_format)),
          child: const Text('Export'),
        ),
      ],
    );
  }
}
