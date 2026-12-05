# Reflect

A faithful Swift/SwiftUI recreation of
[reflect-open](https://github.com/team-reflect/reflect-open): local-first,
Markdown-based notes with daily notes, wiki links, backlinks, tasks, search,
BYOK AI, audio memos, and a graph folder you own.

Your notes are plain Markdown files in a folder you choose:

```
ReflectGraph/
├── daily/2026-10-01.md     # Daily notes, named by date
├── notes/some-title.md     # Title-derived slugs, frontmatter id
├── templates/journal.md    # Note templates
├── assets/                 # Images and attachments
└── audio-memos/            # Recordings and transcripts
```

Files stay usable in any Markdown editor; Reflect adds search, backlinks,
tags, and tasks on top.

## Feature map (vs the reference app)

| Reference feature | Here |
|---|---|
| Daily notes, opens to today | ✅ Daily view with date navigation; `reflect today` |
| Wiki links `[[...]]`, backlinks, aliases (`//`, frontmatter) | ✅ foldKey matching, rename-safe links, backlink panel |
| Local search ⌘K (notes/tags/commands palette) | ✅ Command palette + search view, SQLite FTS5 snippets |
| Semantic search (optional, BYOK) | ✅ OpenAI-compatible embeddings, per-paragraph chunks, off by default |
| Ask your notes ⌘J with cited answers | ✅ OpenAI/Anthropic/Google/OpenRouter BYOK, `[1]` citations, history |
| Private notes (`private: true`) | ✅ Excluded from AI context and semantic index |
| Tasks (GFM checkboxes, daily scheduling) | ✅ Tasks view, toggle in place, `[[YYYY-MM-DD]]` scheduling |
| Audio memos → transcripts in daily note | ✅ AVAudioRecorder + Whisper-compatible transcription |
| Templates (verbatim, frontmatter titled) | ✅ `templates/`, ⇧⌘T picker |
| All Notes list, pinned, trash | ✅ Pinned shelf with explicit ordering, OS-trash deletes |
| Graph folder in iCloud with conflict handling | ✅ keep-mine / keep-theirs / keep-both (`.conflict` sidecar) |
| Git versioned backup | ✅ Identity-configurable commit/push/pull with conflict detection |
| Import / export / backups | ✅ Reflect-JSON, Markdown ZIP (ditto), hidden backup snapshots |
| Multiple graphs | ✅ Registry with recents, sidebar switcher |
| Dark mode (deep-navy canvas) | ✅ Reference token palettes, System/Light/Dark |
| `reflect` CLI | ✅ `today` / `search` / `show` / `open` / `notes` (`REFLECT_GRAPH` override) |
| Deep links / capture receiver | ✅ `reflect://` today/note/daily/new/capture (receiver contract) |
| iOS/iPadOS app | ✅ `ReflectMobile` target: tab shell, list-push iPhone, split iPad |
| Calendar on daily notes | ✅ EventKit with v1 display rules, insert-meeting |
| Chrome capture extension | Deviation: stays JavaScript; this repo ships the receiver |
| Rich ProseMirror editor, hover previews, publishing, accounts | Deviations: SwiftUI editor; no accounts/billing by design |

## Building

Requirements: Xcode 27.x, Swift 6.4 toolchain.

```bash
swift test                                   # 259 tests
swift build -c release --product ReflectCLI  # the `reflect` binary
xcodebuild -scheme ReflectApp -destination "platform=macOS" build     # macOS app
xcodebuild -scheme ReflectMobile -destination "platform=iOS Simulator,name=iPhone 17 Pro" build
```

Targets: `Reflect` (framework, macOS), `ReflectiOS` (framework, iOS),
`ReflectApp` (macOS app), `ReflectMobile` (iOS/iPadOS app), `ReflectCLI`
(command line), `CoreTests` (259 Swift Testing tests).

The CLI reads `REFLECT_GRAPH` (or the app's configured folder):

```bash
reflect today
reflect search "entanglement"
reflect show "roadmap"
```

## Plan

Development is phase-by-phase and TDD-driven; `PLAN.md` is the single source
of truth for status. Phases 0–29 are complete.

## License and support

The reference project [reflect-open](https://github.com/team-reflect/reflect-open) is MIT-licensed; this recreation follows its plain-file data model and design tokens.

This project is licensed under the MIT License (see LICENSE). The software is provided "as is", without warranty of any kind, including merchantability or fitness for a particular purpose. There is no guarantee of ongoing development, maintenance, or support.
