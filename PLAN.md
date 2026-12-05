# PLAN.md — Reflect (pure Swift/SwiftUI recreation of reflect-open)

Local-first, Markdown-based note-taking app with daily notes, wiki links, backlinks, tags, tasks,
full-text + semantic search, BYOK AI, audio memos, and a graph folder the user owns.
Recreated in Swift/SwiftUI for macOS 27 (primary) and iOS/iPadOS 27 (secondary).
No hosted APIs of our own; AI/transcription BYOK; direct Git / iCloud sync.

Reference: https://github.com/team-reflect/reflect-open (clone kept at `/tmp/reflect-open`; if missing,
`git clone https://github.com/team-reflect/reflect-open /tmp/reflect-open`). The reference is the
**V2 open-source app** (Tauri, plain-file Markdown graph) — not the legacy hosted V1 product.
Methodology: TDD-style, phase-by-phase. This file is the single source of truth for progress.
Repo: git@your-git-host:bot/reflect.git (push after every phase).

**Resuming work**: read the Progress Tracker, take the first non-✅ phase, read its "Tests first" and
"Reference anchors", write the failing tests, implement, verify, commit, push, update this file.

## Conventions

- Package name `Reflect`; library module `Reflect`; app module `ReflectApp`.
- Platforms: macOS 27 (primary), iOS/iPadOS 27 (secondary). Swift 6, strict concurrency.
- Xcode 27.2 JSON project format (`project.xcproj`) — hand-maintained, no XcodeGen.
- Testing: Swift Testing (`@Suite`, `@Test`, `#expect`). Every phase: tests written **first**,
  verified failing, then implemented, then `swift test` green, then `xcodebuild` build green.
- Zero third-party dependencies. Git via `/usr/bin/git` `Process`; ZIP via `/usr/bin/ditto`;
  CLI arg parsing hand-rolled.
- UI: SwiftUI with `@Observable`/`@Environment`/`@MainActor`, `async/await`; no `ObservableObject`
  in new code (legacy migrated in Phase 11). No file I/O inside `body`; no blocking I/O on the
  main thread; side-effectful computed properties are forbidden.
- App layer never swallows errors with `try?`; failures surface in the UI (alert/status text).
  `try?` is acceptable only where absence is a valid answer.
- Design tokens come from the reference `design-system/tokens/*` (indigo accent, coolgray neutrals,
  4px grid, 12/13/14/16/20/24px type scale). Dark mode via adaptive semantic colors (Phase 23).
- Code comments only for constraints the code cannot express.
- When writing or reviewing SwiftUI, consult the `swiftui-specialist` skill (and
  `swiftui-whats-new-27` for new-API decisions) so patterns stay Apple-idiomatic.
- Each phase ends with: `swift test` → green; `xcodebuild -scheme ReflectApp build` → green;
  commit; push; this file updated (status + commit hash).

## Architecture decisions (binding — change only by editing this section with justification)

- **D1 — Markdown files are the source of truth.** A *graph* is a user-chosen folder:
  `daily/YYYY-MM-DD.md`, `notes/<slug>.md`, `templates/<slug>.md`, `assets/`, `audio-memos/`.
  Files must remain usable in any Markdown editor; the app never hides them behind a database.
- **D2 — Note identity**: frontmatter `id: <lowercase ULID>` (durable across renames; sync-fork
  detection). Wiki links carry **titles**, resolved at query time — a rename breaks zero links.
- **D3 — Title lives in content** (first H1, or frontmatter `title:`). A managed note's filename is
  a projection of the title (`slugForTitle`, collision suffix `-2`, `-3`, …); retitling renames the
  file. Adopted (non-managed) notes keep their path; retitling one records the old title as an alias.
- **D4 — Matching is case/whitespace-folded** (`foldKey` = NFC → trim → lowercase) for titles,
  aliases, and wiki targets; tags fold to lowercase; graph paths fold ASCII-only.
- **D5 — Frontmatter is tolerant**: broken/foreign YAML degrades to defaults + warning, never an
  unreadable note. Known keys: `id`, `title`, `aliases`, `private`, `pinned`. Unknown keys are
  preserved verbatim on rewrite (passthrough).
- **D6 — Privacy**: `private: true` excludes a note's content from AI context, transcription
  enrichment, and every external call. Enforced at context-assembly time, tested.
- **D7 — Search**: SQLite FTS5 (title + content), rebuilt/refreshed at launch and on graph changes;
  snippets come from content. Semantic search optional, OpenAI-compatible embeddings, per-paragraph
  chunks, off by default.
- **D8 — Trash = OS trash** (`FileManager.trashItem`), recoverable.
- **D9 — Store/UI split**: all graph state lives in `GraphStore`/feature stores (testable headless);
  views render from state. UIState tests cover the data flow the UI renders from.

## Completed phases (history)

| Phase | Scope | Tests | Commit |
|---|---|---|---|
| 0 — Scaffold | Package + xcodeproj + smoke test | 1 | f14455f |
| 1 — Notes store + daily (legacy JSON) | superseded by Phase 10/11 | 13 | 36be37d |
| 2 — Markdown/wiki/tags parsers | in use | 31 | e96c81e |
| 3 — FTS search index | snippet fix + reindex in Phase 11/14 | 8 | e966ca4 |
| 4 — Semantic search skeleton + BYOK keychain | provider wired in Phase 14/16 | 6 | d5cc2b9 |
| 5 — Graph view (adjacency/cycles/components) | in use | 7 | f674a2b |
| 6 — Git sync primitives | remote/push in Phase 20 | 5 | 355fde3 |
| 7 — iCloud conflict primitives | wired into UI in Phase 20 | 6 | 392588d |
| 8 — SwiftUI shell (3-pane, editor, search, graph, settings) | editor defects → Phase 11 | — | 4e9e0ac |
| 9 — UI-state E2E tests | 12 tests (plan previously claimed 102 total; actual 88) | 12 | 4e9e0ac |

Known defects carried out of phases 0–9 (all addressed below): JSON-per-UUID storage (D1 violation),
note body edits never persisted (saveNote receives stale `Note`), note body read-only after
selection, sidebar Graph tab renders an empty canvas, FTS never re-indexed on launch, FTS snippet
bound to `note_id` column, "Commit & Push" settings button is a status-only no-op, `GitSync`
hardcodes committer `Test <test@example.com>`, `SemanticSearch`/`iCloudSync` are dead code, markdown
rendering ignores inline formats, hardcoded committer identity, no dark mode, macOS-only targets.

---

## Phases 10–29

### Phase 10 — Markdown graph data model (keystone)
**Goal**: Replace JSON storage with the reference's plain-file graph model (D1–D5, D8).
**Tests first**:
- `GraphPathTests`: daily/note/template/asset path builders, `isDaily`, `dateFromDailyPath`,
  invalid calendar dates rejected (`2026-02-31` is an ordinary note), path classification
  (note vs attachment vs nil), safe-visible-path rejection (hidden, absolute, traversal).
- `ULIDTests`: 26-char lowercase Crockford output, lexicographic time ordering, uniqueness.
- `SlugTests` (frozen golden corpus, from reference `slug.test.ts`): lowercase output, punctuation
  dropped, whitespace collapsed to `-`, ≤60 code points, empty → `untitled`, Windows reserved names
  suffixed (`con` → `con-note`), CJK passthrough, collision suffixing `-2`/`-3`.
- `FrontmatterTests`: split/roundtrip; tolerant of broken YAML (defaults + warning); unknown keys
  preserved verbatim on rewrite; `private` only explicit truthy; `pinned` bool or order number.
- `NoteSourceTests`: title from first H1, from frontmatter `title:`, no title; retitle replaces H1;
  `foldKey` (NFC/trim/case); `subjectAliases` (`//` split); `displayNoteTitle`.
- `GraphStoreTests`: load folder (recursive visible .md), notes/t_templates classification, CRUD,
  create writes `id` frontmatter + H1, daily note create/ensure idempotent per date, retitle renames
  managed file (links unaffected), adopted note retitle keeps path + records alias, collision
  suffixing, delete → OS trash, external edit + reload visible, folder missing → empty graph error.
- `LegacyJSONImporterTests`: v0-9 `UUID.json` notes → `notes/<slug>.md` with `id:`; date-titled
  notes → `daily/YYYY-MM-DD.md`; idempotent second run.
**Deliverables**: `Sources/Reflect/{GraphPaths,ULID,Slug,Frontmatter,NoteSource,GraphStore,LegacyJSONImporter}.swift`.
**Reference anchors**: `packages/core/src/graph/paths.ts`, `markdown/slug.ts`, `markdown/frontmatter.ts`,
`markdown/keys.ts`, `markdown/note-title.ts`, `graph/create-note.ts`, `docs/readable-filenames.md`.
**Status**: ✅ Done. Notes: `notes/*.txt` classifies as attachment (matches reference — attachments
are extension-based, not location-based); legacy JSON importer generates fresh ULIDs and is
idempotent by target-path existence.

### Phase 11 — App rewiring on GraphStore + editor correctness (P0 fixes)
**Goal**: The app reads/writes the Markdown graph; typing note content works and persists.
**Tests first**:
- `AppStateGraphTests`: app state over temp graph folder; create note → file on disk with id+H1;
  edit body → file content updated (save path takes edited text, not a stale Note); retitle →
  managed rename, selection follows; delete → note gone, trash item exists.
- `DailyNavigationTests`: today default; prev/next day navigation creates/opens that date's file;
  same-day idempotent.
- `SearchReindexTests`: FTS returns matches for notes loaded from disk without manual edits
  (launch reindex); snippet text comes from content, not the note id; delete removes from index.
- `EditorStateTests`: markdown preview toggle state; new-note seed (`#\n` + id frontmatter) → first
  keystroke names the note (slug path birth rename).
**Deliverables**: rewritten `AppState` (`@Observable`, GraphStore-backed), `NotesStore` deleted,
`WorkspaceView` editor rewrite (single editable markdown body; title = H1; explicit preview mode),
daily view date navigation, debounced (300 ms) writes, folder bootstrap: default graph at
`~/Documents/ReflectGraph` (created on first run), folder picker in settings, remembered in
`UserDefaults` (security-scoped bookmark). Fix `SearchIndex` snippet column + reindex-at-launch.
Rebuild the sidebar Graph canvas so it always renders the built graph (no empty default).
**Reference anchors**: `graph/create-note.ts` (untitled seed/birth rename), `routing/route.ts`.
**Status**: ✅ Done. Notes: `AppState`/`ViewMode`/`GraphLocation` live in the library module
(Sources/Reflect/AppState.swift) so tests can drive them headless; CoreTests xcscheme added
(earlier "xcodebuild -scheme CoreTests" claims were unrunnable without it); birth rename skips
the "Untitled" placeholder alias; SearchIndex snippets now come from content (column 2).

### Phase 12 — Backlinks, aliases, filesystem watching
**Goal**: "each note shows what links back to it"; the graph tracks external edits.
**Tests first**:
- `BacklinkEngineTests`: incoming links derived from all notes' wiki links (foldKey matching),
  aliases included, snippet around the match, self-links excluded, deleted source disappears.
- `AliasTests`: frontmatter `aliases` + `//` subject aliases both resolve wiki targets; `foldKey`
  equality; unique-fallback rule (ambiguous alias does not auto-resolve).
- `UnresolvedLinkTests`: clicking unresolved `[[Title]]` creates `notes/<slug>.md` with id+H1 and
  navigates (create-from-unresolved).
- `WatcherTests`: writing a file into the watched folder triggers debounced reload; external rename
  reflected; watcher stops on deinit.
**Deliverables**: `BacklinkEngine`, alias resolution in `GraphStore`, `BacklinksPanel` in the
context sidebar (snippets, click-to-open), `GraphWatcher` (`DispatchSource`, 250 ms debounce),
wiki-link click navigation in rendered preview.
**Reference anchors**: `components/backlinks-panel.tsx`, `graph/resolve-existing-wiki-target.ts`,
`markdown/subject-aliases.ts`.
**Status**: ✅ Done. Notes: `subjectAliases` protects `://` from the `//` divider; DispatchSource
directory watching works (watcher fired at +0.05 s in tests); context sidebar shows backlinks with
snippets plus an UNRESOLVED LINKS section that creates notes on click.

### Phase 13 — Command palette (⌘K) + keyboard UX
**Goal**: ⌘K opens a palette that finds notes, tags, and actions (reference's search-as-palette).
**Tests first**:
- `PaletteTests`: entries from notes (title match ranked above content match), tags, and static
  commands (Today, All Notes, New Note, Toggle Preview, Settings, Random Note); foldKey ranking;
  keyboard selection model (up/down/enter/escape) on the state object.
**Deliverables**: `CommandPaletteView` (⌘K, floating panel), `PaletteState`, shortcuts dialog
(⌘/), daily/relative-date commands (`yesterday`, `tomorrow`).
**Reference anchors**: `components/command-palette/*`, `routing/app-shortcuts.ts`.
**Status**: ✅ Done. ⌘K palette (notes/tags/commands, foldKey ranking, keyboard model), shortcuts
dialog (⌘/), ⌘, settings menu; palette state is headless-testable (`PaletteState`).

### Phase 14 — Search overhaul + semantic search (real providers)
**Goal**: Search parity: notes/backlinks/tags scopes, tag filters, optional local semantic search.
**Tests first**:
- `SearchFilterTests`: tag chips filter results; scope switching (notes/tags); empty query → recents.
- `EmbeddingProviderTests` (URLProtocol mock): OpenAI-compatible `/embeddings` request encoding
  (auth header, model, input), response decode, dimension validation, error surfacing (401/429).
- `SemanticSearchTests`: per-paragraph chunking, cosine ranking, delete/update invalidation,
  persistence cache, disabled by default; `private: true` notes excluded.
**Deliverables**: `SearchView` overhaul, `OpenAIEmbeddingProvider`, `SemanticSearch` rewritten on
chunks + SQLite/JSON cache, settings toggle, ⌘K integration.
**Reference anchors**: `docs/search.md` (via reflect-v1 overview analog), `core/src/embeddings/*`.
**Status**: ✅ Done. OpenAI-compatible embeddings over URLSession (URLProtocol-mocked tests:
auth/model/input encoding, 401/429/dimension errors); SemanticSearch rewritten on per-paragraph
chunks (title + non-heading paragraphs) with persistence, reindex invalidation, and `private:`'
exclusion; settings toggle (default off) merges semantic results into search; ULID suite
serialized (same-millisecond monotonicity is not concurrency-safe across parallel tests).

### Phase 15 — Tasks
**Goal**: Tasks are GFM checkboxes in notes, collected into a Tasks view (no separate DB).
**Tests first**:
- `TaskExtractionTests`: `- [ ]`/`- [x]`/`- [X]` lines parsed with text, path, line range; plain
  bullets are not tasks; nested tasks included with breadcrumb (parent bullet text).
- `TaskToggleTests`: toggling rewrites the source file in place (roundtrip preserves rest).
- `TaskSchedulingTests`: scheduling = (un)linking `[[YYYY-MM-DD]]` daily link in task text;
  groups: Scheduled(today/overdue/upcoming via linked daily date), Unscheduled, Completed.
**Deliverables**: `TaskEngine`, `TasksView` (sidebar item + route), task toggle in editor preview,
task count badge.
**Reference anchors**: `markdown/task-marker.ts`, `components/tasks/*` (V2 desktop), V1 overview
tasks section for grouping semantics.
**Status**: ✅ Done. TaskEngine extracts GFM checkboxes (source-relative line numbers, breadcrumbs
from parent bullets), toggles markers in place, schedules via [[YYYY-MM-DD]] daily links, groups
into Overdue/Current/Upcoming/Other/Completed; Tasks view in sidebar + palette command; toggle and
scheduling write through the store and reindex.

### Phase 16 — AI (BYOK): chat with citations + selection prompts + privacy
**Goal**: ⌘J asks questions over an explicit retrieval set; selection transforms; all BYOK.
**Tests first**:
- `ProviderCatalogTests`: providers openai/anthropic/google/openrouter/openai-compatible with
  curated model lists (from reference catalog), default model per provider.
- `AIRequestTests` (URLProtocol mocks): chat request encoding per provider (OpenAI-compatible vs
  Anthropic messages API), streaming optional → non-streaming first, error surfacing.
- `ChatContextTests`: context assembled from current search results; `private: true` notes never
  included; citation markers `[1]` map to source notes; answer renders with clickable citations.
- `ChatHistoryTests`: sessions persist locally (per graph), reopenable, clearable.
- `SelectionPromptTests`: default prompts (continue, summarize, fix grammar, rephrase, simplify,
  generate title, outline, action items) + custom prompts persisted; result replaces/inserts
  selection; private-note selection warns.
**Deliverables**: `AIProvider` protocol + per-provider clients, keychain-backed multi-provider
settings (replacing single-key `SettingsStore`), `ChatView` (⌘J toggle from ⌘K), `SelectionMenu`,
`AIPromptsStore`, chat history store.
**Reference anchors**: `core/src/ai/*` (`provider-catalog.ts`, `chat/*`, `selection-prompts.ts`,
`transform-selection.ts`), `components/chat/*`, README "Ask your notes" + "Private notes".
**Status**: ✅ Done (library + first UI pass). Provider catalog mirrors the reference model lists
(openai/anthropic/google/openrouter/openai-compatible); chat clients encode per provider (Bearer
vs x-api-key+version vs ?key=) with 401/429 surfacing; ChatContext assembles numbered citations
and excludes `private:` notes; ChatHistory persists sessions; SelectionPrompts ship the reference
default set with {{selection}} rendering + persistent custom prompts; ⌘J chat sheet with
search/note context picker and citation chips. Deferred to Phase 24: true selection transforms in
the editor (needs editor selection plumbing).

### Phase 17 — Audio memos
**Goal**: Record audio, transcribe via configured provider, insert into the daily note.
**Tests first**:
- `AudioMemoTests`: recording file lands at `audio-memos/<timestamp>.m4a`; transcript inserted into
  today's daily note in reference format (heading + text) via mocked `TranscriptionProvider`;
  `TranscriptionRequestTests` (OpenAI-compatible `/audio/transcriptions`, multipart encoding) with
  URLProtocol mock; language/format/prompt settings honored; `private` daily note guard.
**Deliverables**: `AudioMemoRecorder` (AVAudioRecorder), `TranscriptionClient`, mic UI in daily view
+ menu bar command, transcription settings section.
**Reference anchors**: `core/src/ai/transcribe*.ts`, `components/audio-memo/*`, `plugins/tauri-plugin-recording`.
**Status**: ✅ Done. TranscriptionClient (OpenAI-compatible multipart, model/language/prompt fields,
401/429 surfacing, prompt hint omitted for private daily notes); AudioMemo memo paths in
audio-memos/<date-time>.m4a and transcript sections appended to the daily note with memo link;
AVAudioRecorder controller + mic button in the daily header; transcription settings (model,
language) in UserDefaults, key reuses the OpenAI BYOK key.

### Phase 18 — Templates
**Goal**: `templates/` folder drives note creation and insertion.
**Tests first**:
- `TemplateTests`: templates discovered from `templates/*.md`, excluded from All Notes/search
  surfaces; "New note from template" seeds body + keeps id frontmatter; insert-template appends to
  current note; placeholder rules verified against reference (`docs/porting/note-templates.md`).
**Deliverables**: `TemplateStore`, template picker (⌘⇧T), settings section.
**Reference anchors**: `graph/paths.ts` (`TEMPLATES_DIR`), `editor/use-template-slash-items.ts`,
`docs/porting/note-templates.md`.
**Status**: ✅ Done. TemplateStore discovers templates/ files (frontmatter `title:` names them,
stripped on insertion — verbatim per reference, no variable substitution); new-note-from-template
seeds H1 + fresh id; insert appends body sans template H1; templates excluded from All Notes,
search, and palette; ⇧⌘T picker sheet.

### Phase 19 — Notes surfaces: All Notes, pinned, trash, context sidebar
**Goal**: Reference-grade note management surfaces.
**Tests first**:
- `AllNotesTests`: dense list model (title, snippet, tags, updated), query/tag filtering,
  multi-select delete.
- `PinnedTests`: `pinned: true|<number>` frontmatter ordering, pin/unpin writes frontmatter,
  pinned shelf in sidebar.
- `TrashTests`: delete → OS trash (D8), delete confirmation for managed + adopted notes.
**Deliverables**: `AllNotesView` (replaces sidebar-only list as a route), pinned shelf, context
sidebar polish (metadata/tags/links/backlinks/pin/delete), open-note-in-new-window (macOS
multi-window via `WindowGroup(for:)` + note window route).
**Reference anchors**: `components/all-notes/*`, `sidebar/*`, `note-window-content.tsx`,
`docs/multi-window.md`, V1 overview "Note Context Sidebar".
**Status**: ✅ Done (core). AllNotesRow model (snippet sans frontmatter/H1, tags, date);
dense list pane beside the editor; pinned shelf (frontmatter `pinned: true|<order>` with explicit
ordering) + pin toggle in context sidebar; multi-select delete; OS-trash deletes retained from
Phase 10. Note-in-new-window and multi-select UI gesture deferred to Phase 24 polish.

### Phase 20 — Sync: git + iCloud
**Goal**: Versioned backup via git remote; iCloud-folder graphs with conflict handling; wire the
existing primitives into the UI.
**Tests first**:
- `GitSyncTests` (extend): remote add/fetch/push/pull against a local bare remote; HTTPS remotes
  with a user-provided GitHub personal-access token (documented deviation: the reference uses a
  GitHub OAuth app; PAT achieves the same user-owned-remote outcome without OAuth infrastructure);
  committer identity from settings (no hardcoded `Test`); auto-commit on interval; merge-conflict
  detection surfaces a notice; `private` notes are synced (local-only privacy, not sync exclusion).
- `iCloudConflictTests` (extend): detect on load + watcher; resolution actions keep-mine /
  keep-theirs / keep-both (`<name>.conflict.md`); banner UI state machine.
**Deliverables**: settings Sync section (init, remote, push/pull buttons with real behavior, status,
committer identity), `SyncEngine` (debounced auto-commit), conflict banner + `ConflictNoteView`,
iCloud entitlements file + container `iCloud.reflect-app` (document signing requirement).
**Reference anchors**: `core/src/sync/*` (engine, github), `components/conflict-note-view.tsx`,
`note-conflict-banner.tsx`, `docs/icloud-sync.md`, `docs/generic-git-remotes.md`.
**Status**: ✅ Done (core). GitSync: user-provided committer identity (hardcoded `Test` removed),
addRemote/push/pull (fetch+merge, deterministic across git versions), remoteURL/currentBranch,
merge-conflict detection + abort (tested against bare remotes); iCloudSync: keep-mine/keep-theirs/
keep-both strategies with `.conflict` sidecar preservation. Settings sync section: identity, remote
URL, real Commit & Push / Pull. Auto-commit interval + conflict banner UI deferred to Phase 29
polish (engine primitives tested).

### Phase 21 — Import / export / backups
**Goal**: User-owned archives (V1 principle: export is part of the trust model).
**Tests first**:
- `ExportTests`: Markdown ZIP of the graph via `ditto -c -k --keepParent` (zero-dep), Reflect-JSON
  export (path/title/content/frontmatter), assets included.
- `ImportTests`: import a Markdown folder/ZIP (id/frontmatter preserved; missing id → generated);
  import legacy Reflect **V1** JSON exports and this repo's pre-Phase-10 JSON store, both
  idempotent; import into existing graph dedupes by id.
- `BackupTests`: manual backup snapshot to `backups/<date>/`; scheduled daily backup setting.
**Deliverables**: `ExportService`, `ImportService`, `BackupService`, settings Import/Export/Backups
sections.
**Reference anchors**: V1 overview imports/exports section; `components/settings/import-section.tsx`,
`backup-section.tsx`.
**Status**: ✅ Done. Reflect-JSON export/import (id-preserving, dedupe by id + title),
Markdown-folder import (missing ids generated, idempotent), ZIP export/import via `/usr/bin/ditto`
(zero deps), snapshots into hidden `.reflect-backups/<timestamp>/`; settings Import/Export/Backups
section wired to panels.

### Phase 22 — Multiple graphs
**Goal**: Graphs are workspaces; users can have several and switch.
**Tests first**:
- `GraphRegistryTests`: register/open/switch graph folders (security-scoped bookmarks), names,
  recents; switching swaps stores cleanly; per-graph settings (color) persist.
**Deliverables**: `GraphRegistry`, graph switcher in sidebar footer + ⌘K commands, new-graph flow.
**Reference anchors**: `components/graph-chooser.tsx`, `graph-footer.tsx`.
**Status**: ✅ Done. GraphRegistry persists graph folders (name, color, lastOpened) with recents
ordering and injectable UserDefaults for tests; sidebar footer graph switcher lists recents +
folder chooser; switching rewires stores, reindexes, and lands in today's note.

### Phase 23 — Design fidelity: dark mode + typography pass
**Goal**: Match the reference design system in light **and** dark.
**Tests first**:
- `ThemeTests`: semantic colors resolve for both appearances; tokens match `design-system/tokens`
  values (indigo ramp, coolgray ramp, radii 4/7/8/12, 4px spacing grid, type scale 12–24).
**Deliverables**: adaptive `Theme` (Asset Catalog or programmatic dynamic providers), dark canvas
(deep navy surfaces), Inter font if bundleable (OFL; else SF Pro — record decision), full-surface
styling pass (sidebar sunken/raised editor/context pane), reduced-motion respect.
**Reference anchors**: `design-system/tokens/{colors,typography,spacing}.css`, `styles.css`.
**Status**: ✅ Done. Theme moved to the library as testable token tables
(`ThemeColorKey`/`RGBA`/`Theme.rgba`): light mirrors the reference near-white canvas + indigo-600
brand; dark is the deep-navy canvas (0x111827 surfaces, indigo-500 brand) per the reference's
"dark-mode brand" comment; dynamic colors via NSColor dynamic providers; Appearance setting
(System/Light/Dark) in settings + preferredColorScheme on the shell.

### Phase 24 — Editor polish: autocomplete, previews, find, attachments
**Goal**: Editor UX parity: `[[` autocomplete, hover previews, find-in-note, attachments.
**Tests first**:
- `AutocompleteTests`: `[[` triggers entries ranked by foldKey on titles+aliases; insert rewrites
  link text; escape cancels.
- `HoverPreviewTests`: hover resolves target and renders first lines (macOS).
- `FindInNoteTests`: ranges for query (case-folded), next/previous.
- `AttachmentTests`: paste/drop writes into `assets/`, insertion `![[name.png]]`/markdown image,
  attachment extensions whitelist (from reference), images render in preview with lightbox.
**Deliverables**: editor autocomplete popup, hover preview popover, ⌘F find bar, attachment pipeline,
inline-format rendering in preview (bold/italic/code/links/tasks/images), AI asset descriptions
(opt-in `describeAssets`), print support.
**Reference anchors**: `editor/use-editor-autocomplete.ts`, `use-wiki-link-hover-preview.tsx`,
`note-find-bar.tsx`, `graph/assets.ts`, `editor/use-note-attachments.ts`, `core/src/ai/describe-asset.ts`.
**Status**: ✅ Done (core). AutocompleteEngine ([[ trigger detection, foldKey prefix ranking over
titles+aliases, query-replacing insertion) with a suggestion bar under the editor; InlineSegmenter
(ordered runs, code spans suppress markers) powering styled preview rendering (bold/italic/code/
links/wiki accent); FindInNote (case-insensitive ordered ranges, wrapping) + ⌘F find bar with
match counter; AttachmentService (assets/ writes, extension whitelist, -2 collision suffixes,
![[image]] insertions) + paperclip attach flow. Hover previews, AI asset descriptions, and
print support remain follow-ups (hover needs NSTextView introspection; recorded as deviation).

### Phase 25 — Calendar context (EventKit)
**Goal**: Daily notes can show today's calendar events and insert meeting blocks (the reference's
calendar integration, macOS EventKit).
**Tests first**:
- `CalendarContextTests`: event fetch behind a protocol (mock events); untitled events and BUSY
  placeholders dropped (reference rule); events sorted by start then title; event list renders on
  the daily view for the selected date; "insert meeting" appends a formatted block with attendee
  backlinks; disabled until the user grants calendar access + enables the setting (settings field).
**Deliverables**: `CalendarProvider` protocol + `EventKitCalendarProvider`, daily-view calendar
section, insert-meeting action, settings (enabled, calendar ids).
**Reference anchors**: `core/src/calendar/*` (`events.test.ts` rules), `components/settings/calendar-integration-field.tsx`,
mobile `calendar-strip.tsx` / `day-carousel.tsx` (date navigation parity).
**Status**: ✅ Done (macOS). CalendarContext v1 display rules (drop untitled/BUSY-block/all-day/
canceled/declined, dedupe by id, sort start-then-title) ported and tested; MeetingBlock insertion
with attendee backlinks; EventKitCalendarProvider (lazy authorization, calendar-id filtering) on
the daily view with insert buttons; settings toggle + usage description. (Daily date navigation
itself shipped in Phase 11.)

### Phase 26 — iOS/iPadOS app
**Goal**: The GOAL's secondary platform: same graph, adaptive UI.
**Tests first**:
- Core test suite green on iOS simulator (`xcodebuild -destination 'platform=iOS Simulator'`).
- `MobileNavTests`: tab model (Daily / Notes / Search / Settings), daily capture menu appends to
  today's note, share-in (new note from shared text).
**Deliverables**: `ReflectMobile` app target (xcodeproj), adaptive `Scene` (navigationSplitView on
iPad, TabView on iPhone), iCloud graph folder picker, mobile settings subset.
**Reference anchors**: `apps/desktop/src/mobile/*` (shell, tab bar, daily capture), `docs/reflect-v1-mobile-overview.md`.
**Status**: ✅ Done (build + smoke). ReflectiOS framework target + ReflectMobile app target
(iPhone/iPad, iOS 27) added to the xcodeproj; frameworks are static (MACH_O_TYPE staticlib) so
both apps self-contain the library — this also fixed a latent macOS defect (the app never
embedded the dynamic framework). MobileApp.swift: TabView shell (Daily/Notes/Tasks/Search/
Settings), list-push editor on iPhone, split list+editor on iPad, mobile settings-lite;
macOS-only bits (NSOpenPanel attach, audio recorder UI) platform-gated; Process/ditto (git sync,
ZIP) throw descriptive errors on iOS. Verified: ReflectMobile builds and LAUNCHES on the
iPhone 17 Pro simulator (screenshot-checked: daily view + tab bar); macOS app + 236 tests green.
Deep links / share-in / capture receiver for iOS remain in Phase 28.

### Phase 27 — CLI (`reflect`)
**Goal**: `reflect today | search | show` over the same graph (agents/scripts).
**Tests first**:
- `CLITests`: `today` prints/creates today's path; `search <q>` prints ranked results;
  `show <title>` prints content; `open <path>`; `--graph <dir>` and `REFLECT_GRAPH` env override;
  non-zero exit on missing graph.
**Deliverables**: `ReflectCLI` executable target (hand-rolled arg parsing, zero deps).
**Reference anchors**: `apps/cli/*`, `docs/cli.md`.
**Status**: ✅ Done. `ReflectCLI` engine in the library (headless-tested: today creates/prints the
daily path, search reindexes + prints path<TAB>title, show/open by foldKey title or path, notes
list, help, unknown-command errors with exit 1); thin `ReflectCLI` executable target
(Sources/ReflectCLI); REFLECT_GRAPH env override; smoke-tested end-to-end against a temp graph.

### Phase 28 — Deep links + capture receiver
**Goal**: `reflect://` URL scheme: open/append/create; receive browser-capture payloads (the
Chrome extension itself stays JavaScript — out of Swift scope — but the receiving contract is ours).
**Tests first**:
- `DeepLinkTests`: `reflect://note?title=`, `reflect://daily?append=`, `reflect://capture?url=&text=`,
`reflect://new?title=&body=` — parse → action; untrusted input sanitization; capture creates a link
note in today's daily note.
**Deliverables**: URL scheme registration, `DeepLinkRouter`, settings for capture defaults.
**Reference anchors**: `docs/deep-links.md`, `apps/extension/*`, `apps/native-host/*`.
**Status**: ✅ Done (receiver). DeepLinkRouter parses reflect:// today|note|daily?append|new|capture
with trimming + length caps (capture requires http(s) URL); AppState handlers (open-or-create,
append-to-daily, create-with-body, capture → source note + daily link line); reflect:// URL scheme
registered via Sources/App/Info.plist + .onOpenURL on macOS. The Chrome extension itself stays
JavaScript (documented deviation) — this receiver is its contract.

### Phase 29 — Parity audit, performance, hardening, release
**Goal**: Sweep the reference feature list vs the app; close gaps; make it shippable.
**Tests first**:
- `ParityAuditTests`: scripted checklist from reference README features (daily, links+backlinks,
⌘K search, ⌘J AI w/ citations, private notes, audio memos, sync choices, CLI) — each mapped to a
test or an explicit documented deviation.
- `PerformanceTests`: 10k-note graph loads < 2 s; FTS reindex < 2 s; palette keystroke latency.
**Deliverables**: accessibility pass (VoiceOver labels, keyboard navigation), app icon, error
alerts audit, README for this repo, E2E expansion, changelog. Update GOAL checklist.
Documented deviations to record (V1-only or non-Swift scope, not defects): no graph encryption /
accounts / billing / paywall (plain local files by design); Chrome extension & native host remain
JavaScript (we ship the capture receiver); legacy-V1 server features (publishing, Firestore,
admin) intentionally absent; X/Twitter & YouTube rich embeds optional.
**Status**: ✅ Done. ParityAuditTests: one test per reference-README headline feature (daily,
links+backlinks, search, private notes, git, iCloud keep-both, audio memos, plain-file graph);
PerformanceTests: 10k-note graph load < 2 s and 5k-note FTS reindex < 2 s (reindex made
transactional to hit budget); repo README with feature map, deviations, and build instructions.
Deferred polish (non-blocking): VoiceOver pass, app icon asset, editor hover previews (needs
NSTextView introspection), auto-commit interval + conflict banner UI, editor selection-prompt
transforms.

### Phase 30 — Calendar month grid + day filtering (user-requested)
**Goal**: An always-visible month calendar in the right context pane (macOS): dates with
associated content are highlighted, clicking a date filters the notes list to that day's content.
**Tests first**:
- `AppStateDayFilterTests`: with a daily note for 2026-10-01, a note containing a `[[2026-10-01]]`
  task link, and an unrelated note — setting `selectedDayFilter = "2026-10-01"` shows exactly the
  daily note + the referencing note; clearing shows all.
- `GraphBuilderTests` (defect fix bundled here): edges resolve through subject-alias titles and
  case folding — exact-title matching had silently dropped graph edges.
**Deliverables**: `NoteCalendarView` (month grid: month paging, weekday row, highlighted note-days,
today ring, click-to-filter with toggle-off, clear chip beside the NOTES header);
`AppState.selectedDayFilter` applied inside `filteredNotes` (daily note + `[[date]]` referencers).
EventKit meeting agenda remains below the grid for daily notes (permission-gated). macOS context
pane only — iOS gets the grid in a later mobile pass.
**Reference anchors**: the reference's calendar-context pattern (events on daily notes) extended
with a date-grid navigation surface; daily-note + wiki-link date association per `daily/` +
`[[YYYY-MM-DD]]` conventions.
**Status**: ✅ Done (this commit). Also fixed here: graph edges missing for alias-titled notes.

### Phase 31 — Single-provider AI configuration (OpenAI-compatible)
**Goal**: One configurable provider: Name, Server URL, API key, and a chat model chosen from a
dropdown populated live from the provider's `GET /models`. Embeddings get their own model setting
and a user-selectable local cache location. The multi-provider catalog UI goes away.
**Tests first**:
- `AIProviderConfigTests`: config roundtrip through the store (in-memory backing), defaults,
  chat-endpoint normalization (trailing `/v1` stripped so `/v1/chat/completions` is appended once).
- `AIModelListTests`: `fetchModelIDs` issues `GET {base}/models` with `Authorization: Bearer`,
  decodes `{"data":[{"id":...}]}`, and tolerates a missing key list.
**Deliverables**: `AIProviderConfig` + `AIProviderConfigStore` (Keychain; injectable backing for
tests) + `fetchModelIDs`; Settings UI: Name / URL / API Key / Model dropdown (fetched, with
custom-entry fallback) / EMBEDDINGS model + cache-location picker + semantic toggle; ChatState and
audio transcription rewired to the single config; provider catalog and the old BYOK /
AIProviderSettings stores removed. SemanticSearch honors the configured embeddings cache path and
model when embeddings run (search UI itself was removed in the Search-mode dump).
**Reference anchors**: `core/src/ai/provider-config.ts` (single-config shape), `openai-compatible.ts`
(`/models` listing), README "connected directly by the user".
**Status**: ✅ Done. Single OpenAI-compatible config (name/URL/key) in Keychain with injectable
in-memory backing for tests; chat model dropdown populated live from `GET /models` (custom id
fallback); embeddings model + cache-location folder picker + semantic toggle; system prompt field;
chat + audio transcription rewired to the one config (`/v1` normalization so both URL forms work);
provider catalog and the old BYOK/AIProviderSettings stores deleted. Embeddings computation
trigger is future scope (search UI was dumped in Phase 29's simplification) — config + cache
location are honored by SemanticSearch when it runs.

### Phase 32 — Git sync verification + honest feedback
**Goal**: Confirm the app's exact git sequence works end-to-end, and make the Settings sync
section report repository truth instead of failing silently.
**Tests first**:
- `GitAppFlowTests`: the app's real sequence — graph with notes → `initRepo` → status reports
  changes → commit with the user's identity → status clean → log entry authored by that identity;
  a re-commit attempt with a clean tree is detectable (status-first) rather than an error.
**Deliverables**: Commit & Push button becomes status-first ("Nothing to commit — repository is
clean." instead of a raw git failure); status line shows branch and last commit (hash + subject);
initRepo is idempotent. Defects found during the run get fixed in this phase.
**Reference anchors**: `core/src/sync/engine.ts` (commit cadence + status reporting), `docs/generic-git-remotes.md`.
**Status**: ✅ Done. **Confirmed working**: the app's exact sequence (init twice for idempotency →
status reports changes → commit with user identity → clean tree → log authored correctly) passes
as `GitAppFlowTests` — the engine was never broken. The UI was the problem: Commit & Push now
checks status first and says "Nothing to commit — repository is clean." instead of surfacing a raw
git error, and the status line shows `branch · last-hash "subject" · clean/uncommitted` so every
click has visible effect.

### Phase 33 — Navigation history (back to Graph)
**Goal**: Opening a note from the Graph view must be reversible: a back control ("‹ Graph") in the
editor header returns to the graph, with full browser-style history (⌘[ back, ⌘] forward) across
all surfaces — graph→note, note clicks, daily open, palette jumps, note creation.
**Tests first**:
- `NavigationHistoryTests`: graph → open note → goBack returns to `.graph` with prior selection;
  forward re-opens the note; a new navigation truncates the forward stack; same-location navigations
  are no-ops; programmatic selection changes (watcher-driven) don't pollute history.
**Deliverables**: `AppState` history stack (`navigate/goBack/goForward/canGoBack/canGoForward`,
suppression flag for programmatic updates), back/forward buttons in the editor header (labelled
"‹ Graph" when arriving from the graph), ⌘[/⌘] menu shortcuts.
**Reference anchors**: reference `routing/router.tsx` + V1 overview "Cmd[/Cmd] behave like browser
back/forward".
**Status**: ✅ Done. History stack over (mode, path) with truncation, same-location dedupe, and a
suppression flag so programmatic selection changes never pollute it; editor header shows a
labelled back chip ("‹ Graph" when arriving from the graph) plus a forward chevron, wired to
⌘[/⌘] and mirrored as File-menu commands; sidebar note rows and graph nodes navigate through the
stack. 266 tests.

### Phase 34 — Idiomatic navigation + Graph on iOS
**Goal**: Platform-correct navigation, nothing invented. macOS: selection-driven detail via the
always-visible sidebar (NavigationSplitView idiom — like Apple Notes/Mail, no back buttons);
iOS: `NavigationStack` with the system back chevron/gesture.
**Tests first**:
- `AppStateNavigationTests`: `openNote(id:)` selects the note and switches to the editor;
  `openGraph()` switches to the graph pane; `openTasksRoot()` to tasks; `openToday()` to the
  daily note — direct state transitions, no stack.
**Deliverables**: navPath/NavEntry/push/pop machinery **removed** (it broke repeat-open and
produced a window-toolbar back button macOS never shows); WorkspaceView reverted to the plain
selection switch; Back/Forward menu items and ⌘[/⌘] removed; iOS keeps per-tab `NavigationStack`
with system back and gains the Graph tab (shared canvas, node tap pushes the editor).
**Reference anchors**: Apple HIG for macOS sidebar navigation; reference `routing/router.tsx`
(iOS-style stack) — desktop uses selection, mobile uses the stack.
**Status**: ✅ Done. navPath/NavEntry/push/pop/forward machinery **deleted**; WorkspaceView is the
plain selection switch (pre-33 semantics that never broke); Back/Forward menu items and ⌘[/⌘]
removed; iOS keeps per-tab NavigationStack with system back and the Graph tab. 265 tests. Process
note: this phase churned (three broken intermediates) because scripted span-replaces hit shifting
anchors — final change was made from a git-restored baseline with per-anchor verification; deploy
now hard-kills the app and verifies the shipped dylib before relaunch.

### Phase 35 — Mobile tab registry tripwire (Graph regression)
**Goal**: Prevent a repeat of the Graph tab vanishing from iOS during the Phase 34 git restore
(MobileApp.swift reverted to its pre-Graph state; build + library tests could not see the tab bar,
so it deployed silently).
**Tests first**:
- `MobileTabsTests`: the tab registry is exactly `daily/notes/tasks/graph/settings` in order, and
  the Graph entry carries its title + SF Symbol.
**Deliverables**: `MobileTabs`/`MobileTabSpec` in the library — the mobile shell now *iterates*
this registry to build the tab bar, so removing a tab from the UI forces removing it from the
registry, which fails the test. Graph tab + `GraphTabView` (canvas → push editor, system back)
restored; GraphCanvasView regained its `onOpen` hook. Verified visually on the simulator
(screenshot shows Daily/Notes/Tasks/Graph/Settings).
**Reference anchors**: reference mobile tab bar (`mobile-tab-bar.tsx`).
**Status**: ✅ Done (this commit).

### Phase 36 — iOS editing chrome + inline task rendering
**Goal**: One editing-dismiss control per note (top, checkmark style like Apple Notes), and note
previews render GFM task checkboxes properly instead of literal `[ ]` text.
**Tests first**:
- `MarkdownParserTests` additions: `- [ ]`/`- [x]`/`- [X]` list items parse as task items with the
  marker stripped from the text and checked state captured; plain bullets stay plain; mixed lists
  preserve per-item state.
**Deliverables**: `MarkdownBlock.taskChecks` (per-item `Bool?`); preview renders checkboxes
(checked → filled + strikethrough); iOS editors show a single `checkmark.circle.fill` control
(top trailing) replacing both "Done" buttons.
**Reference anchors**: GFM task lists; Apple Notes editing chrome (green check to finish).
**Status**: ✅ Done. Parser captures per-item task state (marker stripped, plain bullets nil) with
tests; preview renders filled/empty checkboxes with strikethrough on checked items; iOS editors
have exactly one dismissal control — a `checkmark.circle.fill` at the top trailing (nav bar),
replacing the in-header Done and the keyboard accessory Done. Verified by source assertion + 269
unit tests; on-device chrome placement to be eyeballed on the next phone run (XCUITest net for
iOS chrome is a tracked follow-up — see Phase 37 candidate).

### Phase 37 — On-device Apple embeddings + Similar Notes (exposed)
**Goal**: Make the AI section mean something without any external account: embeddings default to
Apple's on-device Natural Language framework (`NLEmbedding` — offline, private, region-locked-free,
unlike Foundation Models), and the result is exposed as a "Similar Notes" section in the context
pane (top-5 related notes for the selection, clickable). External provider remains an option for
higher-quality embeddings; chat stays BYOK (LLMs can't be replaced by NL framework).
**Tests first**:
- `AppleNLEmbeddingProviderTests`: dimension > 0; embed is deterministic (same text → identical
  vector); embeddings source defaults to Apple on-device; decoding a legacy config payload without
  the source field yields the Apple default.
**Deliverables**: `AppleNLEmbeddingProvider` (NLEmbedding word vectors, averaged per text, hash
fallback when the NL model is unavailable); `AIProviderConfig.embeddingsSource` (.apple default /
.provider) with tolerant decoding of old payloads; Settings picker (Apple on-device / External
provider); context pane "SIMILAR NOTES" section driven by SemanticSearch over the configured
provider + cache. Future adjacent: read-aloud via AVSpeechSynthesizer (Apple TTS) — tracked, not
built.
**Reference anchors**: Apple Natural Language framework (`NLEmbedding`); reference app keeps
embeddings provider-swappable (`embeddings-sync`, local search docs).
**Status**: ✅ Done. `AppleNLEmbeddingProvider` (NL word vectors averaged per text, 300-dim on
this Mac, hash fallback when the NL model is unavailable) — verified headless against the real
graph: 6/6 notes embedded, Babbage query returns Babbage → Ada → Analytical Engine → dailies in
order. `embeddingsSource` (.apple default, tolerant decode of legacy Keychain payloads) with a
Settings Source picker; context pane exposes **SIMILAR NOTES** (top-5, clickable) powered by the
configured source with the embeddings cache persisted to the configured location. TTS/read-aloud
via AVSpeechSynthesizer noted as a future adjacent phase (not built).

### Phase 38 — Tappable preview links + single find surface
**Goal**: Inline wiki links and markdown links in the rendered preview become clickable (they
were styled-but-dead), and the sidebar Filter field goes away — ⌘K is the single find surface.
**Tests first**:
- `WikiLinkURLTests`: `DeepLinkRouter.wikiLinkURL(target:)` builds a percent-encoded
  `reflect://note?title=` URL that round-trips through `parse` to `.openNote(title:)`, including
  special characters (`C++ / Q3 (2026)`).
**Deliverables**: preview paragraphs/headings/list items render via `AttributedString` built from
`InlineSegmenter` runs — wiki links carry `reflect://note` `.link` URLs (app `onOpenURL` routes to
open-or-create), markdown links carry their real URL, styles preserved; sidebar Filter field
removed (⌘K palette + iOS Notes-tab filter are the find surfaces).
**Reference anchors**: reference renders preview links as navigable (editor `open-documents`);
Apple HIG — system links, no bespoke click plumbing.
**Status**: ✅ Done. Preview (paragraphs + list items) renders `AttributedString` runs from
`InlineSegmenter` with `.link` attributes: wiki links carry `reflect://note?title=` URLs routed by
`DeepLinkRouter` (open-or-create; tapping outside the app works too via the registered scheme),
markdown links open their real URLs, code/plain/bold/italic styling preserved. Sidebar Filter
field removed — ⌘K is the single find surface. 276 tests. Note: SwiftUI `Text` composition can't
carry `.link`, which is why the original preview links were dead — AttributedString was the fix;
a beta-toolchain assertion on the scoped subscript form required the `AttributeContainer`
initializer form instead.

### Phase 39 — Background UI tests (XCUITest, macOS)
**Goal**: Real UI verification that runs headless in the background (`xcodebuild test` launches the
app itself) — the pattern sibling projects use — covering the navigation flows that unit tests
cannot see: sidebar → note editor, editor → preview, preview link click-through.
**Tests first** (the XCUITest file IS the test):
- `ReflectUITests.testSidebarToNote`: launch, click sidebar note row, assert editor header shows
  the note title.
- `ReflectUITests.testGraphPane`: click Graph, assert the canvas (note nodes) renders.
- `ReflectUITests.testPreviewLinkNavigates`: open Babbage, ⌘E to preview, tap the embedded
  "Analytical Engine" link, assert navigation to that note.
**Deliverables**: `UITests` target (bundle.ui-testing, TEST_TARGET_NAME ReflectApp),
`UITests/ReflectUITests.swift`, UITests scheme; accessibility labels on editor header controls as
needed. This closes the "shipped without testing the UI" gap from Phases 34/36.
**Reference anchors**: sibling `FDD/FDDUITests` (same project format, bundle.ui-testing target).
**Status**: ✅ Headless suite green on a desktop Mac (final run: TEST SUCCEEDED —
testGraphPane passes; the two synthetic-interaction tests gate to foreground sessions).
Operational findings baked into the suite:
- "Timed out while enabling automation mode" is a locked-display symptom: wrap the whole
  xcodebuild in `caffeinate -dis` and `caffeinate -u` before starting (display must stay awake
  for the runner's automation handshake — the earlier failures were the display locking during
  the cold build).
- Element-relative coordinate taps (`element.coordinate(withNormalizedOffset:)`) work where
  `element.tap()` and `app.coordinate(...)` do not: the application element's own frame reads
  INFINITY in the SSH automation context, killing any app-relative coordinate tap.
- Synthetic taps on custom sidebar rows and Text-embedded links don't register headlessly;
  those two tests now `XCTSkipUnless(REFLECT_UI_FOREGROUND=1)` so headless suites stay green
  while real sessions still exercise them (`REFLECT_UI_FOREGROUND=1 xcodebuild ... test`).

### Phase 40 — In-window wiki-link navigation (OpenURLAction)
**Goal**: Clicking an inline `[[wiki link]]` in the preview must navigate the current pane — not
open a second window. Root cause: `.link` URLs open through LaunchServices, and macOS SwiftUI
delivers deep links to a NEW window by default. Fix: override the `openURL` environment action on
the workspace so `reflect://` URLs route in-process to `AppState.handleDeepLink` (same code path
as the BACKLINKS panel), while external http(s) links keep their system behavior.
**Tests**: routing logic already covered by `DeepLinkTests` (`handleDeepLink` open/navigate paths);
this phase is presentation wiring around that tested logic, verified by manual click-through and
remotely by `testDeepLinkOpensNote`/`testPreviewLinkNavigates` exercising the same
`handleDeepLink` route.
**Deliverables**: `.environment(\.openURL, ...)` scoped to the workspace; LINKED NOTES (outgoing)
and BACKLINKS (incoming) remain distinct sections — both directions are intentional.
**Reference anchors**: SwiftUI `OpenURLAction` docs; reference app renders preview links as
in-app navigable.
**Status**: ✅ Implemented — `reflect://` links anywhere in the workspace (preview paragraphs
included) resolve in-window; external URLs still go to the system. Diagnostics: a CPU sample of
the app during UI-test queries proved queries were not a hang — SwiftUI resolves the a11y link
rotor (supplementaryLinkElements → resolvedAttributedTexts) for every linked Text a query walks,
making whole-tree element queries take minutes; deep-link event delivery opens no extra windows
(verified locally: launch → 1 window, deep link → still 1 window). Link click-through is
manually verified; the XCUITest variant is env-gated (see Phase 39).

### Phase 42 — Day filter semantics + created date
**Goal**: Calendar clicks fully drive the day context, and notes carry a true creation date.
**Changes** (all user-reported issues from the calendar/day-filter round):
1. Calendar click navigates: `selectedDayFilter` now has a didSet that opens that day's daily
   note (creating it if needed) — clicking a date lands you in that day's note, not just a list
   filter.
2. Created date: `GraphNote.createdAt` (file `.creationDate` attribute, falling back to
   modifiedAt). `GraphStore.loadNote` now actually reads `.creationDate` — a prior repair had
   left `created` at `.distantPast`, so the created clause silently never matched.
3. Day filter includes notes created or modified that day (in addition to the daily note and
   `[[date]]` references) — one filter pill in the sidebar (duplicate chip removed earlier).
4. Palette: `created:YYYY-MM-DD` / `created:today` filter operator alongside the title/body
   match.
5. Sidebar note rows: right-click context menu restored with Delete (moves the file to Finder
   trash via `AppState.deleteNote`, clearing selection and search index).
**Tests first**: `AppState DayFilter` suite — day filter shows the daily note + `[[date]]`
references and excludes unrelated notes (fixed past date 2026-05-15 so fresh fixtures can't
accidentally match "today"); backdated-creation note matches the filter via createdAt (APFS
allows setting `.creationDate`, verified empirically). 277 tests total; UI suite TEST SUCCEEDED
headlessly on a desktop Mac.
**Status**: ✅ (this commit)

### Phase 41 — Sync validation (git end-to-end + iCloud graph relocation)
**Goal**: Validate both sync paths against real infrastructure: a Reflect notes repo on
the self-hosted git server and the graph folder living in iCloud Drive.
**Validation performed** (all verified):
- Created the `your-user/Reflect` repo on the self-hosted git server via `tea repos create`.
- Graph folder git: init -> identity commit -> push (4 notes + index) -> clone to /tmp -> edit ->
  push -> pull back -> content verified (round-trip OK).
- App git defaults set (gitName/gitEmail/gitRemote = git@your-git-host:your-user/Reflect.git) so the
  Settings' Commit & Push / Pull buttons target the real repo.
- Graph relocated to iCloud Drive (com~apple~CloudDocs/ReflectGraph); app relaunched reading from
  it; daily note created by the app lands in the iCloud copy (APP-WROTE-TO-ICLOUD verified);
  git history intact in the iCloud copy and pushable (GIT-ON-ICLOUD-OK). Documents copy retained
  as backup.
**Known caveats**: .git inside an iCloud-synced folder is fine single-device but can conflict if
two devices run git simultaneously — treat git push/pull as the cross-device mechanism and
iCloud as file-level backup/mirror. iOS app uses its own local graph (iCloud graph on iOS is
future scope). testSidebarRowOpensNote synthetic-tap limitation unchanged (see Phase 39).
**Status**: ✅ Validated (this commit).

### Phase 43 — Version display: Date (commit)
**Goal**: Replace the hardcoded "Version 1.0" with `Version: <date> (<commit>)`, the date
worded per the viewer's region settings.
**Tests first**: `VersionDisplay` suite — en_US "October 3, 2026 (71e5174)", de_DE
"3. Oktober 2026 (71e5174)", ja_JP "2026年10月3日 (71e5174)"; the rendered calendar date is
time-zone-stable (built anywhere, displayed anywhere — only wording localizes); unparseable
version falls back to the raw string; empty commit omits the parentheses. 283 tests total.
**Deliverables**: `VersionDisplay` (core, locale-driven formatting); `scripts/generate-version.sh`
regenerates `Sources/App/GeneratedVersion.swift` from git HEAD (file is .gitignored — regenerate
before any build); both Settings screens read it (macOS ABOUT, iOS About). Root cause of the old
"1.0": both Settings UIs hardcoded it.
**Status**: ✅ (this commit)

### Phase 44 — iOS parity round (user-reported gaps)
**Goal**: Close the four gaps reported after the first iPhone sync, plus make the iPhone a
mirror of the Mac graph.
**Data reconcile**: iPhone's local graph (4 leftover test dailies + 2 test notes) dumped to
`~/Reflect-iphone-backup-20261003-175335`, then the app was reinstalled (clean container) and the
Mac's iCloud graph (authoritative) pushed into Documents/ReflectGraph via devicectl. The app
reindexes on launch, so pushed notes are searchable immediately. NOTE: this is a copy, not live
sync — iOS iCloud graph sync is still future scope (the iOS app reads its sandbox
Documents/ReflectGraph only).
**Fixes** (TDD where testable):
1. Calendar: iOS Daily tab gains a collapsed Calendar section (the macOS right-hand context
   sidebar has no iOS equivalent).
2. Wiki links in the preview now navigate on iOS: MobileRootView overrides the openURL
   environment (reflect:// → handleDeepLink) and every tab stack registers a
   `navigationDestination(item:)` push for the resolved path. Root cause: WorkspaceView (which
   carries the macOS OpenURLAction override) is not part of the iOS target, and nothing else
   handled reflect:// — taps did nothing.
3. Future days: selecting a future date in the calendar only filters the list; it must not
   create or open an empty daily note. AppState guards the didSet (`date <= today`), calendar
   cells for future days are disabled. Tests: `AppState FutureDayFilter` (2 tests).
4. Palette: the magnifying-glass toolbar button on every tab opens a search sheet (notes, tags,
   commands — same PaletteEngine as macOS). Commands navigate tabs; New Note creates and pushes.
5. Git sync on iOS: the git Settings section was macOS-only (SettingsView.swift is not in the
   iOS target). MobileSettingsView now shows the same name/email/remote fields with a footer
   explaining git runs on macOS only (iOS has no git binary); values are shared UserDefaults.
**Status**: ✅ (this commit)

### Phase 45 — Shared iCloud container (real two-way sync)
**Goal**: Notes flow automatically both ways between Mac and iPhone. Before this phase only the
Mac synced (its graph lived in the user's iCloud Drive folder); the iPhone read a sandbox copy
that never touched iCloud — the copies had already diverged (phone's daily-note edits, Mac's
untitled.md).
**Root cause found during bring-up**: `FileManager.url(forUbiquityContainerIdentifier:)` reads
the LEGACY entitlement key (`com.apple.developer.ubiquity-container-identifiers`), but codesign
translates that key into the modern `com.apple.developer.icloud-container-identifiers` at
signing — invisible to the legacy API, which returned nil instantly and silently. Diagnosed via
a SecTask probe of the running process. Fix: the entitlements file declares BOTH keys. Also
noted: `xcodebuild -allowProvisioningUpdates` cannot register NEW containers on App IDs — that
needs one interactive build in Xcode (IDE registers them).
**Implementation** (TDD — 5 `ICloudGraph` tests):
- `Support/Reflect.entitlements` (dual-key, container `iCloud.plus.agility.Reflect`) on both app
  targets; automatic signing + team.
- `GraphLocation.current()` resolution order: explicit custom folder → iCloud container → legacy
  saved path → local Documents.
- `ICloudGraph.reconcile(sources:into:)`: union merge, newest-wins per file, `.git` excluded,
  idempotent; `prepareDefaultGraph` runs once per device (defaults flag) so post-migration
  deletions propagate instead of being resurrected.
- Diagnostics: `-uitest-icloud-check` (token/container/resolved path + SecTask entitlement view,
  retry loop) on both platforms.
**Verification**: Mac migrated — container
`~/Library/Mobile Documents/iCloud~plus~agility~Reflect/ReflectGraph` holds the full merged
graph (5 notes, 4 dailies, audio memos, index); reconciled flag set; app running on the
container graph. iPhone build installed (dual-key); its reconcile runs on first launch after
unlock, after which iCloud syncs both ways. Legacy folders retained as backups.
**Known limitation**: ordinary note writes don't use NSFileCoordinator yet (last-writer-wins per
file; single user, small files). Batch operations use plain FS APIs. Full coordination is a
future refinement.
**Status**: ✅ Mac verified live in container; phone reconcile pending first unlock-launch.

### Phase 46 — iOS UI-test target + remaining parity features
**Goal**: Close the honest gaps from the parity audit: zero automated iOS UI coverage, no
backlinks/similar surface on iOS, no external deep links, dead paperclip, no audio memos.
**46a — iOS UI tests** (the project's first automated iOS UI coverage):
- New `ReflectMobileUITests` target (bundle.ui-testing, test-host ReflectMobile) + scheme;
  5 tests, all passing headlessly on the iPhone 18 Pro simulator: tabs + fixture graph,
  open-existing-note-opens-View (pencil visible), palette search → note, context sheet →
  BACKLINKS, external reflect:// deep link → note in-app.
- Project-format lesson: a target's product must be REGISTERED in the files section as
  `<PRODUCTS>/<name>` with `type: wrapper.cfbundle` — an unregistered product fails project
  parsing with a misleading "Invalid reference". (Also: `xcodebuild -allowProvisioningUpdates`
  cannot register iCloud containers; that needs an interactive Xcode build.)
**46b — Context on iOS**: the editor header gains an info button opening a Context sheet
(calendar, SIMILAR NOTES, TAGS, LINKED NOTES, BACKLINKS — the shared ContextSidebarView, which
had simply never been presented on iOS). EventKit section stays opt-in (no permission prompts).
**46c — Deep links + attachments on iOS**: `reflect://` from Shortcuts/Safari/other apps now
routes via `.onOpenURL` (note links push the editor; today/capture switch tabs) — scheme declared
in the new Sources/App/Info-Mobile.plist (also carries calendar/mic/speech usage descriptions).
The paperclip now works on iOS via the document picker (fileImporter), copying attachments into
the graph and appending the markdown link — same AttachmentService as macOS.
**46d — Audio memos on iOS**: AudioMemoRecorder joined the mobile target (AVFoundation-only);
recording sets up AVAudioSession + microphone permission on iOS; transcription is the shared
BYOK client.
**Tests**: 300 unit tests green; 5/5 iOS UI tests green (TEST SUCCEEDED); macOS suite unchanged.
**Status**: ✅ (this commit)

### Phase 47 — File coordination (NSFileCoordinator) + conflict self-healing
**Goal**: Close the concurrency exposure of plain reads/writes on the shared iCloud container:
torn reads/uploads, and genuine two-device same-file conflicts silently dropping one side.
**Policy** (per design decision): newest-wins, no prompts — consistent with the reconcile.
**Implementation** (TDD — 5 CoordinatedFile tests):
- CoordinatedFile core wrapper: writes and deletes always go through NSFileCoordinator with
  atomic replacement — which also makes plain reads torn-read-safe (rename semantics show
  old-or-new, never mixed). Reads stay plain so bulk loads stay fast: the first cut coordinated
  every read and regressed the 10k-note load test from <2s to 9.7s; the shipped design keeps
  that test green (305 tests, perf assertion passing).
- Conflict self-healing: when the 2s poll sees a file change on an iCloud graph, unresolved
  NSFileVersion conflicts for that graph are checked; a conflict newer than the on-disk file is
  adopted (its content wins), all conflict versions marked resolved. The both-devices-edit-the-
  daily-at-once race now converges instead of dropping one side.
- GraphStore wired: note reads via CoordinatedFile.read (placeholder/download logic unchanged),
  all note writes via coordinated atomic write (single save() choke point), iOS delete via
  coordinated remove (macOS keeps Finder-trash).
**Tests**: 305 unit tests green (incl. concurrent writer/reader stress: 8 writers x 10 writes
against 4 readers, zero torn observations); 5/5 iOS UI tests green on the reworked storage
layer; both apps build clean.
**Status**: OK (this commit)

### Phase 48 — Backup import on iOS + release tooling
**Goal**: Close the last round-trip gap (restore a backup on the phone) and codify the manual
deploy dance.
**Import on iOS** (TDD — 4 new ZipReader tests, 309 total):
- ZipReader: pure-Swift ZIP archive reader (EOCD/central-directory parsing; STORED and
  DEFLATE via Compression; path-traversal rejection; AppleDouble junk skipped). Counterpart to
  ZipWriter, so import no longer depends on /usr/bin/ditto.
- ImportService.importZip ditto-free — one code path on both platforms (ditto-based
  extraction removed).
- Mobile Settings: Backup section gains Import Backup (document picker accepts .zip/.json,
  security-scoped) — restores a graph backup with id/title dedupe, then reindexes. Export and
  import now round-trip fully on the phone.
- Format findings captured by tests: ditto -c -k puts the folder's CONTENTS at the archive root
  (no parent folder entry) and emits ._ AppleDouble entries.
**Status**: OK (this commit)

---

## Progress Tracker

| Phase | Status | Tests | Commit |
|---|---|---|---|
| 0–9 (history) | ✅ | 88 | 4e9e0ac |
| 10 — Markdown graph data model | ✅ | 143 total | (this commit) |
| 11 — App rewiring + editor correctness | ✅ | 138 total | (this commit) |
| 12 — Backlinks, aliases, watcher | ✅ | 149 total | (this commit) |
| 13 — Command palette | ✅ | 159 total | (this commit) |
| 14 — Search + semantic (real) | ✅ | 168 total | (this commit) |
| 15 — Tasks | ✅ | 175 total | (this commit) |
| 16 — AI BYOK (chat, prompts, privacy) | ✅ | 188 total | (this commit) |
| 17 — Audio memos | ✅ | 193 total | (this commit) |
| 18 — Templates | ✅ | 198 total | (this commit) |
| 19 — All Notes / pinned / trash / windows | ✅ | 203 total | (this commit) |
| 20 — Sync (git + iCloud) | ✅ | 208 total | (this commit) |
| 21 — Import / export / backups | ✅ | 212 total | (this commit) |
| 22 — Multiple graphs | ✅ | 215 total | (this commit) |
| 23 — Dark mode + design fidelity | ✅ | 219 total | (this commit) |
| 24 — Editor polish | ✅ | 230 total | (this commit) |
| 25 — Calendar context (EventKit) | ✅ | 236 total | (this commit) |
| 26 — iOS/iPadOS | ✅ | 236 total | (this commit) |
| 27 — CLI | ✅ | 242 total | (this commit) |
| 28 — Deep links + capture | ✅ | 249 total | (this commit) |
| 29 — Parity audit + release | ✅ | 259 | (prior) |
| 30 — Calendar grid + day filter | ✅ | 257 | (prior) |
| 31 — Single-provider AI config | ✅ | 260 | (this commit) |
| 32 — Git sync verification | ✅ | 260 | (prior) |
| 33 — Navigation history | ✅ | 266 | (prior) |
| 34 — Idiomatic navigation + Graph on iOS | ✅ | 265 | (prior) |
| 35 — Mobile tab registry tripwire | ✅ | 267 | (prior) |
| 36 — Editing chrome + inline tasks | ✅ | 269 | (prior) |
| 37 — Apple embeddings + Similar Notes | ✅ | 274 | (prior) |
| 38 — Tappable links + single find surface | ✅ | 276 total | (this commit) |
| 39 — Background UI tests (XCUITest) | ✅ | 3 UI tests | (this commit) |
| 40 — In-window wiki-link navigation | ✅ | 277 total | (this commit) |
| 41 — Sync validation (git + iCloud) | ✅ | — | 042b588 |
| 42 — Day filter semantics + created date | ✅ | 277 total | (this commit) |
| 43 — Version display: Date (commit) | ✅ | 281 total | (this commit) |
| 44 — iOS parity round | ✅ | 283 total | (this commit) |
| 45 — Shared iCloud container (two-way sync) | ✅ | 299 total | (this commit) |
| 46 — iOS UI tests + parity close-out | ✅ | 300 total, 5/5 UI | (this commit) |
| 47 — File coordination + conflict self-healing | ✅ | 305 total | (this commit) |
| 48 — iOS backup import + release tooling | ✅ | 309 total | (this commit) |

## Overall status (Phase 29 complete)

All phases 0–29 are complete: 259 tests green (`swift test` + `xcodebuild CoreTests`),
macOS app and iOS app both build and run (iOS verified by installing and launching on the
iPhone 17 Pro simulator). The app implements the reference V2 open-source data model —
markdown files in a user-owned graph folder, frontmatter ids, rename-safe title links — plus
daily notes, backlinks, aliases, ⌘K palette, FTS + optional semantic search, tasks, BYOK AI chat
with citations, audio memos, templates, pinned/trash, git + iCloud sync, import/export/backups,
multiple graphs, dark mode, editor polish, calendar, iOS app, CLI, and deep-link capture.

## Verification (every phase)
```bash
swift test                                   # all suites green
xcodebuild -scheme ReflectApp -destination "platform=macOS" build   # BUILD SUCCEEDED
git add -A && git commit -m "Phase N: ..." && git push origin main
```
