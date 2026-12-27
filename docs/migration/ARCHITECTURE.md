# Architecture — Tortoise Silicon Mod

**Status:** Stage 0 — Documentation & Tooling Foundation (no production Swift modified)  
**Pinned Fork Baseline:** `Ildourol/TurtleSilicon` @ `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (branch `docs/migration-foundation`)  
**Upstream Reference:** `WoWSilicon/WoWSilicon` @ `2d383ffa0e01faa4a768c2bacb2c635c6c0c2e0e` (`v3.2.2` + 2 telemetry commits)  
**Donor Reference:** `tortoise-mac` @ `74877eb9c0f27203c0455afdf661cfcf99658c8d` (`v0.4.5-test.1`)

> [!IMPORTANT]
> **Baseline discrepancy (observed in source):** At `2d383ff`, `Project.swift` and `Packaging/Info.plist` build **version `3.2.2` (`30202`)**. There is **no FEX/ARM64 Wine runtime**, **no `wow_turbo`**, and **no Preview 3.3.0 bottle-replacement code or warning** in this checkout. All runtime paths target a single bundled x86_64 Wine runtime (`Contents/Resources/Wine/bin/wine` or `WOWSILICON_WINE_RUNTIME`) plus optional x87 helpers via `BundledX87Runtime` in [`BundledRosettaRuntime.swift`](../../Sources/WoWSiliconSwift/Services/BundledRosettaRuntime.swift#L3-L104) (`.disabled`, `.rosettaX87`, `.x87Sidecar`). See [BASELINES.md](BASELINES.md) and [ADR-002](decisions/ADR-002.md).

Related documents: [SOURCE-MAP.md](SOURCE-MAP.md) · [FEATURE-MATRIX.md](FEATURE-MATRIX.md) · [ISOLATION.md](ISOLATION.md) · [RUNTIME.md](RUNTIME.md) · [GRAPHICS.md](GRAPHICS.md) · [COMPATIBILITY.md](COMPATIBILITY.md) · [TASKS.md](TASKS.md)

---

## 1. Module & Repository Boundaries

### Observed (current at `2d383ff`)

- Single Swift module/target **`WoWSiliconSwift`** retained to preserve WoWSilicon ancestry (hard boundary in [AGENTS.md](../../AGENTS.md)).
- Tuist/SwiftPM compiles the entire `Sources/WoWSiliconSwift/` tree: `AppSupport/`, `Models/`, `Services/`, `Stores/`, `ViewModels/`, `Views/`, and [`WoWSiliconSwiftApp.swift`](../../Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift).
- **Keep `Migration/LegacyParity` (if imported later) outside Tuist and outside the app target** so donor parity code never ships in the app binary.
- Fixed non-resizable window **`650×600`** (`windowWidth`/`windowHeight` in [`AppAssets.swift`](../../Sources/WoWSiliconSwift/AppSupport/AppAssets.swift#L4-L5); `minSize`/`maxSize` and `styleMask.remove(.resizable)` in [`WindowConfigurator.swift`](../../Sources/WoWSiliconSwift/AppSupport/WindowConfigurator.swift#L28-L30)).
- All services, stores, and models are `internal` by default; no explicit `public` API surface exists in the inspected folders.

### Current vs. Proposed Architectural Boundaries

| Layer | Current Boundary (`2d383ff`, observed) | Proposed Boundary (Stages 1–3) |
|---|---|---|
| **Identity & Config Paths** | Hardcoded `WoWSilicon` / `com.wowsilicon.swift` / legacy `TurtleSilicon` migration; `AppAssets.swift:6` stale fallback `"2.5.0"`; dispatch queue `com.turtlesilicon.launchservice.processes` | Single `AppIdentity` / path-root provider injected into stores and services; avoids both `WoWSilicon` and `TurtleSilicon`; neutralizes `MigrationService` deletion ([ISOLATION.md](ISOLATION.md), `TS-01`/`TS-02`) |
| **Preflight & Status Inspection** | Inspection mixes writes (`checkPermissions` creates/deletes probe files; `ModService.scanMods` creates `mods/`; `AddonService.scanAddons(checkUpdates: true)` runs `git fetch origin`; `refreshSnapshot` writes `versions.json`/`dxvk.conf`) | Strictly read-only preflight snapshot returning structured diagnostics and error categories; zero disk writes or network calls during status display (`TS-05`/`TS-08`/`TS-10`) |
| **Bottle & Registry Ownership** | Global `userPrefs.wineBottlePath` shared across all profiles; `WineRegistrySupport.winePrefixURL()` re-reads `prefs.json` from disk on every call; `OptionAsAltService`/`RetinaModeService` rewrite `user.reg` without checking live `wineserver` | Explicit `bottleURL` parameter threaded from launch session; bottle manifest (`runtimeFamily`, `arch`, `schemaVersion`); registry writes blocked while Wine session for that bottle is active (`TS-03`/`TS-04`) |
| **Launch & Process Ownership** | `LaunchService` runs `/bin/sh -c <cmd>` (Wine is a grandchild), drops exit status and stdout/stderr, fires fake `processDidTerminate` in Terminal mode, and `forceQuitWine()` `SIGKILL`s **every** Wine process system-wide | Session-scoped `LaunchSession` with unique `sessionID`, tracked process group ID (PGID), bounded stdout/stderr ring buffer, startup grace window, and `WINEPREFIX`-scoped shutdown only (`TS-05`) |
| **Config & DLL Writers** | Duplicated `dlls.txt` logic (`PatchService`, `PatchingStatusChecker`, `ModService`); `ModService.writeDllsFile` sorts alphabetically; `ConfigService.applyGraphicsSettings` uses default UTF-8 read | Single order-preserving `DllsTxt` helper; encoding- and comment-preserving `Config.wtf` / `realmlist.wtf` writer; dry-run diff + backup before mutation (`TS-09`/`TS-10`) |
| **Diagnostics & Telemetry** | `TroubleshootingService.generateDebugLog` dumps raw `environmentVariables`, `Config.wtf`, `Errors/*.txt` with exact-username-only redaction; `TelemetryService` hits `workers.dev` with permissive fallback and raw `realmlist` | Centralized `LogRedactor` before preview/export; telemetry disabled by default with no upstream endpoint; explicit opt-in consent required (`TS-02`/`TS-06`) |
| **External Downloads & Updates** | `UpdaterService.shared` eagerly initializes Sparkle against upstream feed at startup; `DependencyService` runs sync `Data(contentsOf:)` with no checksum verification | Disabled updater policy until fork feed/key exist; async `URLSession` downloader with pinned SHA-256 verification and staging rename (`TS-02`/`TS-04`) |

---

## 2. Launch Lifecycle — Current vs. Proposed

### 2.1 Current Launch Sequence (Observed at `2d383ff`)

The diagram below highlights observed control flow and key defect points verified in [`MainDashboardViewModel.swift`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift), [`GameLaunchCoordinator.swift`](../../Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift), and [`LaunchService.swift`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift).

```mermaid
sequenceDiagram
    participant UI as "MainDashboardView (650x600)"
    participant VM as "MainDashboardViewModel"
    participant C as "GameLaunchCoordinator"
    participant M as "WineProcessMonitor"
    participant L as "LaunchService"
    participant W as "Wine / Child Processes"

    UI->>VM: "Play tapped"
    VM->>C: "prepareLaunch(version, isAudioBusy)"
    Note over C: "Defect: unbounded while isAudioBusy() loop (100ms)"
    C->>M: "currentApplicationProcessCount() via ps"
    Note over M: "Defect: matches ANY Wine/exe system-wide"
    alt "processCount > 0"
        M-->>C: "count > 0"
        C-->>VM: "existingWine(count)"
        VM-->>UI: "Show Existing Wine prompt"
        UI->>VM: "Clean Up & Launch"
        Note over VM: "Defect: sets busy=true; silent return if forceQuitWine active (deadlock)"
        VM->>L: "forceQuitWine() SIGKILLs all Wine PIDs globally"
    end
    C->>L: "launch(version) [detached Task]"
    L->>W: "wowsilicon-audio.exe set/set-input (errors ignored)"
    Note over L: "Side effects: delete WDB, write global spatial/normalize files"
    Note over L: "Bug: custom env vars placed before baseEnv (overridden)"
    L->>L: "PatchingStatusChecker.evaluateGamePatch()"
    alt "Integrated mode"
        L->>W: "Spawn /bin/sh -c shellCommand (Wine is grandchild)"
        L-->>VM: "Returns .started immediately (exit status discarded)"
    else "Terminal mode"
        L->>W: "osascript waitUntilExit() BLOCKS MainActor"
        L-->>VM: "Fires processDidTerminate() immediately"
    end
    Note over VM: "Monitoring: ps poll 1s/2s/10s; app quit kills nothing (orphans)"
```

### 2.2 Proposed Launch Contract (Target for Stage 2, `TS-05`)

```mermaid
sequenceDiagram
    participant UI as "Dashboard UI"
    participant VM as "MainDashboardViewModel (MainActor)"
    participant C as "GameLaunchCoordinator"
    participant P as "Read-Only Preflight"
    participant L as "LaunchService (Session Owner)"
    participant M as "Scoped Process Monitor"
    participant W as "Owned Wine PGID (active WINEPREFIX)"

    UI->>VM: "Play (profileID, mode)"
    VM->>C: "startSession(profileID, sessionID)"
    C->>P: "Inspect client, runtime, bottle, audio (bounded timeout)"
    Note over P: "Zero writes, zero network, symlink-resolved paths"
    alt "Blocked or cancelled"
        P-->>C: "Typed failure (category + redacted detail)"
        C-->>VM: "Transition Failed -> Idle with recovery action"
        VM-->>UI: "Restore Play button and show error banner"
    else "Existing process in SAME bottle"
        P-->>C: "existingSession(scopedPIDs)"
        C-->>VM: "Prompt: Stop own session / Launch anyway / Cancel"
        Note over C: "Single transition guard prevents busy deadlock"
    else "Ready"
        C->>L: "launchPrepared(sessionID, resolvedBottleURL, envPlan)"
        L->>W: "Spawn Wine in dedicated process group (no /bin/sh wrapper)"
        L->>M: "Track sessionID, PGID, WINEPREFIX, bounded log buffer"
        alt "Early exit within startup grace window (e.g. 5s)"
            W-->>M: "Non-zero exit status + captured stderr tail"
            M-->>C: "sessionFailed(sessionID, exitCode, redactedTail)"
            C-->>VM: "Show failure + one-session direct launch option"
        else "Still alive past grace window"
            M-->>C: "sessionRunning(sessionID)"
            C-->>VM: "State = Running (matching sessionID only)"
            W-->>M: "Normal exit or scoped Stop"
            M-->>C: "sessionEnded(sessionID, outcome)"
            C-->>VM: "Cleanup observers/pipes, state = Idle"
        end
    end
```

---

## 3. State & Data Ownership Diagram

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Preflight : "Play (new sessionID)"
    Preflight --> Idle : "Cancelled"
    Preflight --> Failed : "Blocked (missing exe/runtime/bad bottle/audio timeout)"
    Preflight --> ExistingSessionPrompt : "Scoped Wine PIDs alive in same bottle"
    ExistingSessionPrompt --> Idle : "Cancel"
    ExistingSessionPrompt --> Stopping : "Clean up own bottle"
    ExistingSessionPrompt --> Starting : "Continue without cleanup"
    Preflight --> Starting : "Ready"
    Stopping --> Starting : "Owned PGID stopped (launchAfter=true)"
    Stopping --> Idle : "Owned PGID stopped (launchAfter=false)"
    Stopping --> Failed : "Scoped stop failed or timed out"
    Starting --> Running : "Alive past grace window"
    Starting --> Failed : "Early exit (non-zero status or crash)"
    Starting --> Stopping : "User cancel during startup"
    Running --> Stopping : "Stop / App terminate prompt"
    Running --> Idle : "Clean exit (code 0)"
    Running --> Failed : "Unexpected exit (non-zero code)"
    Failed --> Idle : "Acknowledge / Recover / Direct Launch"
```

### Data & State Ownership (Proposed)

```mermaid
flowchart LR
    subgraph UI["SwiftUI Views (MainActor)"]
        Dash["MainDashboardView"]
        ModsUI["ModManagerView"]
        AddonsUI["AddonManagerView"]
        DiagUI["TroubleshootingView"]
    end

    subgraph VM["ViewModels & Coordinator (MainActor)"]
        DashVM["MainDashboardViewModel"]
        Coord["GameLaunchCoordinator (sessionID state machine)"]
        ModVM["ModManagerViewModel (cancellable tasks)"]
        AddonVM["AddonManagerViewModel"]
    end

    subgraph Svc["Domain Services (Injected Paths, Sendable)"]
        Preflight["Read-Only Preflight + ClientInspector"]
        Launch["LaunchService (owned PGID + log ring buffer)"]
        Mon["WineProcessMonitor (bottle-scoped)"]
        Bottle["WineBottleService (manifest + symlink-safe)"]
        Config["ConfigService / RealmlistService / DllsTxt"]
        Redactor["LogRedactor + TroubleshootingService"]
    end

    subgraph Store["App-Owned Disk State (Isolated Root)"]
        Prefs["prefs.json (UserPrefsStore)"]
        Vers["versions.json (VersionStore)"]
        AudioCtl["spatial-audio-mode / normalize-audio (per-session or scoped)"]
    end

    subgraph External["External / User-Owned Disk State"]
        GameDir["Game Folder (WoW.exe, mods/, dlls.txt, WTF/, AddOns/)"]
        Prefix["Dedicated Wine Bottle (user.reg, drive_c/)"]
    end

    Dash --> DashVM
    ModsUI --> ModVM
    AddonsUI --> AddonVM
    DiagUI --> DashVM
    DashVM --> Coord
    Coord --> Preflight
    Coord --> Launch
    Coord --> Mon
    Launch --> Bottle
    Launch --> AudioCtl
    Launch --> Prefix
    Preflight --> Config
    Preflight --> GameDir
    Config --> GameDir
    ModVM --> Config
    DashVM --> Prefs
    DashVM --> Vers
    DashVM --> Redactor
    Redactor --> DiagUI
```

---

## 4. Swift Concurrency & Actor Hazards (Observed at `2d383ff`)

All line references below are verified in source at `2d383ff`.

| Hazard | Exact Source Location | Root Cause | Impact & Required Fix |
|---|---|---|---|
| **Unprotected `@unchecked Sendable` mutable state** | [`LaunchService.swift:88-96`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L88-L96) | `LaunchService` is marked `@unchecked Sendable`; `runningProcesses` uses `processQueue`, but `processDidTerminate` and `focusObservation` are mutated without synchronization. | Potential data race under Swift 6 strict concurrency; convert session ownership to an `actor` or isolate mutable slots behind one lock/MainActor. |
| **Strong `self` capture + off-actor reads + sync MainActor hashing** | [`MainDashboardViewModel.swift:1074`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1074), [`:1079-1093`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1079-L1093) | `graphicsSettingsBinding()` captures `self` strongly, invokes non-isolated methods from `DispatchQueue.global`, and runs `PatchingStatusChecker.evaluateGamePatch` (SHA-256 disk hashing) synchronously on MainActor inside the binding setter. | UI stalls during graphics toggles and actor-isolation violations; move hashing to an async background task with staleness token. |
| **Detached task storm without cancellation/staleness** | [`ModManagerViewModel.swift:48-62`](../../Sources/WoWSiliconSwift/ViewModels/ModManagerViewModel.swift#L48-L62) | Creates detached tasks that spawn nested `Task { @MainActor in }` blocks with no cancellation handles or profile-ID checks. | Switching game profiles mid-scan can overwrite current UI state with stale mod results; tie tasks to a cancellable handle + generation/profile ID. |
| **Telemetry profile-switch race** | [`TelemetryService.swift`](../../Sources/WoWSiliconSwift/Services/TelemetryService.swift) (`updateGameRunning` / `recordWowStart`) | `recordWowStart` snapshots `TelemetryEventContext`, while `updateGameRunning` can race with a subsequent profile switch. | Inaccurate/mismatched context (and currently sends raw `realmlist.wtf` host!). Disable upstream telemetry in Stage 1 (`TS-02`). |
| **`BoundedOutputCapture` `@unchecked Sendable`** | [`ProcessRunner.swift:196-215`](../../Sources/WoWSiliconSwift/Services/ProcessRunner.swift#L196-L215) | Relies on an undocumented invariant: exactly one reader thread per instance plus `captureGroup.wait()`. | Safe only while invariant holds; encapsulate with `actor`/lock or explicit single-owner documentation + unit test. |
| **Synchronous MainActor disk writes in `refreshSnapshot`** | [`MainDashboardViewModel.swift:1522-1526`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1522-L1526), [`:1648-1662`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1648-L1662) | `refreshSnapshot()` synchronously writes `versions.json` when `launcherExePath` is missing and syncs `cursorSizeMultiplier` from `dxvk.conf` on MainActor. | Hidden mutation during read/refresh plus MainActor I/O hitch; separate pure read-only snapshot from explicit save actions. |
| **Profile-switch `canLaunch` window** | [`MainDashboardViewModel.swift:1536-1555`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1536-L1555) | Switching profiles sets `canLaunch = false` until async SHA-256 completes; no session token cancels prior check. | Stale check completion can re-enable or disable `Play` for the wrong profile. |

---

## 5. Cancellation, Blocking & Deadlock Hazards

| Hazard | Exact Source Location | Failure Mode | Required Mitigation (`TS-05`) |
|---|---|---|---|
| **Permanent UI busy deadlock** | [`MainDashboardViewModel.swift:720-725`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L720-L725), [`:292`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L292) | `handleExistingWineBeforeLaunch(cleanUp: true)` sets `isGameOperationInProgress = true` without checking `!isForceQuittingWine` or `launchTask == nil`. If `forceQuitWine` is already running from the header pill, `guard !isForceQuittingWine else { return }` silently returns — leaving `isGameOperationInProgress` stuck `true` until restart. | Centralize all launch/stop transitions in `GameLaunchCoordinator` state machine; never set busy flags before verifying transition eligibility; guarantee `defer` cleanup. |
| **Unbounded `isAudioBusy()` poll** | [`GameLaunchCoordinator.swift:50-57`](../../Sources/WoWSiliconSwift/ViewModels/GameLaunchCoordinator.swift#L50-L57) | `while isAudioBusy()` sleeps 100 ms forever with no timeout or UI cancel trigger. A hung `wowsilicon-audio.exe` (20 s timeout per call) stalls `Play` indefinitely if chained. | Add bounded deadline (e.g., 5–10 s), surface explicit audio-busy error, and expose user Cancel button on `Preflight`. |
| **MainActor synchronous `osascript` block** | [`LaunchService.swift:436`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L436) | `launchViaTerminal` executes `/usr/bin/osascript` via `task.waitUntilExit()` synchronously on `@MainActor`. | Run `osascript` asynchronously via `ProcessRunner` / background task with timeout and cancellation support. |
| **`DispatchSemaphore` ignoring Swift `Task` cancellation** | [`ProcessRunner.swift:92-103`](../../Sources/WoWSiliconSwift/Services/ProcessRunner.swift#L92-L103) | `ProcessRunner.run` blocks calling threads with `DispatchSemaphore` and does not observe Swift `Task` cancellation (`Task.checkCancellation()` only runs between steps in `LaunchService.launch`). On timeout, it kills only the parent PID, **leaving child Wine helpers orphaned**. | Use `withTaskCancellationHandler` (terminating the child process group), avoid blocking cooperative pool threads, and kill PGID on timeout. |
| **Unclosed pipe write ends in `launchIntegrated`** | [`LaunchService.swift:328-388`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L328-L388) | Unlike `runWithBoundedOutput`, `launchIntegrated` does not explicitly close stdout/stderr pipe write ends after `process.run()` (only sets `readabilityHandler = nil` in `terminationHandler`). | Close unused write-end file descriptors immediately after spawn and always tear down handlers/pipes on exit or error. |
| **Blind 8-second timer for third-party launchers** | [`MainDashboardViewModel.swift:269-283`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L269-L283) | `launchThirdPartyLauncher` ignores exit status and blindly clears `isLauncherLoading` after 8 seconds. | Observe actual process exit and report failures instead of assuming launch succeeded at T+8 s. |

---

## 6. Process Ownership & Orphan Risks

1. **[CRITICAL] Global `forceQuitWine()` `SIGKILL` risk:**
   - [`WineProcessMonitor.swift:110-140`](../../Sources/WoWSiliconSwift/Services/WineProcessMonitor.swift#L110-L140): `isWineProcess` matches **any** Wine host binary (`wine`, `wine64`, `wineserver`, etc.), **any** Windows helper name, and **any** `.exe` command containing `X:\` or `\\` — **without filtering by `WINEPREFIX` or `runtimeRoot`**.
   - [`LaunchService.swift:887-913`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L887-L913): `forceQuitWine()` then sends `SIGKILL` in 3 passes to **every** matched PID system-wide — killing CrossOver, Whisky, other Wine apps, and unrelated bottles.
   - *Required fix (`TS-05`):* Track launched PGIDs in `LaunchService`; scope discovery to resolved `runtimeRoot` + active `WINEPREFIX` (e.g., via `ps eww` or bottle-bound `wineserver -k`); never issue global `SIGKILL`.
2. **Grandchild process tracking gap:**
   - `launchIntegrated` ([`LaunchService.swift:328-388`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L328-L388)) spawns `/bin/sh -c <shellCommand>`. The tracked `Process` PID is `/bin/sh`, not Wine or `WoW.exe`.
   - *Required fix:* Execute the Wine binary directly with `executableURL`, `arguments`, and `environment` (eliminating shell interpolation and making PID/PGID direct).
3. **App exit orphans Wine and helpers:**
   - [`WoWSiliconSwiftApp.swift:57-59`](../../Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift#L57-L59): `applicationShouldTerminate` unconditionally returns `.terminateNow`.
   - [`WindowConfigurator.swift:40-42`](../../Sources/WoWSiliconSwift/AppSupport/WindowConfigurator.swift#L40-L42): closing the main window immediately invokes `NSApp.terminate(nil)`.
   - No prompt, no cancellation of `launchTask` or `focusObservation`, and no `WINEPREFIX`-scoped `wineserver` shutdown occur.
4. **Terminal mode fake termination:**
   - `launchViaTerminal` ([`LaunchService.swift:158`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L158), [`:390-401`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L390-L401)) fires `processDidTerminate?()` on the next tick immediately after spawning `Terminal.app`, even though the game just started.
5. **Global single-slot `focusObservation` clobbering:**
   - [`LaunchService.swift:774-811`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L774-L811): only one `focusObservation` slot exists; launching a second Wine app or launcher cancels the first observer.

---

## 7. Error Handling & Silent-Failure Inventory

| Issue | Exact Source Location | Observed Behavior | Proposed Behavior |
|---|---|---|---|
| **Early exit silently discarded** | [`LaunchService.swift:351`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L351), [`:361`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L361), [`:365-374`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L365-L374) | `terminationHandler` discards `terminationStatus` and buffered stdout/stderr; `[GAME]`/`[GAME:ERR]` only `print()` to console. UI returns `.started`, emits `wow_start` telemetry, then silently drops back to idle. | Capture bounded stdout/stderr ring buffer (redacted on display/export); wait a startup grace window before reporting `Running`; surface non-zero exit codes clearly. |
| **Audio setup failures swallowed** | [`LaunchService.swift:117-127`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L117-L127) | `AudioOutputService.applySavedDevices` errors are caught and only `debugPrint`ed before launch. | Surface non-fatal warning badge/detail in session log without crashing launch. |
| **Env var precedence bug** | [`LaunchService.swift:476`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L476), [`BundledWineRuntime.swift:122-130`](../../Sources/WoWSiliconSwift/Services/BundledWineRuntime.swift#L122-L130) | `envPart` places user `custom` env vars **before** `baseEnv` in `/bin/sh`. Thus `baseEnv` silently overrides user values for `WINEDLLOVERRIDES`, `DXVK_ASYNC`, `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS`, `WINE_LARGE_ADDRESS_AWARE`, `MTL_HUD_ENABLED`, etc. | Build environment dictionary explicitly with documented precedence (protected runtime keys stripped, user overrides applied intentionally where allowed, never silently clobbered). |
| **Premature `WoW_tweaked.exe` deletion** | [`MainDashboardViewModel.swift:996-1001`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L996-L1001), [`:1781-1799`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L1781-L1799) | `handleVersionMismatchConfirmation` deletes `WoW_tweaked.exe` **before** calling `VanillaTweaksService.applyTweaks`; closing Options sheet silently deletes `WoW_tweaked.exe` when parameters change. | Generate into temp file, verify output exists and checksums/size pass, then atomically replace old `WoW_tweaked.exe`. |
| **Non-UTF-8 `Config.wtf` clobber** | [`ConfigService.swift:27-90`](../../Sources/WoWSiliconSwift/Services/ConfigService.swift#L27-L90) | `applyGraphicsSettings` uses `(try? String(contentsOf: configURL)) ?? ""` (default UTF-8 read), unlike `ensureGxResolution` which preserves encoding. | Reuse encoding-preserving reader/writer across all `Config.wtf` and `realmlist.wtf` edits; abort cleanly if file cannot be decoded. |
| **DLL load order destroyed** | [`ModService.swift:230`](../../Sources/WoWSiliconSwift/Services/ModService.swift#L230) | `ModService.writeDllsFile` calls `enabledMods.sorted()`, alphabetically reordering `dlls.txt` and breaking load order. | Preserve exact line order (and comments/blank lines) via one shared `DllsTxt` helper. |
| **Unsafe `[0]` force-index** | [`SpatialAudioService.swift:8-13`](../../Sources/WoWSiliconSwift/Services/SpatialAudioService.swift#L8-L13) | Force-indexes `applicationSupportDirectory` URL array `[0]`. | Safely unwrap or accept injected support directory URL. |

---

## 8. Persistence & Hidden Side Effects Summary

Full path and collision inventory lives in [ISOLATION.md](ISOLATION.md). Key architectural coupling points:

- **Disk-read desync:** [`WineRegistrySupport.swift:9-11`](../../Sources/WoWSiliconSwift/Services/WineRegistrySupport.swift#L9-L11) (`winePrefixURL()`) calls `WineBottleService.currentBottleURL()`, which re-reads `prefs.json` from disk on every invocation instead of receiving an injected `bottleURL`.
- **Global audio control files:** [`SpatialAudioService.swift:4-46`](../../Sources/WoWSiliconSwift/Services/SpatialAudioService.swift#L4-L46) writes `spatial-audio-mode` and `normalize-audio` globally under `~/Library/Application Support/WoWSilicon/`, causing Profile B launches to overwrite Profile A's live settings.
- **Direct `user.reg` mutation race:** [`OptionAsAltService.swift:111`](../../Sources/WoWSiliconSwift/Services/OptionAsAltService.swift#L111), [`:161-185`](../../Sources/WoWSiliconSwift/Services/OptionAsAltService.swift#L161-L185) and [`RetinaModeService.swift:79`](../../Sources/WoWSiliconSwift/Services/RetinaModeService.swift#L79), [`:113-131`](../../Sources/WoWSiliconSwift/Services/RetinaModeService.swift#L113-L131) run Wine `.bat` files at fixed `/tmp` filenames (`wine_retina_mode.bat`, `wine_registry_add.bat`, `wine_registry_delete.bat`) and then rewrite `user.reg` directly on disk without verifying `wineserver` is stopped.
- **Symlink validation gaps:** [`WineBottleService.swift:77-105`](../../Sources/WoWSiliconSwift/Services/WineBottleService.swift#L77-L105) (`validateSelectedBottleURL`) and [`TroubleshootingService.swift:279-295`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L279-L295) (`deleteWineBottle`) use `.standardizedFileURL` without `resolvingSymlinksInPath()`.
- **Mutating `applyGamePatch`:** [`PatchService.swift:31-96`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L31-L96), [`:283-315`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L283-L315), [`:319-464`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L319-L464) copies `mods/libSiliconPatch.dll` automatically for `1.12.1` and `3.3.5a` (no UI toggle for `userDisabledLibSiliconPatch` exists in `OptionsView`), moves root DLLs into `mods/`, binary-patches `DivxDecoder.dll`/`DivxTac.dll` in place (with `.bak`), removes `Wow_patched.exe`/`rosettax87/`, and seeds `SET gxResolution "2560x1600"` in `WTF/Config.wtf`.
- **Mutating inspections:** `TroubleshootingService.checkPermissions` writes/deletes `.wowsilicon-access-check-<UUID>` probe files ([`TroubleshootingService.swift:102-120`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L102-L120), [`:231-250`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L231-L250)); `ModService.scanMods` creates `mods/` ([`ModService.swift:83`](../../Sources/WoWSiliconSwift/Services/ModService.swift#L83)); `AddonService.scanAddons(checkUpdates: true)` runs `git fetch origin` on every git addon including unmanaged ones ([`AddonService.swift:132-134`](../../Sources/WoWSiliconSwift/Services/AddonService.swift#L132-L134), [`:669-675`](../../Sources/WoWSiliconSwift/Services/AddonService.swift#L669-L675)).
- **Unhashed sync downloads:** [`DependencyService.swift:279-289`](../../Sources/WoWSiliconSwift/Services/DependencyService.swift#L279-L289) uses synchronous `Data(contentsOf:)` for VC++ redistributables with no checksum verification and writes to fixed temp paths (`vc_redist.x86.exe`, `vc_redist.x64.exe`).
- **Narrow-window layout:** `BottomBarView` ([`MainDashboardView.swift:624-649`](../../Sources/WoWSiliconSwift/Views/MainDashboardView.swift#L624-L649)) places 4 `.large` buttons + `Spacer(minLength: 20)` + `Play` (`32pt heavy`, `padding(.horizontal, 32)` in [`PlayButtonStyle.swift:16-18`](../../Sources/WoWSiliconSwift/Views/Modifiers/PlayButtonStyle.swift#L16-L18)) inside `650 - 64 = 586pt` with zero wrapping/priority/scroll fallback.

---

## 9. Reusable Existing Services & Additive Tortoise Mac Seams

Retain and extend these existing services rather than duplicating them:

| Tortoise Mac Capability | Reusable Existing Seam | Smallest Guard / Additive Change |
|---|---|---|
| **VanillaFixes** | `GameLaunchCoordinator` preflight + `LaunchService.prepareLaunchArtifacts` ([`LaunchService.swift:209-231`](../../Sources/WoWSiliconSwift/Services/LaunchService.swift#L209-L231)) + `PatchService.applyGamePatch` | Add a strategy/provider alongside `VanillaTweaksService` instead of hardcoding `WoW_tweaked.exe` / `BinaryVersionReader` offsets (`0x437c04`, `0x40a364`). Keep previous binary until new output validates. |
| **DLL load list** | [`ModService.swift:214-237`](../../Sources/WoWSiliconSwift/Services/ModService.swift#L214-L237) + [`PatchService.swift:429-464`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L429-L464) + [`PatchingStatusChecker.swift`](../../Sources/WoWSiliconSwift/Services/PatchingStatusChecker.swift) | Consolidate `dlls.txt` read/write into one order-preserving helper; expose `userDisabledLibSiliconPatch` override hook cleanly; distinguish `present`, `listed`, `enabled`, `loaded`, `verified working`. |
| **Client import & gate** | [`MainDashboardViewModel.swift:370-375`](../../Sources/WoWSiliconSwift/ViewModels/MainDashboardViewModel.swift#L370-L375) (`setGamePath`) + [`PatchService.swift:175-178`](../../Sources/WoWSiliconSwift/Services/PatchService.swift#L175-L178) (`isSupportedGameClient`) | Validate client (exact size/SHA-256) before persisting `gamePath`; keep `PatchingStatusChecker` pure and read-only; keep custom profile read-only by default. |
| **Server profile preview** | [`RealmlistService.swift:75-77`](../../Sources/WoWSiliconSwift/Services/RealmlistService.swift#L75-L77) (`servers(in:)`, `currentRealmValue`) | Surface read-only parsed active realm + `Config.wtf` conflict audit with dry-run diff before writes; never trigger telemetry reads. |
| **Graphics scoping** | [`ConfigService.swift:27-139`](../../Sources/WoWSiliconSwift/Services/ConfigService.swift#L27-L139) + `DXVKConfigService` + `RetinaModeService` | Replace default UTF-8 read with encoding-safe reader; scope CVars by profile capability flag on `GameVersion` instead of `wowVersion == "1.12.1"` string checks. |
| **Diagnostics redaction** | [`TroubleshootingService.swift:361`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L361), [`:514-523`](../../Sources/WoWSiliconSwift/Services/TroubleshootingService.swift#L514-L523) | Extract centralized `LogRedactor` covering `HOME`, `NSUserName()`, custom env secrets, `realmlist.wtf`, account names in `Config.wtf`, and `Errors/*.txt`. |
| **Safe shutdown** | [`WoWSiliconSwiftApp.swift:57-59`](../../Sources/WoWSiliconSwift/WoWSiliconSwiftApp.swift#L57-L59) + [`WindowConfigurator.swift:40-42`](../../Sources/WoWSiliconSwift/AppSupport/WindowConfigurator.swift#L40-L42) + `LaunchService` | Prompt/wait gracefully on quit; cancel `launchTask` and `focusObservation`; stop only owned PGID / `WINEPREFIX`-scoped `wineserver`. |

---

## 10. Rationale for Every Proposed New Boundary

| Proposed New Boundary | Why Existing Code Is Insufficient | Smallest Scope | Task / ADR | Rollback |
|---|---|---|---|---|
| **`AppIdentity` (single root config)** | Identity strings are scattered across `Project.swift`, `Info.plist`, `UserPrefsStore`, `VersionStore`, `WineBottleService`, `LaunchService` queue label, `MigrationService`, `SpatialAudioService`, and `AppAssets`. | One static struct providing bundle ID, display name, App Support subdir, default bottle name, log subsystem, and queue prefix. | `TS-01`, `TS-02`, [ADR-003](decisions/ADR-003.md) | Revert identity wiring; keep isolated fixture root |
| **`LaunchSession` + PGID tracker** | `LaunchService` currently tracks `/bin/sh` PID, has one global `focusObservation`, and uses global `SIGKILL` for cleanup. | Value-type `sessionID`, tracked PGID, bounded stdout/stderr ring buffer, explicit `WINEPREFIX`, and scoped stop method inside existing `LaunchService`. | `TS-05` | Revert coordinator/session slice |
| **Shared `DllsTxt` helper** | `dlls.txt` parsing/writing is duplicated across 3 files and `ModService` destroys ordering by sorting. | One pure parser/serializer preserving order, comments, blank lines, and rejecting BOM/traversal paths. | `TS-09` | Direct launch for one session |
| **`LogRedactor` pure function** | `TroubleshootingService.generateDebugLog` only replaces exact `/Users/<NSUserName()>` and `Z:\Users\<NSUserName()>`, leaking env secrets, `realmlist.wtf`, `Config.wtf` accounts, and `Errors/*.txt`. | Pure `String -> String` / structured redactor injected into `TroubleshootingService` and error banners. | `TS-06` | Disable log export button |
| **Bottle metadata manifest** | Bottles have no marker identifying runtime family/arch/schema version before an upgrade or migration mutates `user.reg`. | Small JSON sidecar in bottle root (e.g., `.tortoise-bottle.json`) read before launch/migration; blocks silent cross-runtime reuse. | `TS-03`, `TS-04`, [ADR-002](decisions/ADR-002.md) | Discard new isolated bottle; old bottle untouched |
| **Encoding-preserving text IO helper** | `ConfigService.applyGraphicsSettings` clobbers non-UTF-8 `Config.wtf`, whereas `ensureGxResolution` preserves encoding. | Shared read/write helper detecting BOM/encoding (UTF-8 / Windows-1252 / ISO-8859-1) and failing closed on undecodable bytes. | `TS-10` | Restore explicit backup |

---

## 11. Test Seams & Observed Coverage Gaps

Existing test gaps verified in `Tests/WoWSiliconSwiftTests/` (detailed donor route mapping in [TEST-MAP.csv](TEST-MAP.csv)):

| Test File | Current Gap (observed) | Proposed Injectable Seam |
|---|---|---|
| [`GameLaunchCoordinatorTests.swift`](../../Tests/WoWSiliconSwiftTests/GameLaunchCoordinatorTests.swift) | Covers only happy path, existing-Wine defer, and one error mapping. Zero tests for `isAudioBusy` timeout/cancel, concurrent launches, or `resolvePendingLaunch` while `isForceQuittingWine` is active. | Inject `clock` / deadline, `isForceQuitting` state, and fake `processCountProvider` / `gameLauncher` closures returning controlled outcomes and cancellations. |
| [`LaunchServiceTests.swift`](../../Tests/WoWSiliconSwiftTests/LaunchServiceTests.swift) | Does not test `makeShellCommand` env precedence, `forceQuitWine` scoping, or `launchIntegrated` exit handling/early exit. | Extract pure `buildLaunchEnvironment(profile:custom:base:)` and `buildLaunchArguments(...)`; inject fake process spawner returning controlled exit code + stderr. |
| [`WineProcessMonitorTests.swift`](../../Tests/WoWSiliconSwiftTests/WineProcessMonitorTests.swift) | Does not test non-WoWSilicon `WINEPREFIX` or `WINELOADER` isolation. | Extract pure `matchProcesses(psOutput:targetPrefix:targetRuntimeRoot:)` tested with synthetic CrossOver, Whisky, unrelated Wine, and own-bottle lines. |
| **Stores & Services (new offline tests)** | No unit tests for `MigrationService` collision preservation, symlink-resolved `validateSelectedBottleURL`, `ModService` `dlls.txt` ordering, `ConfigService` non-UTF-8 preservation, or `LogRedactor` leak patterns. | Inject `fileManager`, `homeDirectory`, `supportDirectory`, and `URL` fixtures pointing exclusively into `$TMPDIR` disposable roots ([ISOLATION.md](ISOLATION.md)). |

> **Platform limitation:** `swift build` and `swift test` require macOS / Swift 6 and **cannot run on Windows/Linux**. Stage 0 checks are offline documentation verification only.
