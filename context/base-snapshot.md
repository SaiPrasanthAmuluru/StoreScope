---
base_ref: origin/feature/base-inspector
snapshot_commit: a49cda3696737e86f26cc2f3d25e3523f8d25fc1
captured_at: 2026-12-07
---

# Codebase map (cached)

The first thing a generation task reads - the whole file, every time, so it is capped at
~120 lines (~2.5K tokens): one line per entry, with a path. It answers "what is this
codebase, how big is it, how is it laid out, where do things live, and how is it tested", so
new code reuses what exists and goes where it belongs. Built by `skills/build-context.md`
from `scripts/map-probe.sh`; freshness per `context/context-scan.md`. It describes one
project: keep it in that project's repo.

Not authoritative for anything diff-specific ("who else calls this exact symbol" is the
cross-call-site check and always runs live). A row marked `?` is unverified.

## 1. Purpose and scope

StoreScope is a debug-only Swift package that shows an iOS app's Core Data records inside
the running app, on Simulator and real devices, for modular apps with one store per feature
module. See [PRD.md](../../../Downloads/CoreDataDiff%20Product%20Requirements.pdf) (local
file, not in-repo) for full requirements; `README.md` is the adopter-facing summary.
14 Swift files, 10 production + 4 test, all new this project (no legacy code). Everything is
active - this is the first milestone (PRD "M0, verified base") and nothing has shipped yet.
Docs: `README.md` (install, API, data-ownership notes).

## 2. Structure

Three SPM targets (`Package.swift`), each with one directory under `Sources/`:
- `Sources/StoreScopeCore` (5 files) - the model/data layer. No UIKit/SwiftUI; builds on
  iOS and macOS. `InspectorDataSource` protocol, `CoreDataSource` (the only
  `InspectorDataSource` implementation so far), `ContainerRegistry` (actor), `RecordQuery`,
  `InspectorError`.
- `Sources/StoreScopeUI` (1 file) - SwiftUI screens; only `InspectorRootView.swift`, a
  placeholder. Must only depend on `InspectorDataSource`, never on `CoreDataSource` directly
  (so SwiftData can plug in later per the PRD).
- `Sources/StoreScope` (3 files) - the public API and DEBUG-only wiring. `StoreScope.swift`
  (register/start/present/stop, every call a no-op outside `#if DEBUG`), `Trigger.swift`,
  `TriggerController.swift` (`@MainActor` singleton, currently just holds state - shake
  detection and the floating-button window are TODO, not built).

Reference feature to imitate for a new `InspectorDataSource`: `CoreDataSource.swift` -
entities() -> recordCount(for:) -> records(for:query:) -> record(id:entityName:), each
`context.perform { }` on its own background `NSManagedObjectContext`, never the container's
`viewContext`.

## 3. Shared helpers and conventions - where do I find X

- Errors: `InspectorError` (`Sources/StoreScopeCore/InspectorError.swift`) - one enum for
  every recoverable inspector-level failure (`containerNotFound`, `containerReleased`,
  `unknownEntity`, `entityIsAbstract`). Throw this, not a raw `NSError`, from any
  `InspectorDataSource`.
- NULL vs empty string: always distinguish (`InspectedField.Value.null` vs `.string("")`) -
  see `CoreDataSource.fieldValue`. Tested in `CoreDataSourceTests.testNullIsDistinctFromEmptyString`.
- Search: case/diacritic-insensitive `CONTAINS[cd]` predicate over string attributes only
  (`CoreDataSource.searchPredicate`) - do not add a second search implementation.
- Weak container lifetime: `CoreDataSource` holds `NSPersistentContainer` as `weak`; every
  read re-checks it and throws `.containerReleased` rather than crashing. Any new data source
  must follow the same pattern (PRD "Containers are held weakly").
- Release safety: every public `StoreScope` method wraps its body in `#if DEBUG`; outside
  DEBUG the call compiles to nothing. New public API must follow this, not a runtime check.
- Concurrency: `ContainerRegistry` is an `actor`; `TriggerController` is `@MainActor`. Package
  builds with `StrictConcurrency` enabled on every target (`Package.swift`) - a non-Sendable
  type crossing an `await` boundary is a build error, not a warning.

## 4. Entry points and wiring

No app entry point - this is a library. The public surface is `StoreScope` (register/start/
present/stop) and `ContainerRegistry.shared`, documented with usage examples in `README.md`.
A host app registers an `NSPersistentContainer` by name; `StoreScope.register` wraps it in a
`CoreDataSource` and stores it in `ContainerRegistry.shared`, keyed by that name (last
registration under a name wins).

## 5. Processes shared across features

None yet - only one `InspectorDataSource` implementation (`CoreDataSource`) exists. The
split between `InspectorDataSource` (protocol) and `CoreDataSource` (Core Data-specific) is
the seam the PRD's planned SwiftData support (Phase 1) will plug into without changing
`StoreScopeUI`.

## 6. Tests, CI and how work is verified

- `swift test`, run from the project root (macOS target). `Tests/StoreScopeCoreTests`
  (3 files, 12 tests) build a real on-disk SQLite store per test via `TestStore.swift`
  (no mocked persistence) - see `TestStore.makeContainer()`/`seed()`.
- `Tests/StoreScopeUITests` (1 file) is a placeholder only; no real UI tests exist (UI layer
  is a stub).
- No CI configured in this repo for tests (`.github/workflows/` only has `forge-review.yml`
  on `origin/main`, for PR review - not merged into this branch yet. `?`).
- The developer runs `swift build` / `swift test`; nothing here should run them unasked
  (Forge-guide working agreement).

## 7. Risk areas

- `CoreDataSource`'s relationship-count logic (`Sources/StoreScopeCore/CoreDataSource.swift`,
  to-many branch) faults the `NSSet` via `value(forKey:)` rather than counting through the
  inverse relationship in the store - this contradicts the PRD's "never load related objects"
  non-functional requirement and is a known gap to fix before it's relied on for large stores.
- Concurrency: strict-concurrency is on, but `CoreDataSource` is marked
  `@unchecked Sendable` - any new mutable state added to it needs manual review, the compiler
  won't catch a race there.
- A2 (shake/floating-button triggers) is unimplemented; `TriggerController` is inert. Nothing
  depends on it yet, but `StoreScope.start()`/`.present()` currently do nothing observable.

## Build log

- 2026-12-07, a49cda3 (full), initial build from `scripts/map-probe.sh` + direct read of all
  10 production files (all were written in this same session, so no row is a guess from
  file names alone).
