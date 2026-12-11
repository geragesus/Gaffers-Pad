# Implementation Plan: AI Previs Generation

## Overview

This plan implements the AI Previs Generation module in three phases: MVP (ComfyUI
backend, installer, Static Shot, basic AI Hub), Phase 1 (LLM autoprompt, Shot with
Motion, Video Generation, Batch, Undo/Redo, Gallery, Offline), and Phase 2
(Storyboard Style, custom workflow import, auto-update, IP-Adapter, Pose ControlNet,
generation queue).

All code is Flutter/Dart, follows the existing Riverpod `StateNotifierProvider`
pattern, and lives under `lib/services/ai/`, `lib/views/ai/`, and
`lib/models/ai/`. Property-based tests use `package:glados` (min 100 iterations
per property) and live under `test/ai/`.

---

## Tasks

<!-- ═══════════════════════════════════════════════════════ MVP ═══════════════ -->

- [ ] 1. Define AI data models and enums
  - Create `lib/models/ai/ai_enums.dart` — `AiBackendStatus`, `GenerationStatus`,
    `GenerationTier`, `WorkflowKind`, `InstallStage`, `AiLogLevel`, `AiModelType`
  - Create `lib/models/ai/gpu_info.dart` — `GpuInfo` (name, vramMb, cudaVersion)
    and `TierParams` (width, height, dtype, steps) with `const table` map
  - Create `lib/models/ai/prompt_context.dart` — `PromptContext`, `ActorContext`,
    `FixtureContext`, `WallContext` immutable classes with `copyWith` / `toJson` /
    `fromJson`
  - Create `lib/models/ai/ai_generation.dart` — `AiGeneration` with all fields,
    `buildOutputPath` static method, `toJson` / `fromJson`, `copyWith`
  - Create `lib/models/ai/ai_model.dart` — `AiModel` with all fields
  - Create `lib/models/ai/workflow_definition.dart` — `WorkflowDefinition` with
    `apply(ctx, refImage, maps)` token-substitution method
  - Create `lib/models/ai/ai_state.dart` — `AiState` with `AiState.initial()`
    factory, full `copyWith`, `ModelDownloadState`, `InstallState` value types
  - Create `lib/models/ai/ai_log_entry.dart` — `AiLogEntry` with `toIso8601Line()`
  - _Requirements: 1.1, 2.4, 3.3, 5.4, 6.1, 7.6, 9.4, 11.1_

  - [ ] 1.1 Implement `TierParams.table` VRAM-to-tier mapping
    - Implement the `tierForVram(int vramMb)` logic in `GpuDetector` stub
    - _Requirements: 9.4_

  - [ ]* 1.2 Write property test for VRAM tier mapping
    - **Property 16: VRAM tier parameter selection matches the specification table**
    - **Validates: Requirements 9.4**

  - [ ]* 1.3 Write property test for `AiGeneration.buildOutputPath` format
    - **Property 15: Output file path follows the specified naming format**
    - **Validates: Requirements 8.4**

- [ ] 2. Implement `AiLogger` and `AiStateNotifier`
  - Create `lib/services/ai/ai_logger.dart` — singleton `AiLogger` with ISO 8601 UTC
    timestamps, 50 MB rotating log to `comfyui.log` / `errors.log`, in-memory
    `recentLog` list fed to `AiStateNotifier.appendLog`
  - Create `lib/services/ai/ai_state_notifier.dart` — `AiStateNotifier extends
    StateNotifier<AiState>` with all mutation methods; expose
    `aiStateProvider` `StateNotifierProvider`
  - _Requirements: 4.4, 12.5_

  - [ ]* 2.1 Write property test for log timestamp format
    - **Property 19: Every AI operation log entry has a parseable ISO 8601 UTC
      timestamp**
    - **Validates: Requirements 12.5**

- [ ] 3. Implement `ComfyApiClient`
  - Create `lib/services/ai/comfy_api_client.dart` with `dio` for HTTP and
    `web_socket_channel` for WS
  - Implement `systemStats()`, `postPrompt()`, `getHistory()`, `interrupt()`,
    `uploadImage()`, `connectWebSocket()`, `reconnectWebSocket(maxWait: 5 s)`
  - WS auto-reconnect must re-establish within 5 s; fall back to error notification
    only after failure
  - _Requirements: 1.1, 1.2, 1.5, 1.7_

  - [ ]* 3.1 Write unit test for WebSocket reconnect within 5 s
    - Use `fake_async` to verify reconnect attempt timing; test with mocked channel
    - _Requirements: 1.7_

- [ ] 4. Implement `GpuDetector`
  - Create `lib/services/ai/gpu_detector.dart`
  - Platform switch: PowerShell WMI on Windows, `system_profiler SPDisplaysDataType`
    on macOS, `/proc/driver/nvidia/gpus` or `lspci` on Linux
  - 10 s timeout; return `null` → CPU mode on timeout/failure
  - _Requirements: 9.1, 9.2_

  - [ ] 4.1 Add GPU detection call on AI backend start
    - Call `GpuDetector.detect()` inside `ProcessManager.start()`; store result in
      `AiState.gpuInfo` and `AiState.tier`
    - _Requirements: 9.1, 9.2, 9.3_

  - [ ]* 4.2 Write unit tests for GPU output parsing
    - Test Windows PowerShell JSON fixture, macOS `system_profiler` fixture, Linux
      `/proc` fixture
    - _Requirements: 9.1_

- [ ] 5. Implement `ProcessManager`
  - Create `lib/services/ai/process_manager.dart`
  - `Process.start()` with stdio piped to `AiLogger`; suppress console window on
    Windows via env flags / `ProcessStartMode.normal` + `CREATE_NO_WINDOW` FFI
  - Health-check every 10 s via `/system_stats` with 5 s timeout
  - Exponential-backoff restart: delays 1 s, 2 s, 4 s; max 3 attempts; update
    `AiBackendStatus` on each state change
  - Crash counter resets after 60 s window; after 3 crashes show blocking dialog
  - `stop()` sends graceful shutdown + 5 s wait then force-kill
  - `ProcessManager` is `StateNotifierProvider<ProcessManager, AiBackendStatus>`
  - _Requirements: 1.4, 1.6, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7_

  - [ ]* 5.1 Write unit test for exponential-backoff retry sequence
    - Mock HTTP client; verify exactly 3 restart attempts at 1 s/2 s/4 s delays
      using `fake_async`
    - _Requirements: 1.4, 4.5_

- [ ] 6. Implement `AiInstaller`
  - Create `lib/services/ai/ai_installer.dart`
  - `aiBaseDir` platform paths: Windows `%LocalAppData%\GaffersPad\AI`, macOS
    `~/Library/Application Support/GaffersPad/AI`, Linux
    `~/.local/share/GaffersPad/AI`
  - `isInstalled()` checks for sentinel file `.installed`
  - `install()` Stream: check ≥2 GB free → download ComfyUI Portable ZIP (progress
    5–80 %) → extract with `package:archive` (progress 80–95 %) → write sentinel
    (95–100 %)
  - Each step emits `InstallProgress(stage, percent, userMessage?)`; percent
    is monotonically non-decreasing
  - All errors produce `InstallProgress` with non-empty `userMessage`; no file paths
    or exception class names leak into `userMessage`
  - `cancelInstall()` removes partial files
  - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8_

  - [ ]* 6.1 Write property test for install progress monotonicity
    - **Property 1: Installation progress is monotonically non-decreasing**
    - **Validates: Requirements 2.4**

  - [ ]* 6.2 Write property test for install error messages
    - **Property 2: Installation errors always produce a non-empty user-facing
      message**
    - **Validates: Requirements 2.6, 12.3**

  - [ ]* 6.3 Write unit test for first-run detection per platform
    - Test sentinel-file detection on Windows, macOS, Linux path stubs
    - _Requirements: 2.1_

- [ ] 7. Implement `ModelDownloader` — MVP subset (enqueue + basic download)
  - Create `lib/services/ai/model_downloader.dart`
  - `enqueue(tasks)` → sequential queue using `dio` with `CancelToken`
  - Emit `ModelDownloadProgress` events: name, percent [0–100], speedMbps ≥ 0,
    etaSeconds ≥ 0
  - `checkRequired(workflow)` returns exactly `workflow.requiredModels` set
  - Disk-space gate before starting queue
  - _Requirements: 3.1, 3.2, 3.3, 3.8_

  - [ ]* 7.1 Write property test for workflow model check completeness
    - **Property 3: Workflow model check is complete and exact**
    - **Validates: Requirements 3.1**

  - [ ]* 7.2 Write property test for download progress structural validity
    - **Property 4: Download progress events are structurally valid**
    - **Validates: Requirements 3.3**

- [ ] 8. Implement `AutopromptEngine` — MVP (base prompt only)
  - Create `lib/services/ai/autoprompt_engine.dart`
  - `extractContext(scene, {activeCameraId})` reads `SceneState` → `PromptContext`;
    falls back to first camera if `activeCameraId` is null/missing
  - `buildBasePrompt(ctx)` produces English-only cinematic prompt ≤ 1000 chars with
    all 4 required sections
  - Empty-scene guard: if no cameras, actors, or fixtures → return `null` to trigger
    UI warning
  - _Requirements: 6.1, 6.2, 6.4, 6.5, 6.7_

  - [ ]* 8.1 Write property test for PromptContext camera field capture
    - **Property 7: PromptContext always captures active camera fields**
    - **Validates: Requirements 6.1**

  - [ ]* 8.2 Write property test for prompt length and structure
    - **Property 8: Generated prompt satisfies length and structure constraints**
    - **Validates: Requirements 6.2**

  - [ ]* 8.3 Write property test for prompt language (English only)
    - **Property 9: Prompts are always generated in English**
    - **Validates: Requirements 6.5**

- [ ] 9. Implement `WorkflowEngine` — MVP (Static Shot)
  - Create `lib/services/ai/workflow_engine.dart`
  - `init()` loads `static_shot_v1.json` from app assets at
    `assets/ai_workflows/builtin/`
  - `_applyContext(template, ctx, refImage, maps)` replaces all `{{PLACEHOLDER}}`
    tokens; post-condition: no `{{[A-Z_]+}}` remain in result
  - `generate(kind, ctx, refImage, controlMaps)` → POST `/prompt` → subscribe WS →
    poll ≤ 500 ms interval → emit `GenerationProgress` updates ≥ 1 Hz → return
    `AiGeneration` on success
  - `cancelGeneration()` → POST `/interrupt`; confirm stop within 3 s
  - Missing control-map warning before generation (offer "continue" or "cancel")
  - `StateNotifierProvider<WorkflowEngine, GenerationStatus>`
  - _Requirements: 7.1 (Static Shot), 7.2, 7.4, 7.5, 7.6, 7.8_

  - [ ]* 9.1 Write property test for workflow template substitution
    - **Property 11: Workflow template substitution leaves no unresolved
      placeholders**
    - **Validates: Requirements 7.2**

  - [ ]* 9.2 Write unit test for cancel confirmation within 3 s
    - Mock `ComfyApiClient.interrupt()`; verify `GenerationStatus.idle` within 3 s
    - _Requirements: 7.5_

- [ ] 10. Implement `AiGenerationRepository`
  - Create `lib/services/ai/ai_generation_repository.dart`
  - Persist / load `AiGeneration` records in `{projectDir}/ai_output/ai_index.json`
  - `save(gen)`, `load(id)`, `historyForShot(shotId)`, `delete(id)` (removes file
    from disk too)
  - Round-trip: `save` then `load` must return identical `AiGeneration`
  - _Requirements: 7.6, 8.4, 11.5, 13.1_

  - [ ]* 10.1 Write property test for prompt round-trip through generation metadata
    - **Property 10: Prompt round-trip through generation metadata**
    - **Validates: Requirements 6.6**

  - [ ]* 10.2 Write property test for completed generation metadata consistency
    - **Property 13: Completed generation is saved with matching metadata**
    - **Validates: Requirements 7.6**

  - [ ]* 10.3 Write property test for per-Shot generation history completeness
    - **Property 18: All generation records are retained in per-Shot history**
    - **Validates: Requirements 11.5**

- [ ] 11. Add AI navigation entry and `AiHubView` scaffold — MVP
  - Add `NavigationRail` / `NavigationBar` destination "AI Previs" in `HomeView`
  - Create `lib/views/ai/ai_hub_view.dart` with `IndexedStack` slot in `HomeView`
  - MVP sections: SystemInfoSection (GPU name, VRAM bar, disk usage, backend status,
    Start/Stop button), GenerationModesSection (4 mode cards — Quick, Balanced,
    Cinematic, Video), ModelsSection (model cards: name, description, size, status
    Installed/Download), PromptSection (editable `TextField`, "Regenerate" button)
  - Model card download tap → `ModelDownloader.enqueue`; show inline
    percent/speed/ETA on card
  - Start/Stop buttons update `AiBackendStatus` via `processManagerProvider`
  - Refresh system info every 10 s
  - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.7_

  - [ ]* 11.1 Write widget tests for model card states
    - Test Installed / Downloading / Available states render correctly
    - _Requirements: 5.2, 5.3_

- [ ] 12. Add "Generate Frame" button to 2D editor toolbar
  - Add `IconButton(Icons.auto_awesome)` labelled "Сгенерировать кадр" to the
    canvas toolbar
  - On tap: if `AiBackendStatus != running` → auto-start backend first, then
    proceed; extract `PromptContext` from `sceneControllerProvider`; upload
    reference render via `ComfyApiClient.uploadImage`; call
    `workflowEngineProvider.generate(staticShot, ...)`
  - Show `GenerationProgressOverlay` (semi-transparent, progress bar + cancel
    button) while `generationStatus == generating`
  - On completion: save result via `AiGenerationRepository`; store output path at
    `{projectDir}/ai_output/{shotId}/{timestamp}_staticShot.png`
  - _Requirements: 8.1, 8.3, 8.4, 8.7_

- [ ] 13. MVP Checkpoint — Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

<!-- ════════════════════════════════════════════════ Phase 1 ═══════════════════ -->

- [ ] 14. Implement `ModelDownloader` — Phase 1 additions (pause/resume/SHA-256)
  - Add `pause()` saving byte offset; `resume()` using HTTP `Range` header from
    saved offset; `cancel()` deleting partial files and restoring exact freed space
  - `verifySha256(filePath, expected)` — compute SHA-256 of downloaded file,
    compare; on mismatch delete file and surface error
  - Network-interruption handler: detect disconnect → hold queue → auto-resume on
    reconnect with snackbar notification
  - _Requirements: 3.4, 3.5, 3.6, 3.7_

  - [ ]* 14.1 Write property test for download resume byte-offset non-regression
    - **Property 5: Download resume never regresses the byte offset**
    - **Validates: Requirements 3.4**

  - [ ]* 14.2 Write property test for SHA-256 checksum verification correctness
    - **Property 6: SHA-256 checksum verification is correct**
    - **Validates: Requirements 3.6**

  - [ ]* 14.3 Write unit test for cancel cleanup (no partial files)
    - Verify temp file deleted and freed bytes returned accurately
    - _Requirements: 3.5_

- [ ] 15. Implement `AutopromptEngine` — LLM expansion (Ollama)
  - Add `expand(basePrompt)` method: POST to Ollama HTTP API
    (`http://localhost:11434/api/generate`); 10 s timeout; fall back to base prompt
    silently if timeout/unavailable
  - When `LLM_Engine` unavailable: show "LLM не установлен" status in system info
    only; no error to user
  - Save user-edited prompt to `AiGeneration.userPrompt` via
    `AiGenerationRepository`
  - _Requirements: 6.3, 6.6, 6.8_

- [ ] 16. Implement `WorkflowEngine` — Shot with Motion and Video Generation
  - Load `shot_with_motion_v1.json` and `video_generation_v1.json` from assets in
    `init()`
  - `WorkflowKind.shotWithMotion` and `WorkflowKind.videoGeneration` fully wired
    through `generate()` including WS progress
  - Video generation produces MP4; output path uses `kind.name` suffix
    (`_videoGeneration.mp4`)
  - _Requirements: 7.1 (Shot with Motion, Video Generation)_

- [ ] 17. Implement `AiStateNotifier` Undo/Redo for AI generations
  - Add `recordGenerationForUndo(shotId, previousGenId)`, `undoGeneration(shotId)`,
    `redoGeneration(shotId)` to `AiStateNotifier`
  - `undoGeneration`: restore `activeGenerationByShot[shotId]` to previous value;
    do NOT delete file from disk; push to redo stack
  - `redoGeneration`: restore value from redo stack; push to undo stack
  - `setActiveGeneration` (new generation): clear redo stack for that shot
  - Add `AiUndoCommand` wrapper and register with existing `UndoManager` so
    Ctrl+Z/Ctrl+Y works globally
  - _Requirements: 11.1, 11.2, 11.3, 11.4, 11.5_

  - [ ]* 17.1 Write property test for undo/redo round-trip on activeGenerationId
    - **Property 17: AI generation undo/redo round-trip preserves activeGenerationId**
    - **Validates: Requirements 11.2, 11.3**

- [ ] 18. Implement Batch Generation
  - Add `batchGenerate(List<String> shotIds, WorkflowKind kind)` to
    `WorkflowEngine`; process sequentially; update `AiState.currentProgress` with
    "Генерация кадра N из M... X%"
  - "Отменить всё" button cancels current generation + clears remaining queue
  - _Requirements: 8.5, 8.6_

- [ ] 19. Add "Generate Animation" button to timeline toolbar
  - Add `IconButton(Icons.video_library)` labelled "Сгенерировать анимацию" to
    timeline toolbar
  - Button disabled with tooltip when `videoGeneration` workflow not loaded/models
    absent
  - On tap: same auto-start backend flow, then `generate(videoGeneration, ...)`
  - _Requirements: 8.2, 8.7_

- [ ] 20. Implement Gallery section in `AiHubView`
  - Add "Галерея" section as scrollable `GridView` of thumbnails
  - Load from `AiGenerationRepository`; default sort newest-first; empty state
    message when no results
  - Tap thumbnail → `GenerationDetailSheet` with full-size image (fit to screen,
    aspect ratio preserved) + metadata (Shot, date/time, Workflow, mode, prompt)
  - Filter by Scene / Workflow; group by Shot
  - Export: open directory picker → save at original resolution; if cancelled, no
    file created
  - Delete: confirmation dialog → delete file + metadata entry on confirm
  - _Requirements: 13.1, 13.2, 13.3, 13.4, 13.6_

- [ ] 21. Implement Offline mode
  - `ModelDownloader` disables download buttons and shows "Оффлайн" when no
    network; no connection attempts while offline
  - `WorkflowEngine`, `AutopromptEngine`, and `AiGenerationRepository` fully
    operational when all required models present locally
  - Gallery loads from local `ai_index.json` when offline
  - On reconnect: check for built-in Workflow and model updates; notify with count
    + "Обновить" / "Позже" buttons; no auto-update without confirmation
  - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5_

- [ ] 22. Implement VRAM OOM auto-downgrade
  - `WorkflowEngine.generate()` catches OOM error from ComfyUI response; retry up
    to 2 times at the next lower `GenerationTier`; notify user with snackbar
    "Снижаю разрешение для оптимизации под вашу видеокарту."
  - After 2 failed retries: surface error dialog
  - _Requirements: 9.6_

- [ ] 23. Implement generation queue (up to 10 requests)
  - Add `enqueueGeneration(request)` in `WorkflowEngine`; queue max 10; show
    estimated wait time based on current generation remaining time
  - When queue full, reject with explanation
  - _Requirements: 12.6_

- [ ] 24. Phase 1 Checkpoint — Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

<!-- ════════════════════════════════════════════════ Phase 2 ═══════════════════ -->

- [ ] 25. Implement `WorkflowEngine` — Storyboard Style
  - Load `storyboard_style_v1.json` from assets
  - `WorkflowKind.storyboardStyle` fully wired through `generate()`
  - Output PNG; required models include Storyboard LoRA
  - _Requirements: 7.1 (Storyboard Style)_

- [ ] 26. Implement custom Workflow import
  - `importCustomWorkflow(jsonPath)` in `WorkflowEngine`
  - Validate: file ≤ 10 MB; must contain required top-level ComfyUI keys
    (`nodes`, `links`, `version` or equivalent); on failure show descriptive error,
    reject without modifying registry
  - Valid imports saved to `{aiBaseDir}/workflows/custom/`
  - _Requirements: 7.3_

  - [ ]* 26.1 Write property test for custom workflow import validator
    - **Property 12: Custom workflow import validator accepts valid and rejects
      invalid**
    - **Validates: Requirements 7.3**

- [ ] 27. Implement built-in Workflow auto-update
  - `updateBuiltins(updates)` replaces only built-in entries in registry; custom
    entries preserved bit-for-bit
  - On app start (online): compare remote manifest version; if newer, show "N
    доступных обновлений" with "Обновить" / "Позже"
  - _Requirements: 7.7, 10.5_

  - [ ]* 27.1 Write property test for built-in workflow update preserves custom
    workflows
    - **Property 14: Built-in workflow update preserves all custom workflows**
    - **Validates: Requirements 7.7**

- [ ] 28. Implement IP-Adapter reference image integration
  - In `WorkflowEngine._applyContext`: when `WorkflowKind` requires IP-Adapter,
    upload reference render via `ComfyApiClient.uploadImage` and inject returned
    filename into the `{{REFERENCE_IMAGE}}` placeholder
  - Gate: only available when IP-Adapter model is installed
  - _Requirements: 7.2_

- [ ] 29. Implement Pose ControlNet for actors
  - In `AutopromptEngine.extractContext`: compute actor bounding boxes and
    estimated skeleton (top, torso, feet) from `Actor.position` + `Actor.rotation`
    + default proportions → `ControlMaps.poseMap`
  - `WorkflowEngine._applyContext` injects pose map when `WorkflowKind` requires it
  - _Requirements: 7.2_

- [ ] 30. Add Favourites to Gallery
  - `AiGenerationRepository` persists `isFavourite` per generation
  - Gallery "Избранное" filter shows only favourited generations
  - Tap "Избранное" toggle in `GenerationDetailSheet` → toggle, persist, update
    gallery
  - _Requirements: 13.5_

- [ ] 31. Phase 2 Checkpoint — Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

---

## Notes

- Tasks marked `*` are optional (property and unit tests) and can be skipped for
  a faster initial delivery, but are strongly recommended before each phase release.
- Each task references specific requirements for full traceability.
- All `AiLogger` writes must use ISO 8601 UTC; no user-visible string may expose a
  file path, process name, or exception class name (Req 4.6, 12.3).
- `glados` minimum 100 iterations per property test. Each test file must include
  the tag comment `// Feature: ai-previs-generation, Property N: <property_text>`.
- Integration tests against a local ComfyUI mock server (HTTP + WS) cover the full
  generation happy path and installer end-to-end; run via
  `flutter test test/ai/integration/`.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2", "1.3", "2.1"] },
    { "id": 2, "tasks": ["3.1", "4.1", "4.2", "5.1", "6.1", "6.2", "6.3"] },
    { "id": 3, "tasks": ["7.1", "7.2", "8.1", "8.2", "8.3", "9.1", "9.2", "10.1", "10.2", "10.3", "11.1"] },
    { "id": 4, "tasks": ["14.1", "14.2", "14.3", "17.1"] },
    { "id": 5, "tasks": ["26.1", "27.1"] }
  ]
}
```
