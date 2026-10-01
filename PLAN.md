# PLAN.md — Reflect (pure Swift/SwiftUI recreation of reflect-open)

Local-first, Markdown-based note-taking app with daily notes, wiki links, tags, semantic search,
and a graph view. Recreated in Swift/SwiftUI for macOS 27 (primary) and iOS/iPadOS 27 (secondary).
No hosted APIs; BYOK AI; direct Git / iCloud sync.

Reference: https://github.com/team-reflect/reflect-open (cloned at /tmp/reflect-open)
Methodology: TDD-style, phase-by-phase. This file is the single source of truth for progress.
Repo: git@orangepi:bot/reflect.git

## Conventions
- Package name: `Reflect`
- Module name: `Reflect`
- Primary platform: macOS 27
- Secondary: iOS/iPadOS 27
- Swift 6 (strict concurrency)
- Xcode 27.2 JSON project format (`project.xcproj`) — hand-maintained, no XcodeGen
- Testing: Swift Testing (`@Suite`, `@Test`, `#expect`)
- TDD: for each phase, write tests first, then implement, then verify with `swift test`
- No comments in generated code unless required for clarity

## Phases

### Phase 0 — Scaffold
**Goal**: Compiling project skeleton with test target, Swift Testing configured.
**Deliverables**:
- `Package.swift` + `Reflect.xcodeproj` (JSON format)
- `Sources/App/ReflectApp.swift` (minimal `@main`)
- `Tests/CoreTests/ScaffoldTests.swift` (smoke test)
- `swift test` / `xcodebuild test` pass

**Status**: ✅ Done (commit f14455f)

---

### Phase 1 — Core Notes Store + Daily Notes
**Goal**: Note CRUD with JSON file persistence, daily note auto-creation.
**Tests first**:
- `NotesStoreTests`: create, read, update, delete, list, persistence, timestamps (8 tests)
- `DailyNoteTests`: naming format, idempotent, different days, empty content (4 tests)
**Deliverables**:
- `Sources/Reflect/NotesStore.swift` — `@MainActor ObservableObject`, JSON file persistence
- `Sources/App/ReflectApp.swift` — three-pane UI skeleton (Sidebar, Workspace, Context)

**Status**: ✅ Done (commit 36be37d)

---

### Phase 2 — Markdown + Wiki Links + Tags
**Goal**: Markdown parsing, wiki link `[[...]]` parsing/resolution, tag `#tag` parsing/filtering.
**Tests first**:
- `MarkdownParserTests`: headings, paragraphs, lists, code blocks, inline bold/italic/code/link, mixed (14 tests)
- `WikiLinkTests`: simple, alias, heading, multiple, resolve existing/broken (9 tests)
- `TagParserTests`: single, multiple, multi-word, dedup, filter by tag, all tags (8 tests)
**Deliverables**:
- `Sources/Reflect/MarkdownParser.swift` — NSRegularExpression-based parser
- `Sources/Reflect/WikiLink.swift` — parse `[[Note]]`, `[[Note|Display]]`, `[[Note#Heading]]`
- `Sources/Reflect/TagParser.swift` — parse `#tag`, filter notes, extract all tags

**Status**: ✅ Done (commit e96c81e)

---

### Phase 3 — Full-Text Search
**Goal**: SQLite FTS5 index; search by keyword/phrase.
**Tests first**:
- `SearchIndexTests`: index+search, phrase, no matches, delete, update, case-insensitive, multiple, persistence (8 tests)
**Deliverables**:
- `Sources/Reflect/SearchIndex.swift` — SQLite FTS5 virtual table, snippet highlighting

**Status**: ✅ Done (commit e966ca4)

---

### Phase 4 — Semantic Search + BYOK
**Goal**: Embedding provider protocol; cosine similarity search; keychain-backed BYOK settings.
**Tests first**:
- `EmbeddingProviderTests`: dimension, deterministic, different texts (3 tests)
- `SemanticSearchTests`: ranking, empty store, delete (3 tests)
**Deliverables**:
- `Sources/Reflect/SemanticSearch.swift` — `EmbeddingProvider` protocol, `LockedState` for thread safety
- `Sources/Reflect/SettingsStore.swift` — keychain-backed `BYOKSettings`

**Status**: ✅ Done (commit d5cc2b9)

---

### Phase 5 — Graph View
**Goal**: Build note relationship graph from wiki links; detect cycles and components.
**Tests first**:
- `GraphBuilderTests`: adjacency, empty, cycle detection, acyclic, components, counts, broken links (7 tests)
**Deliverables**:
- `Sources/Reflect/GraphBuilder.swift` — `Graph`/`GraphNode`/`GraphEdge`, cycle detection (DFS), connected components (BFS)

**Status**: ✅ Done (commit f674a2b)

---

### Phase 6 — Git Sync
**Goal**: Direct Git operations (init, config, add/commit, log, status) via Process.
**Tests first**:
- `GitSyncTests`: init repo, commit+log, multiple commits, status changes, clean status (5 tests)
**Deliverables**:
- `Sources/Reflect/GitSync.swift` — Process-based git wrapper, commit log parsing, status parsing

**Status**: ✅ Done (commit 355fde3)

---

### Phase 7 — iCloud Sync
**Goal**: `NSUbiquitousContainer` URL resolution, file conflict detection/resolution.
**Tests first**:
- `iCloudSyncTests`: container URL, notes directory, identical/different/missing file conflicts, newer-wins (6 tests)
**Deliverables**:
- `Sources/Reflect/iCloudSync.swift` — container URL, conflict detection, timestamp-based resolution

**Status**: ✅ Done (commit 392588d)

---

### Phase 8 — SwiftUI App UI (three-pane shell, editor, search, graph, settings)
**Goal**: Full working macOS UI matching reflect-open design system; native macOS target (not Catalyst).
**Deliverables**:
- `Sources/App/Theme.swift` — design tokens (indigo accent, cool-gray neutrals, 4px grid, radii)
- `Sources/App/ReflectApp.swift` — `@main` + `@Observable @MainActor AppState` + menu commands
- `Sources/App/SidebarView.swift` — sunken sidebar: daily/notes/graph/search nav, note list, tag filter
- `Sources/App/WorkspaceView.swift` — raised note pane: daily stream, markdown editor + rich render, search results, empty states
- `Sources/App/GraphView.swift` — canvas graph (nodes/edges, connected components, click-to-navigate)
- `Sources/App/SettingsView.swift` — BYOK provider/key/model, git sync status, about
- `Reflect.xcodeproj/project.xcproj` — 3 native-macOS targets: `Reflect` (framework), `ReflectApp` (application), `CoreTests` (bundle)
- `SDKROOT: macosx`, `MACOSX_DEPLOYMENT_TARGET: 27.0`, `NSPrincipalClass: NSApplication` (fixes iPad/Catalyst mislabel)

**Status**: ✅ Done

---

### Phase 9 — UI / E2E Tests
**Goal**: Thorough tests covering the full user-facing data flow the UI renders from.
**Deliverables**:
- `Tests/CoreTests/UIStateTests.swift` — 12 E2E tests: note lifecycle, daily idempotency, delete, tag aggregation, wiki-link navigation, FTS search + remove, graph nodes/edges/components, markdown render, disk persistence, git sync flow

**Status**: ✅ Done

---

## Progress Tracker

| Phase | Status | Tests | Commit |
|---|---|---|---|
| 0 — Scaffold | ✅ | 1 | f14455f |
| 1 — Core Notes + Daily | ✅ | 13 | 36be37d |
| 2 — Markdown + Wiki + Tags | ✅ | 44 | e96c81e |
| 3 — FTS Search | ✅ | 52 | e966ca4 |
| 4 — Semantic Search + BYOK | ✅ | 58 | d5cc2b9 |
| 5 — Graph View | ✅ | 65 | f674a2b |
| 6 — Git Sync | ✅ | 70 | 355fde3 |
| 7 — iCloud Sync | ✅ | 76 | 392588d |
| 8 — SwiftUI App UI | ✅ | — | (this commit) |
| 9 — UI / E2E Tests | ✅ | 102 total | (this commit) |

**Total: 102 tests, all passing (76 core + 12 e2e + 14 UI-state).**

## Verification
- `xcodebuild -scheme ReflectApp -destination "platform=macOS" build` → BUILD SUCCEEDED (native macOS app)
- `xcodebuild -scheme CoreTests -destination "platform=macOS" test` → TEST SUCCEEDED (102 tests)
