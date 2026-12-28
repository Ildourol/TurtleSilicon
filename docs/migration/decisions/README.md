# Decisions

[Tortoise WoW installation and update instructions](../../../README.md#install-or-update)

Architecture Decision Records (ADRs) for **Tortoise Silicon Mod** (`Ildourol/TurtleSilicon`, fork of `WoWSilicon/WoWSilicon` at `2d383ff`). All six ADRs are **Proposed** as of Stage 0: they record the recommended default and evidence, and describe the original proposals. Use the [decision template](../templates/decision.md) for new or amended records; supersede an ADR with a new record if constraints change instead of silently rewriting history.

Status vocabulary matches [ROADMAP.md](../ROADMAP.md): documented, implemented, tested on macOS, verified in game, and released are separate claims. See [current status](../CURRENT-STATE.md) for implementation and verification since Stage 0.

| ADR | Decision | Status | Primary tasks | Related evidence |
|---|---|---|---|---|
| [ADR-001 Upstream base](ADR-001.md) | Keep `WoWSilicon` `2d383ff` as the inherited baseline and patch additively | Proposed | TS-01 | [BASELINES.md](../BASELINES.md), [SOURCE-MAP.md](../SOURCE-MAP.md), [UPSTREAM.md](../UPSTREAM.md) |
| [ADR-002 FEX](ADR-002.md) | Require matching Preview 3.3.0/FEX source evidence; do not claim FEX from `2d383ff` | Proposed | TS-01, TS-04 | [BASELINES.md](../BASELINES.md), [RUNTIME.md](../RUNTIME.md), [COMPATIBILITY.md](../COMPATIBILITY.md) |
| [ADR-003 Isolation](ADR-003.md) | Allocate fresh fork identity and paths avoiding both `WoWSilicon` and legacy `TurtleSilicon` | Proposed | TS-02, TS-03 | [ISOLATION.md](../ISOLATION.md), [CURRENT-STATE.md](../CURRENT-STATE.md) |
| [ADR-004 Integration](ADR-004.md) | Integrate additively into `WoWSiliconSwift`; keep donor code in separate `LegacyParity` package | Proposed | TS-05–TS-17 | [ARCHITECTURE.md](../ARCHITECTURE.md), [FEATURE-MATRIX.md](../FEATURE-MATRIX.md), [TESTING.md](../TESTING.md) |
| [ADR-005 Updater](ADR-005.md) | Neutralize upstream updater, telemetry, and release/CI publishing; require fork-owned signing and appcast later | Proposed | TS-02 | [RELEASE.md](../RELEASE.md), [SECURITY-LICENSING.md](../SECURITY-LICENSING.md) |
| [ADR-006 Deferred graphics](ADR-006.md) | Defer ComfyAtmosphere, advanced MSAA, and external INTZ `mtld3d` `7992d013` to Stage 5 | Proposed | TS-15 | [GRAPHICS.md](../GRAPHICS.md), [PERFORMANCE.md](../PERFORMANCE.md) |

Related planning docs: [TASKS.md](../TASKS.md), [ROADMAP.md](../ROADMAP.md), [CURRENT-STATE.md](../CURRENT-STATE.md), [TESTING.md](../TESTING.md).
