# Design Document: AI Previs Generation

## Overview

The AI Previs Generation module embeds ComfyUI Portable as a fully hidden local
AI backend to generate photorealistic previs images and video directly inside
GaffersPad. Users interact through an AI Hub tab and "Generate Frame" / 
"Generate Animation" buttons placed on the 2D editor toolbar and the timeline panel.

From the user's perspective the module is a first-class GaffersPad feature — no
console windows, no ComfyUI URLs, no model path configuration. Every installation,
model download, GPU detection, and process lifecycle event is managed silently by
Dart services running inside the app, with Riverpod state driving UI updates.

The module is implemented in three phases:

| Phase | Scope |
|-------|-------|
| MVP | Installer, ProcessManager, GpuDetector, Static Shot workflow, basic AI Hub |
| Phase 1 | LLM autoprompt, Shot-with-Motion, VideoGen, Batch, Undo/Redo, Gallery |
| Phase 2 | Storyboard Style, custom workflow import, auto-update, IP-Adapter, Pose ControlNet |


## Architecture

### High-Level System Diagram

```
┌────────────────────────────────────────────────────────────┐
│                        GaffersPad Flutter App              │
│                                                            │
│  ┌──────────────┐  ┌────────────────┐  ┌───────────────┐  │
│  │  AI Hub UI   │  │ 2D Editor /    │  │   Timeline    │  │
│  │  (AiHubView) │  │ Canvas Toolbar │  │   Toolbar     │  │
│  └──────┬───────┘  └───────┬────────┘  └──────┬────────┘  │
│         │                  │                   │           │
│         └──────────────────┼───────────────────┘           │
│                            │ Riverpod                       │
│                            ▼                               │
│  ┌─────────────────────────────────────────────────────┐   │
│  │               AiStateNotifier (AiState)             │   │
│  │  AiBackendStatus │ GenerationStatus │ ModelRegistry  │   │
│  └──────┬──────────────────┬───────────────────────────┘   │
│         │                  │                               │
│  ┌──────▼────────┐  ┌──────▼──────────────────────────┐   │
│  │ ProcessManager│  │         WorkflowEngine           │   │
│  │ AiInstaller   │  │  AutopromptEngine  ModelDownloader│  │
│  │ GpuDetector   │  │  ComfyApiClient (dio + ws)        │  │
│  └──────┬────────┘  └──────────────────────────────────┘   │
│         │ dart:io Process.start()                          │
└─────────┼──────────────────────────────────────────────────┘
          │ localhost:8188
          ▼
┌─────────────────────────┐
│   ComfyUI Portable      │
│   (hidden child process)│
│  HTTP + WebSocket API   │
└─────────────────────────┘
```


### Component Responsibilities

| Component | File path | Responsibility |
|-----------|-----------|---------------|
| `ProcessManager` | `lib/services/ai/process_manager.dart` | Start / stop / restart ComfyUI child process, capture stdio to log, health-check every 10 s, exponential-backoff restart |
| `AiInstaller` | `lib/services/ai/ai_installer.dart` | First-run detection, download ComfyUI Portable ZIP, extract with `archive`, manage install progress |
| `ModelDownloader` | `lib/services/ai/model_downloader.dart` | Dio-based download queue with pause/resume, SHA-256 verification, disk-space gate |
| `GpuDetector` | `lib/services/ai/gpu_detector.dart` | PowerShell WMI query on Windows, `system_profiler` on macOS, `/proc/driver/nvidia` on Linux; maps VRAM → generation tier |
| `WorkflowEngine` | `lib/services/ai/workflow_engine.dart` | Load/store workflow JSON templates, substitute PromptContext, POST to `/prompt`, subscribe to WebSocket, cancel via `/interrupt` |
| `AutopromptEngine` | `lib/services/ai/autoprompt_engine.dart` | Extract PromptContext from SceneState, build structured English cinematic prompt, optional LLM expansion via Ollama HTTP API |
| `ComfyApiClient` | `lib/services/ai/comfy_api_client.dart` | Thin wrapper over `dio` + `web_socket_channel`; all ComfyUI HTTP/WS endpoints |
| `AiStateNotifier` | `lib/services/ai/ai_state_notifier.dart` | `StateNotifier<AiState>`; single source of truth for all AI runtime state |
| `AiHubView` | `lib/views/ai/ai_hub_view.dart` | AI Hub tab: model cards, mode cards, gallery, system info, log viewer |
| `AiGenerationRepository` | `lib/services/ai/ai_generation_repository.dart` | Persist / query AI_Generation records in a local JSON index file |


### Integration with Existing Architecture

The AI module follows the same Riverpod `StateNotifierProvider` pattern as
`CanvasController` and `UndoManager`. It reads from `sceneControllerProvider`
(the existing `StateNotifierProvider<SceneController, SceneState>`) to extract
`PromptContext`, and writes AI generation results back through
`AiStateNotifier`.

Undo/Redo integration reuses the existing `UndoManager` mechanism: the AI
undo entry stores the previous `activeGenerationId` for a `Shot`, not a full
`SceneState` snapshot. A new parallel stack `aiUndoStack` inside
`AiStateNotifier` tracks per-Shot generation history independently.

The 2D editor and timeline widgets reference `aiStateProvider` to render
"Generate Frame" / "Generate Animation" buttons and display an inline progress
indicator when generation is active.


## Components and Interfaces

### ProcessManager

```dart
/// Manages the ComfyUI child process lifecycle.
class ProcessManager extends StateNotifier<AiBackendStatus> {
  ProcessManager(this._ref) : super(AiBackendStatus.stopped);

  final Ref _ref;
  Process? _process;
  Timer? _healthTimer;
  int _crashCount = 0;
  DateTime? _firstCrashAt;

  /// Start ComfyUI as a hidden background process.
  Future<void> start() async { ... }

  /// Gracefully stop ComfyUI; force-kill after 5 s.
  Future<void> stop() async { ... }

  /// Restart with exponential backoff (1 s, 2 s, 4 s; max 3 attempts).
  Future<void> _restartWithBackoff() async { ... }

  /// Health-check: GET /system_stats; 5 s timeout.
  Future<bool> _healthCheck() async { ... }

  /// Capture stdout/stderr → rotating log file (max 50 MB).
  void _pipeToLog(Stream<List<int>> stream) { ... }
}

final processManagerProvider =
    StateNotifierProvider<ProcessManager, AiBackendStatus>(
  (ref) => ProcessManager(ref),
);
```

Key Windows implementation detail — `ProcessStartMode.detached` with `CREATE_NO_WINDOW`:

```dart
_process = await Process.start(
  pythonExePath,
  ['main.py', '--port', '8188', '--preview-method', 'auto', '--no-browser'],
  workingDirectory: comfyUiDir,
  mode: ProcessStartMode.normal,  // allows stdio capture
  environment: _buildEnv(),
  // On Windows, use dart:ffi or process_run's runExecutableArguments
  // with startMode to suppress console window
);
```


### AiInstaller

```dart
/// Handles first-run detection, download, and extraction of ComfyUI Portable.
class AiInstaller {
  final ComfyApiClient _client;

  /// Check if ComfyUI is present at the expected install path.
  Future<bool> isInstalled() async { ... }

  /// Returns the platform-specific base directory for AI assets.
  /// Windows: %LocalAppData%\GaffersPad\AI
  /// macOS:   ~/Library/Application Support/GaffersPad/AI
  /// Linux:   ~/.local/share/GaffersPad/AI
  Future<String> get aiBaseDir async { ... }

  /// Run the full install sequence; yields [InstallProgress] events.
  Stream<InstallProgress> install() async* {
    yield InstallProgress(stage: InstallStage.checkingDiskSpace, percent: 0);
    // 1. Verify ≥2 GB free
    // 2. Download ComfyUI Portable ZIP → temp file (yields percent 5–80)
    // 3. Extract with package:archive (yields percent 80–95)
    // 4. Write sentinel file (yields percent 95–100)
    yield InstallProgress(stage: InstallStage.done, percent: 100);
  }

  /// Cancel and clean up a partial install.
  Future<void> cancelInstall() async { ... }
}
```

### ModelDownloader

```dart
/// Downloads and verifies AI model files with pause/resume support.
class ModelDownloader extends StateNotifier<ModelDownloadState> {
  ModelDownloader() : super(const ModelDownloadState());

  final _queue = Queue<ModelDownloadTask>();
  CancelToken? _currentToken;

  /// Enqueue a list of models for sequential download.
  void enqueue(List<ModelDownloadTask> tasks) { ... }

  /// Pause current download (saves byte offset).
  void pause() { ... }

  /// Resume from last byte offset using HTTP Range header.
  Future<void> resume() async { ... }

  /// Cancel current download; delete partial file.
  Future<void> cancel() async { ... }

  /// Verify file integrity via SHA-256.
  Future<bool> verifySha256(String filePath, String expected) async { ... }

  Future<void> _downloadNext() async { ... }
}
```


### GpuDetector

```dart
/// Detects GPU hardware and maps VRAM to a generation tier.
class GpuDetector {
  /// Detect GPU info within [timeout]. Returns null on failure (→ CPU mode).
  Future<GpuInfo?> detect({Duration timeout = const Duration(seconds: 10)}) async {
    return switch (Platform.operatingSystem) {
      'windows' => _detectWindows(),
      'macos'   => _detectMacos(),
      'linux'   => _detectLinux(),
      _          => null,
    };
  }

  Future<GpuInfo?> _detectWindows() async {
    final result = await Process.run('powershell', [
      '-NoProfile', '-Command',
      'Get-WmiObject Win32_VideoController | '
      'Select-Object Name, AdapterRAM | ConvertTo-Json'
    ]);
    // Parse JSON → GpuInfo
  }

  /// Map VRAM in MB to a [GenerationTier].
  GenerationTier tierForVram(int vramMb) {
    if (vramMb < 4096)  return GenerationTier.cpu;
    if (vramMb < 8192)  return GenerationTier.low;    // 4–7 GB
    if (vramMb < 12288) return GenerationTier.mid;    // 8–11 GB
    if (vramMb < 16384) return GenerationTier.high;   // 12–15 GB
    if (vramMb < 24576) return GenerationTier.ultra;  // 16–23 GB
    return GenerationTier.max;                         // 24+ GB
  }
}
```

### ComfyApiClient

```dart
/// Thin wrapper over dio + web_socket_channel for all ComfyUI API calls.
class ComfyApiClient {
  static const _base = 'http://localhost:8188';
  static const _wsUrl = 'ws://localhost:8188/ws';

  final _dio = Dio(BaseOptions(baseUrl: _base));
  WebSocketChannel? _wsChannel;

  Future<Map<String, dynamic>> systemStats() async { ... }
  Future<String> postPrompt(Map<String, dynamic> workflow) async { ... }
  Future<Map<String, dynamic>> getHistory(String promptId) async { ... }
  Future<void> interrupt() async { ... }
  Future<String> uploadImage(String filePath) async { ... }

  /// Connect WebSocket and broadcast messages.
  Stream<ComfyWsEvent> connectWebSocket() { ... }

  /// Reconnect WebSocket on disconnect; retries for up to [maxWait].
  Future<Stream<ComfyWsEvent>> reconnectWebSocket({
    Duration maxWait = const Duration(seconds: 5),
  }) async { ... }
}
```


### WorkflowEngine

```dart
/// Manages built-in and custom ComfyUI workflow templates; executes generations.
class WorkflowEngine extends StateNotifier<GenerationStatus> {
  WorkflowEngine(this._ref, this._client) : super(GenerationStatus.idle);

  final Ref _ref;
  final ComfyApiClient _client;
  final _builtins = <WorkflowKind, WorkflowDefinition>{};

  /// Load all built-in workflow JSON files from app assets on init.
  Future<void> init() async { ... }

  /// Validate and register a user-supplied workflow JSON (max 10 MB).
  Future<void> importCustomWorkflow(String jsonPath) async { ... }

  /// Build parameterised workflow, POST to /prompt, subscribe to WS updates.
  Future<AiGeneration> generate({
    required WorkflowKind kind,
    required PromptContext ctx,
    required String referenceImagePath,
    ControlMaps? controlMaps,
  }) async { ... }

  /// Substitute all template placeholders with runtime values.
  Map<String, dynamic> _applyContext(
    Map<String, dynamic> template,
    PromptContext ctx,
    String refImagePath,
    ControlMaps? maps,
  ) { ... }

  /// Cancel active generation via POST /interrupt.
  Future<void> cancelGeneration() async { ... }

  /// Update only built-in workflows; preserve custom entries.
  Future<void> updateBuiltins(Map<WorkflowKind, WorkflowDefinition> updates) async { ... }
}
```

### AutopromptEngine

```dart
/// Builds a structured cinematic English prompt from SceneState.
class AutopromptEngine {
  final ComfyApiClient _client; // used only for optional LLM call

  /// Collect PromptContext from [scene]. Falls back to first camera if none active.
  PromptContext extractContext(SceneState scene, {String? activeCameraId}) { ... }

  /// Generate base prompt from [ctx]. Always English; max 1000 characters.
  String buildBasePrompt(PromptContext ctx) {
    final buffer = StringBuffer();
    // Section 1: Shot type and angle (camera FOV → lens classification)
    // Section 2: Lighting description (fixture power, gel color, CCT)
    // Section 3: Atmosphere and colour grading
    // Section 4: Technical camera parameters (focal length, f-stop, ISO)
    final result = buffer.toString();
    assert(result.length <= 1000);
    return result;
  }

  /// Optionally expand via Ollama; 10 s timeout falls back to base prompt.
  Future<String> expand(String basePrompt) async { ... }
}
```


### AiStateNotifier

```dart
/// Single Riverpod StateNotifier for all AI runtime state.
class AiStateNotifier extends StateNotifier<AiState> {
  AiStateNotifier(this._ref) : super(AiState.initial());

  final Ref _ref;

  void setBackendStatus(AiBackendStatus status) { ... }
  void setGenerationStatus(GenerationStatus status) { ... }
  void setActiveGeneration(String shotId, AiGeneration gen) { ... }
  void recordGenerationForUndo(String shotId, String? previousGenId) { ... }
  void undoGeneration(String shotId) { ... }
  void redoGeneration(String shotId) { ... }
  void updateVramUsage(double usedGb, double totalGb) { ... }
}

final aiStateProvider = StateNotifierProvider<AiStateNotifier, AiState>(
  (ref) => AiStateNotifier(ref),
);
```


## Data Models

### AiState

```dart
@immutable
class AiState {
  final AiBackendStatus backendStatus;
  final GpuInfo? gpuInfo;
  final GenerationTier tier;
  final GenerationStatus generationStatus;
  final GenerationProgress? currentProgress;
  final Map<String, List<AiGeneration>> generationsByShot; // shotId → history
  final Map<String, String?> activeGenerationByShot;       // shotId → active id
  final Map<String, List<String?>> aiUndoStackByShot;      // shotId → undo stack
  final Map<String, List<String?>> aiRedoStackByShot;      // shotId → redo stack
  final List<AiModel> models;
  final ModelDownloadState downloadState;
  final InstallState installState;
  final double vramUsedGb;
  final double vramTotalGb;
  final String? lastErrorMessage;
  final List<AiLogEntry> recentLog;

  factory AiState.initial() => const AiState(
    backendStatus: AiBackendStatus.stopped,
    tier: GenerationTier.cpu,
    generationStatus: GenerationStatus.idle,
    generationsByShot: {},
    activeGenerationByShot: {},
    aiUndoStackByShot: {},
    aiRedoStackByShot: {},
    models: [],
    downloadState: ModelDownloadState(),
    installState: InstallState(),
    vramUsedGb: 0, vramTotalGb: 0,
    recentLog: [],
  );

  AiState copyWith({ ... });
}
```

### Status Enums

```dart
enum AiBackendStatus { stopped, starting, running, restarting, crashed }
enum GenerationStatus { idle, queued, generating, cancelling, completed, failed }
enum GenerationTier   { cpu, low, mid, high, ultra, max }
enum WorkflowKind     { staticShot, shotWithMotion, videoGeneration, storyboardStyle }
enum InstallStage     { idle, checkingDiskSpace, downloading, extracting, configuring, done, failed }
```


### AiGeneration

```dart
@immutable
class AiGeneration {
  final String id;          // UUID v4
  final String shotId;
  final String sceneId;
  final DateTime createdAt; // UTC
  final WorkflowKind workflow;
  final GenerationTier tier;
  final String prompt;       // final prompt used (possibly user-edited)
  final String? userPrompt;  // user override if edited
  final String outputPath;   // absolute path to PNG/MP4 file
  final Size resolution;     // e.g. 1024×768
  final int durationMs;      // wall-clock generation time
  final bool isFavourite;

  // Computed path: {projectDir}/ai_output/{shotId}/{timestamp}_{mode}.png
  static String buildOutputPath(
    String projectDir, String shotId, DateTime ts, WorkflowKind kind,
  ) {
    final stamp = '${ts.millisecondsSinceEpoch}';
    final mode  = kind.name; // e.g. 'staticShot'
    return '$projectDir/ai_output/$shotId/${stamp}_$mode.png';
  }

  Map<String, dynamic> toJson() => { ... };
  factory AiGeneration.fromJson(Map<String, dynamic> json) => ...;
}
```

### WorkflowDefinition

```dart
@immutable
class WorkflowDefinition {
  final WorkflowKind kind;
  final String displayName;
  final String description;
  final int estimatedSeconds;     // at default tier
  final List<String> requiredModels; // model IDs
  final Map<String, dynamic> jsonTemplate; // raw ComfyUI workflow JSON
  final bool isBuiltin;
  final String version;

  /// Replace all {{PLACEHOLDER}} tokens with runtime values.
  Map<String, dynamic> apply(PromptContext ctx, String refImage, ControlMaps? maps) {
    // Deep-copy jsonTemplate then do token replacement
    ...
  }
}
```

### AiModel

```dart
@immutable
class AiModel {
  final String id;
  final String displayName;
  final String description;
  final double sizeGb;
  final String downloadUrl;
  final String sha256;
  final String localPath;   // relative to models/
  final AiModelType type;   // checkpoint, controlNet, vae, lora, embedding
  final int minVramMb;
  final bool isInstalled;
}

enum AiModelType { checkpoint, controlNet, vae, lora, embedding, ipAdapter }
```


### PromptContext

```dart
@immutable
class PromptContext {
  // Camera
  final String cameraId;
  final double focalLengthMm;
  final double aperture;
  final int iso;
  final double fovDegrees;
  final SensorSize sensorSize;
  final double cameraRotation; // degrees

  // Actors (positions and rotations for pose map generation)
  final List<ActorContext> actors;

  // Lighting summary
  final List<FixtureContext> fixtures;

  // Room geometry
  final List<WallContext> walls;

  // Timeline
  final double timeSeconds;
  final String? shotId;
}

@immutable
class FixtureContext {
  final String model;
  final double powerPercent;     // 0–100
  final double? colorTempK;
  final String? gelName;
  final String? gelHexColor;
  final double beamAngle;
  final Point3D position;
  final double rotationDeg;
  final double tiltDeg;
}
```

### GenerationTier Parameters

```dart
/// Maps GenerationTier to ComfyUI execution parameters.
@immutable
class TierParams {
  final int width;
  final int height;
  final String dtype;   // 'fp16' | 'bf16'
  final int steps;

  static const table = {
    GenerationTier.low:   TierParams(384,  384,  'fp16', 20),
    GenerationTier.mid:   TierParams(512,  512,  'fp16', 25),
    GenerationTier.high:  TierParams(768,  768,  'fp16', 30),
    GenerationTier.ultra: TierParams(1024, 768,  'fp16', 30),
    GenerationTier.max:   TierParams(1024, 1024, 'bf16', 30),
    GenerationTier.cpu:   TierParams(384,  384,  'fp16', 20),
  };
}
```


## File System Layout

All AI data lives under the platform application-support directory, entirely
separated from user project files. Project-relative AI output files are stored
alongside `.gpd` files so that projects remain self-contained.

```
── Windows ──────────────────────────────────────────────────────────────
%LocalAppData%\GaffersPad\
├── AI\
│   ├── .installed                    ← sentinel file (version string)
│   ├── ComfyUI\
│   │   ├── python_embeded\           ← embedded Python runtime
│   │   └── ComfyUI\
│   │       ├── main.py
│   │       ├── custom_nodes\
│   │       │   └── ComfyUI-Manager\
│   │       └── models\
│   │           ├── checkpoints\      ← flux.1-schnell.gguf, etc.
│   │           ├── controlnet\
│   │           ├── vae\
│   │           ├── loras\
│   │           ├── embeddings\
│   │           └── ipadapter\
│   └── logs\
│       ├── comfyui.log               ← stdout/stderr, max 50 MB (rotated)
│       └── errors.log                ← structured error log
│
└── workflows\
    ├── builtin\                      ← shipped with app
    │   ├── static_shot_v1.json
    │   ├── shot_with_motion_v1.json
    │   ├── video_generation_v1.json
    │   └── storyboard_style_v1.json
    └── custom\                       ← user-imported workflows

── Project-relative ─────────────────────────────────────────────────────
{projectDir}/
└── ai_output\
    ├── ai_index.json                 ← AiGenerationRepository index
    └── {shotId}\
        └── {timestampMs}_{mode}.png  ← e.g. 1706000000000_staticShot.png
```


## UI Structure

### AI Hub Tab Navigation

The AI Hub is added to `HomeView` as a new `NavigationRail` destination
alongside the existing canvas. On narrow layouts it falls back to a bottom
`NavigationBar` entry.

```
HomeView (Scaffold)
├── AppBar (existing)
└── Row
    ├── NavigationRail
    │   ├── [icon] Canvas (existing)
    │   └── [icon] AI Previs  ← new
    ├── IndexedStack
    │   ├── [0] CanvasView (existing)
    │   └── [1] AiHubView  ← new
    └── PropertiesPanel (existing, hidden when AI tab active)
```

### AiHubView Layout

```
AiHubView (Column, scroll)
├── Section: "Системная информация"
│   └── GpuInfoCard (GPU name, VRAM bar, disk usage, backend status)
│       └── Row: [Start AI] / [Stop AI]  button
│
├── Section: "Режимы генерации"
│   └── Horizontal scroll of GenerationModeCard × 4
│       └── [Quick] [Balanced] [Cinematic] [Video]
│
├── Section: "Промпт"  (visible when scene has objects)
│   ├── PromptTextField (editable, auto-filled by AutopromptEngine)
│   └── [Regenerate prompt] button
│
├── Section: "Модели"
│   └── ListView of ModelCard
│       └── [Download / Downloading X% at N MB/s, ETA Xm Xs / Installed]
│
└── Section: "Галерея"
    └── GalleryGrid (thumbnails, filter by Shot / Workflow)
        └── GenerationDetailSheet (on tap)
            └── [Export] [Favourite] [Delete] actions
```

### Integration Points in Canvas / Timeline

- **2D Editor toolbar**: `IconButton(Icons.auto_awesome)` labelled
  "Сгенерировать кадр" → calls `workflowEngineProvider.generate(staticShot, ...)`
- **Timeline toolbar**: same button + `IconButton(Icons.video_library)`
  "Сгенерировать анимацию" (disabled with tooltip when VideoGen workflow not installed)
- **Generation overlay**: A semi-transparent overlay `GenerationProgressOverlay`
  renders over the active view while `generationStatus == generating`, showing
  progress bar and cancel button.


## Error Handling

### Error Categories and User Messages

| Category | User message (Russian) | Technical log level |
|----------|----------------------|---------------------|
| Backend unreachable after retries | "AI-сервис недоступен. Попробуем перезапустить?" + buttons | ERROR |
| Disk full (install or save) | "Недостаточно места: нужно X.X ГБ, доступно Y.Y ГБ" | WARN |
| ComfyUI workflow error | "Ошибка генерации. Попробуйте ещё раз или выберите другой режим." | ERROR |
| No internet during download | "Нет подключения. Загрузка возобновится автоматически при появлении сети." | INFO |
| OOM during generation | "Снижаю разрешение для оптимизации под вашу видеокарту." | WARN |
| SHA-256 mismatch | "Файл модели повреждён. Повторить загрузку?" | ERROR |
| Queue full (10 items) | "Очередь заполнена (10 заданий). Дождитесь завершения текущих." | WARN |

### Logging Architecture

All services write through a shared `AiLogger` singleton:

```dart
class AiLogger {
  static final instance = AiLogger._();
  AiLogger._();

  late final IOSink _logSink;   // comfyui.log or errors.log
  static const _maxBytes = 50 * 1024 * 1024; // 50 MB

  /// Write an entry with ISO 8601 UTC timestamp.
  void log(AiLogLevel level, String component, String message, {Object? error}) {
    final entry = AiLogEntry(
      timestamp: DateTime.now().toUtc(),
      level: level,
      component: component,
      message: message,
      errorDetail: error?.toString(),
    );
    _writeLine(entry.toIso8601Line());
    _ref.read(aiStateProvider.notifier).appendLog(entry);
  }

  /// Rotate log file if it exceeds 50 MB.
  Future<void> _rotate() async { ... }
}

@immutable
class AiLogEntry {
  final DateTime timestamp; // always UTC
  final AiLogLevel level;
  final String component;
  final String message;
  final String? errorDetail;

  String toIso8601Line() =>
    '${timestamp.toIso8601String()} [${level.name.toUpperCase()}] [$component] $message'
    '${errorDetail != null ? '\n  $errorDetail' : ''}';
}
```

No user-visible string may mention a file path, process name, or technical
exception class. Error UI uses the user messages table above. Full stack traces
go only to `errors.log`.


## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid
executions of a system — essentially, a formal statement about what the system
should do. Properties serve as the bridge between human-readable specifications
and machine-verifiable correctness guarantees.*

---

### Property 1: Installation progress is monotonically non-decreasing

*For any* sequence of `InstallProgress` events emitted by `AiInstaller.install()`,
each successive `percent` value must be greater than or equal to the previous
`percent` value, and all values must lie in the closed interval [0, 100].

**Validates: Requirements 2.4**

---

### Property 2: Installation errors always produce a non-empty user-facing message

*For any* error that occurs during `AiInstaller.install()` (network failure, disk
full, extraction error, timeout), the resulting `InstallProgress` event must carry
a non-empty, non-stack-trace `userMessage` string, and must never expose a
filesystem path or exception class name to the UI layer.

**Validates: Requirements 2.6, 12.3**

---

### Property 3: Workflow model check is complete and exact

*For any* `WorkflowDefinition`, the set of model IDs returned by
`ModelDownloader.checkRequired(workflow)` must equal exactly the set declared
in `workflow.requiredModels` — no more, no less.

**Validates: Requirements 3.1**

---

### Property 4: Download progress events are structurally valid

*For any* download progress update emitted by `ModelDownloader`, the event must
contain: a non-empty model name, a `percent` in [0.0, 100.0], a non-negative
`speedMbps`, and a non-negative `etaSeconds`.

**Validates: Requirements 3.3**

---

### Property 5: Download resume never regresses the byte offset

*For any* download sequence that includes at least one pause-then-resume cycle,
the `bytesDownloaded` value at the moment of resumption must be greater than or
equal to the `bytesDownloaded` value at the moment of the preceding pause.

**Validates: Requirements 3.4**

---

### Property 6: SHA-256 checksum verification is correct

*For any* file content `bytes` and its correct SHA-256 digest `expected`,
`ModelDownloader.verifySha256(bytes, expected)` must return `true`. *For any*
content where even one byte differs from the content that produced `expected`,
`verifySha256` must return `false`.

**Validates: Requirements 3.6**

---

### Property 7: PromptContext always captures active camera fields

*For any* `SceneState` that contains at least one `Camera`, the `PromptContext`
returned by `AutopromptEngine.extractContext(scene)` must contain `focalLengthMm`,
`aperture`, `fovDegrees`, and `cameraRotation` values that exactly match the
selected (or first) camera's fields.

**Validates: Requirements 6.1**

---

### Property 8: Generated prompt satisfies length and structure constraints

*For any* `PromptContext`, the string returned by
`AutopromptEngine.buildBasePrompt(ctx)` must have length ≤ 1000 characters and
must contain all four required structural sections (shot-type/angle, lighting,
atmosphere/colour, camera-technical-params) as non-empty substrings.

**Validates: Requirements 6.2**

---

### Property 9: Prompts are always generated in English

*For any* `PromptContext` and any app locale setting, the string returned by
`AutopromptEngine.buildBasePrompt(ctx)` must consist exclusively of Latin-script
characters, digits, punctuation, and whitespace — no Cyrillic or other non-Latin
script characters.

**Validates: Requirements 6.5**

---

### Property 10: Prompt round-trip through generation metadata

*For any* prompt string `p`, after calling
`AiGenerationRepository.save(generation.copyWith(userPrompt: p))` and then
`AiGenerationRepository.load(generation.id)`, the loaded generation's
`userPrompt` must equal `p`.

**Validates: Requirements 6.6**

---

### Property 11: Workflow template substitution leaves no unresolved placeholders

*For any* `WorkflowDefinition.apply(ctx, refImage, maps)` call with a valid
`PromptContext` and reference image path, the returned JSON map must not contain
any string value matching the pattern `{{[A-Z_]+}}` (i.e., no unsubstituted
template tokens), and must contain the actual prompt text and image path from
the inputs.

**Validates: Requirements 7.2**

---

### Property 12: Custom workflow import validator accepts valid and rejects invalid

*For any* JSON document, `WorkflowEngine.importCustomWorkflow` must:
- Accept documents that are structurally valid ComfyUI workflows (contain
  required top-level keys) AND have byte size ≤ 10 MB.
- Reject documents that either exceed 10 MB OR are missing required ComfyUI
  structural keys, in both cases without modifying the workflow registry.

**Validates: Requirements 7.3**

---

### Property 13: Completed generation is saved with matching metadata

*For any* workflow execution that completes successfully with a given `shotId`,
`sceneId`, and `WorkflowKind`, the `AiGeneration` persisted by
`AiGenerationRepository` must have `shotId`, `sceneId`, and `workflow` fields
equal to the triggering context values, and `createdAt` must be a valid UTC
`DateTime` within 5 seconds of the completion time.

**Validates: Requirements 7.6**

---

### Property 14: Built-in workflow update preserves all custom workflows

*For any* collection of custom `WorkflowDefinition` entries stored before
`WorkflowEngine.updateBuiltins(updates)` is called, every custom workflow must
be present and bit-for-bit identical in the registry after the update.

**Validates: Requirements 7.7**

---

### Property 15: Output file path follows the specified naming format

*For any* (projectDir, shotId, timestamp, WorkflowKind) tuple,
`AiGeneration.buildOutputPath(projectDir, shotId, timestamp, kind)` must return
a path that exactly matches the pattern
`{projectDir}/ai_output/{shotId}/{timestampMs}_{kind.name}.png`.

**Validates: Requirements 8.4**

---

### Property 16: VRAM tier parameter selection matches the specification table

*For any* VRAM amount in megabytes, `GpuDetector.tierForVram(vramMb)` combined
with `TierParams.table[tier]` must return the width, height, dtype, and steps
that exactly match the specification table in Requirement 9.4, with no
VRAM value mapping to an undefined combination.

**Validates: Requirements 9.4**

---

### Property 17: AI generation undo/redo round-trip preserves activeGenerationId

*For any* `Shot` with a pre-existing `activeGenerationId` of value `prev`, after
a new generation sets `activeGenerationId` to `next`, calling `undoGeneration`
must restore `activeGenerationId` to `prev` while leaving the generation file
on disk; subsequently calling `redoGeneration` must restore `activeGenerationId`
to `next`.

**Validates: Requirements 11.2, 11.3**

---

### Property 18: All generation records are retained in per-Shot history

*For any* sequence of N successful generations for a given `shotId`,
`AiGenerationRepository.historyForShot(shotId)` must return a list of length N
containing all N `AiGeneration.id` values, regardless of which generation is
currently active.

**Validates: Requirements 11.5**

---

### Property 19: Every AI operation log entry has a parseable ISO 8601 UTC timestamp

*For any* AI operation (generation start, completion, error, model download
event) that causes `AiLogger.log(...)` to be called, the resulting log line
must contain a timestamp string that parses successfully as a UTC `DateTime`
via `DateTime.parse()` and whose `isUtc` property is `true`.

**Validates: Requirements 12.5**


## Testing Strategy

### PBT Applicability Assessment

This feature contains several pure-function subsystems (prompt builder, workflow
template engine, VRAM tier mapper, path builder, checksum verifier, progress
pipeline) that are excellent candidates for property-based testing because:
- Their input spaces are large (arbitrary SceneState, arbitrary file content,
  arbitrary VRAM values, arbitrary JSON documents)
- Input variation reveals meaningful edge cases (empty scenes, Unicode in
  fixture names, boundary VRAM values, malformed workflow JSON)
- 100+ iterations are cheap (all pure Dart, no I/O or network)

Process management, HTTP integration, and UI behavior are tested with example-based
unit tests and integration tests.

### PBT Library

Use **`fast_check`** (Dart port: `package:dart_test_property`) or
**`glados`** (`package:glados`). Glados integrates naturally with `package:test`
and supports custom `Arbitrary<T>` generators.

Configuration: minimum **100 iterations** per property test.

```yaml
# pubspec.yaml dev_dependencies additions
dev_dependencies:
  glados: ^0.6.0
  fake_async: ^1.3.0
```

### Tag Format

Every property-based test must include a comment tag:

```dart
// Feature: ai-previs-generation, Property N: <property_text>
```

### Unit Tests — Example-Based

Target areas:
- `ProcessManager`: retry sequence with mocked HTTP (verify 3 attempts, delays 1/2/4 s)
- `AiInstaller`: first-run detection path per platform; cancel path; disk-space gate
- `ModelDownloader`: cancel cleanup; network-interruption resume; queue ordering
- `GpuDetector`: PowerShell/system_profiler output parsing with fixture data
- `ComfyApiClient`: WebSocket reconnect within 5 s (using `fake_async`)
- `WorkflowEngine`: cancel confirmation within 3 s; missing control-map warning
- `AiHubView` widgets: model card states (installed/downloading/available)

### Integration Tests

- Full generation happy path against a local ComfyUI mock server (HTTP + WS)
- Installer end-to-end against a mock download server
- `AiGenerationRepository` read/write/delete against a temp directory
- Undo/Redo integration with `UndoManager`

### Dual Approach Summary

| Test type | Count target | Tools |
|-----------|-------------|-------|
| Property-based | 1 test per property (19 total) | `glados`, min 100 iterations |
| Example-based unit | ~40 tests | `package:test`, `mockito` |
| Integration | ~10 tests | `package:test`, mock HTTP server |

Property tests are run in CI with `flutter test --run` (no watch mode).

