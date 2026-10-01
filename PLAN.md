# PLAN.md — Reflect (pure Swift/SwiftUI recreation of reflect-open)

Local-first, Markdown-based note-taking app with daily notes, wiki links, tags, semantic search,
and a graph view. Recreated in Swift/SwiftUI for macOS 27 (primary) and iOS/iPadOS 27 (secondary).
No hosted APIs; BYOK AI; direct Git / iCloud sync.

Reference: https://github.com/team-reflect/reflect-open (cloned at /tmp/reflect-open)
Methodology: TDD-style, phase-by-phase. This file is the single source of truth for progress.

## Conventions
- Package name: `Reflect`
- Module name: `Reflect`
- Primary platform: macOS 27
- Secondary: iOS/iPadOS 27
- Swift 6 (strict concurrency)
- Xcode 27.2 JSON project format (`project.xcproj`) — hand-maintained, no XcodeGen
- Testing: Swift Testing (`@Suite`, `@Test`, `#expect`)
- TDD: for each phase, write tests first, then implement, then verify with `swift test` / `xcodebuild test`
- No comments in generated code unless required for clarity

## Architecture Overview

```
Reflect/
├── Reflect.xcodeproj/          # JSON project (project.xcproj)
├── Sources/
│   ├── App/                    # ReflectApp.swift, Scene setup
│   ├── Core/
│   │   ├── NotesStore.swift    # Note CRUD, FileWrapper-based persistence
│   │   ├── MarkdownParser.swift
│   │   ├── WikiLink.swift      # [[link]] parsing + resolution
│   │   ├── TagParser.swift
│   │   ├── DailyNote.swift
│   │   └── SearchIndex.swift   # SQLite FTS5 + embeddings
│   ├── Search/
│   │   ├── SemanticSearch.swift
│   │   └── EmbeddingProvider.swift  # BYOK protocol
│   ├── Graph/
│   │   └── GraphView.swift
│   ├── Sync/
│   │   ├── GitSync.swift
│   │   └── iCloudSync.swift
│   └── UI/
│       ├── Sidebar/
│       ├── Workspace/
│       └── ContextSidebar/
├── Resources/
└── Tests/
    ├── CoreTests/
    ├── SearchTests/
    ├── GraphTests/
    ├── SyncTests/
    └── UITests/
```

## Feature Inventory (from reflect-open analysis)

| Feature | Priority | Phase |
|---|---|---|
| Daily notes (one per day, auto-named) | P0 | 1 |
| Note CRUD (create, read, update, delete) | P0 | 1 |
| Markdown rendering | P0 | 2 |
| Wiki links `[[...]]` parsing | P0 | 2 |
| Wiki link resolution + navigation | P0 | 2 |
| Tag parsing (`#tag`) | P1 | 2 |
| Tag browsing / filtering | P1 | 2 |
| Full-text search (FTS5) | P0 | 3 |
| Semantic search (embeddings, BYOK) | P1 | 4 |
| Graph view (note relationships) | P1 | 5 |
| Git sync (direct) | P1 | 6 |
| iCloud sync | P2 | 7 |
| Three-pane UI (Sidebar, Workspace, Context) | P0 | 1 |
| Search UI | P0 | 3 |
| Settings (BYOK provider config) | P1 | 4 |

## Phases

### Phase 0 — Scaffold
**Goal**: Compiling project skeleton with test target, Swift Testing configured.
**Deliverables**:
- `Reflect.xcodeproj` (JSON format)
- `Sources/App/ReflectApp.swift` (minimal `@main`)
- `Tests/CoreTests/ScaffoldTests.swift` (smoke test)
- `swift test` / `xcodebuild test` pass

**Status**: ⬜ Not started

---

### Phase 1 — Core Notes Store + Daily Notes
**Goal**: Note CRUD backed by `FileWrapper` / `ReferenceFileDocument`, daily note auto-creation.
**Tests first**:
- `NotesStoreTests`: create, read, update, delete note
- `NotesStoreTests`: note persistence (round-trip via `FileWrapper`)
- `DailyNoteTests`: daily note created once per day, correct naming
- `DailyNoteTests`: navigating to today's note
**Deliverables**:
- `Core/NotesStore.swift`
- `Core/DailyNote.swift`
- Three-pane UI skeleton (Sidebar shows notes, Workspace shows selected note, ContextSidebar placeholder)

**Status**: ⬜ Not started

---

### Phase 2 — Markdown + Wiki Links + Tags
**Goal**: Render Markdown in workspace; parse and navigate wiki links; parse tags and filter by tag.
**Tests first**:
- `MarkdownParserTests`: headings, bold, italic, code blocks, lists, links
- `WikiLinkTests`: parse `[[Note Title]]`, `[[Note|Display]]`, `[[Note#Heading]]`
- `WikiLinkTests`: resolve link to existing note, handle broken links
- `TagParserTests`: parse `#tag`, `#multi-word-tag`, extract all tags from note
- `TagFilterTests`: filter notes by tag
**Deliverables**:
- `Core/MarkdownParser.swift`
- `Core/WikiLink.swift`
- `Core/TagParser.swift`
- UI: Markdown rendered in workspace, clickable wiki links, tag badges, tag filter in sidebar

**Status**: ⬜ Not started

---

### Phase 3 — Full-Text Search
**Goal**: SQLite FTS5 index; search UI in sidebar/workspace.
**Tests first**:
- `SearchIndexTests`: index a note, search by keyword, search by phrase
- `SearchIndexTests`: delete note from index, update note in index
- `SearchIndexTests`: fuzzy match, prefix match
**Deliverables**:
- `Core/SearchIndex.swift` (SQLite FTS5)
- UI: search field in sidebar, results list, click to navigate

**Status**: ⬜ Not started

---

### Phase 4 — Semantic Search + BYOK
**Goal**: Embedding provider protocol; BYOK configuration; semantic search.
**Tests first**:
- `EmbeddingProviderTests`: protocol conformance, mock provider returns expected shape
- `SemanticSearchTests`: semantic similarity ranking (with mock embeddings)
- `SettingsTests`: persist BYOK API key, provider selection
**Deliverables**:
- `Search/EmbeddingProvider.swift` (protocol)
- `Search/SemanticSearch.swift`
- UI: Settings screen for BYOK (provider, API key, model)

**Status**: ⬜ Not started

---

### Phase 5 — Graph View
**Goal**: Visualize note relationships (wiki links) as a graph.
**Tests first**:
- `GraphTests`: build adjacency from wiki links
- `GraphTests`: detect cycles, disconnected components
- `GraphTests`: node/edge count correctness
**Deliverables**:
- `Graph/GraphView.swift` (SwiftUI `Canvas` or `Path`-based)
- UI: toggle graph view in workspace

**Status**: ⬜ Not started

---

### Phase 6 — Git Sync
**Goal**: Direct Git sync (init, commit, push, pull) without hosted API.
**Tests first**:
- `GitSyncTests`: init repo, commit notes, read log
- `GitSyncTests`: pull with conflict detection
**Deliverables**:
- `Sync/GitSync.swift`

**Status**: ⬜ Not started

---

### Phase 7 — iCloud Sync
**Goal**: `NSUbiquitousContainer` / CloudKit sync.
**Tests first**:
- `iCloudSyncTests`: container URL resolution
- `iCloudSyncTests`: file conflict resolution strategy
**Deliverables**:
- `Sync/iCloudSync.swift`

**Status**: ⬜ Not started

---

## Progress Tracker

| Phase | Status | Notes |
|---|---|---|
| 0 — Scaffold | ⬜ | |
| 1 — Core Notes + Daily | ⬜ | |
| 2 — Markdown + Wiki + Tags | ⬜ | |
| 3 — FTS Search | ⬜ | |
| 4 — Semantic Search + BYOK | ⬜ | |
| 5 — Graph View | ⬜ | |
| 6 — Git Sync | ⬜ | |
| 7 — iCloud Sync | ⬜ | |
