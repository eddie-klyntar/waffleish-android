# Waffleish Android

A native Android edition of **Waffleish**, rebuilt with Flutter and Dart. The desktop Wails v2 / Go application remains a separate product; this repository is an Android-focused implementation of its plain-text editing philosophy and Minimal Mode direction.

> **Development status:** v0.6.0 is in progress. The typography foundation now supports separate interface/editor fonts, private TTF/OTF imports, line spacing, letter spacing, editor margins, live preview and Apply/Cancel. The exact desktop appearance catalogues are not yet ported; the original desktop source bundle is required to preserve all 100 themes and 162 interface styles without inventing replacements. v0.3.0, v0.4.0 and v0.5.0 are merged into `main`.

## Current implementation

- Flutter Material 3 interface with an opaque, distraction-light editor surface.
- Multiple in-memory documents with a horizontally scrollable document switcher.
- Open text documents through Android's Storage Access Framework with persisted URI access where the provider supports it.
- Save updates the tracked source file; Save As changes the document's tracked destination; Export copy writes a separate file without marking the active document as saved.
- Existing files are replaced only after an explicit confirmation in Save As / Export. A revoked or unavailable source grant produces a Save As recovery path instead of silently creating a different file.
- Detect and preserve UTF-8, UTF-8 BOM, UTF-16 LE/BE, Windows-1252 and ISO-8859-1. Unsupported characters are never silently substituted when saving legacy encodings.
- Detect CRLF, LF and CR newline styles, edit normalized text internally, and restore the detected style when saving.
- A confirmation warning appears before opening text files at or above 10 MiB to make the memory cost visible.
- Timestamped recovery history stores up to 20 distinct session checkpoints for 30 days, within a 64 MiB total storage budget. Changed sessions are checkpointed at five-minute intervals; app backgrounding and explicit recovery actions can force a checkpoint.
- Recovery history can preview and compare the active document, restore a full workspace, delete individual recovery points, or clear the history. A valid flushed temporary checkpoint is promoted after an interrupted write.
- Each document restores its cursor/selection as well as its text, source URI, encoding, newline style, name and position in the workspace.
- Document actions include rename (including the linked SAF file when available), duplicate as an independent unsaved document, close, close other documents and close all documents. Bulk closing asks once before discarding modified documents.
- Serialized, atomic snapshot writes with a recoverable temporary snapshot to reduce corruption and stale-write risks.
- Per-document undo/redo history, bounded to 400 snapshots per document, with word-level typing grouping, repeated-backspace grouping and atomic command boundaries.
- Find next/previous, replace one and replace all; search is case-insensitive by default.
- Select All, Cut, Copy and Paste actions in the editor overflow menu.
- Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z, Ctrl+A, Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+F and Ctrl+H shortcuts for hardware keyboards.
- Delimiter pairing supports wrapping selected text and skipping an existing closing bracket or quote.
- Context-aware, document-local completion: recurring words, identifiers and declarations are ranked from the active document; markup tags are suggested while typing tag names in HTML, XML, SVG, JSX, Vue and Svelte files; CSS classes are sourced from local class/className attributes and selectors.
- Cursor-aware completion refreshes when the caret moves and never mixes suggestions across open documents. Suggestions are inserted only after an explicit tap.
- Optional automatic closing markup tags inserts the matching closer when > is typed. It is disabled by default and skips void/self-closing elements, unfinished quoted attributes and existing matching closers.
- A transactional Typography Studio with independent interface/editor font choices, private TTF/OTF import, editor size, line height, letter spacing and margins. Preview is live; Apply persists and Cancel restores the previous settings.
- Imported fonts are stored in app-private storage, capped at 20 MiB per font, 20 fonts and 100 MiB total; they are not installed system-wide.
- Live line, word and character statistics.
- GitHub Actions builds universal APK, ABI-split APKs, and an Android App Bundle.

## Desktop feature parity

The supplied desktop source archive and its DEVELOPMENT_STATUS.md describe a larger feature set. Android will implement it in mobile-appropriate stages rather than copying desktop window chrome literally.

| Area | Desktop reference | Android status |
|---|---|---|
| Plain-text editing | Core editor | Initial implementation |
| Multiple documents | Tabs and session state | Mobile document strip |
| Open / Save / Save As | Native desktop dialogs and backend | SAF source tracking; Save, Save As and Export copy are distinct |
| Smart completion | Active-document identifiers, words, declarations, markup tags and CSS classes | Context-aware words/declarations, markup tags and CSS classes; optional auto-close tags |
| Bracket and quote pairing | Optional, including selection wrapping and closer skipping | Pairing, selection wrapping and closer skipping implemented |
| Find / Replace | Find support | Find next/previous, replace one/all implemented |
| Undo / Redo | Native editor history | Bounded per-document history implemented |
| Clipboard actions | Native editor actions | Select All, Cut, Copy, Paste implemented |
| Autosave / recovery | Autosave, snapshots and recovery history | App-private session checkpoints, bounded recovery history, restore/compare and cleanup implemented |
| Encoding and line endings | UTF-8, UTF-8 BOM, UTF-16 LE/BE, Windows-1252, ISO-8859-1; CRLF/LF/CR | Supported encodings and detected newline styles implemented |
| Themes and styles | 100 colour themes and 162 interface styles (115 structural, 47 expressive) | Exact catalogue port pending the current desktop source bundle; themes and styles remain separate |
| Typography | Detailed per-target typography settings | Independent interface/editor font, imported TTF/OTF, size, line/letter spacing, margins, live preview and Apply/Cancel |

## Android roadmap

The staged update plan, priorities, dependencies and completion gates live in [docs/ANDROID-ROADMAP.md](docs/ANDROID-ROADMAP.md).

Version 0.4.0 focuses on session, recovery and workspace reliability. Lightweight workspace profiles remain deferred until recovery history and document lifecycle behaviour have been validated on real devices.

## Build locally

Install Flutter (the Android Studio IDE is not required if Android command-line tools are already available), then run:

    flutter create --platforms=android --org com.eddieklyntar --project-name waffleish .
    flutter pub get
    dart run flutter_launcher_icons
    flutter analyze
    flutter test
    flutter build apk --release

The Android host directory is generated from the Flutter SDK in CI, so the repository can remain focused on Dart source and workflow configuration. The application ID generated by this workflow is com.eddieklyntar.waffleish.

## GitHub Actions

.github/workflows/android-build.yml runs on pushes and pull requests to main, and can also be started manually through **Actions → Android CI → Run workflow**.

It generates the Android host project on the GitHub runner, caches Gradle dependencies, resolves packages, generates the branded launcher icons, checks formatting, analyzes Dart code, runs tests, and builds. The first APK build retries transient dependency-download failures:

- Universal release APK.
- ABI-split release APKs (including arm64-v8a where supported by Flutter).
- Android App Bundle (.aab) for Play Store distribution.

Build outputs are attached to the workflow run as downloadable artifacts. CI signing is not configured; the release APK is suitable for installation/testing but is not a Play Store-signed production release.

## Storage and privacy

Document drafts, session metadata and the bounded recovery history are stored in the application's private support directory. Opening and saving documents uses Android's Storage Access Framework. Waffleish stores the granted document or directory URIs in its private session snapshot and does not request broad storage access. Document contents are not sent to a cloud service by this implementation.

## Scope guardrails

Waffleish remains a plain-text editor. Smart completion is not syntax highlighting, code execution, compilation, automatic formatting, or an AI service. Suggestions are local to the active document; document text is not uploaded.

## Source reference

See [docs/PORTING-BASELINE.md](docs/PORTING-BASELINE.md) for the desktop source review and porting principles. The Android application is a Flutter/Dart rewrite, not a WebView around the desktop frontend.
