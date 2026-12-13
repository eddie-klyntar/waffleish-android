# Waffleish Android

A native Android edition of **Waffleish**, rebuilt with Flutter and Dart. The desktop Wails v2 / Go application remains a separate product; this repository is an Android-focused implementation of its plain-text editing philosophy and Minimal Mode direction.

> **Development status:** version 0.3.0 adds Storage Access Framework-backed opening and saving, separate Save / Save As / Export copy workflows, explicit overwrite confirmation, text encoding support and newline-style preservation. The editing essentials and durable multi-document session recovery from 0.1.2 remain in place. The Android edition is still a staged port, not feature-parity with desktop.

## Current implementation

- Flutter Material 3 interface with an opaque, distraction-light editor surface.
- Multiple in-memory documents with a horizontally scrollable document switcher.
- Open text documents through Android's Storage Access Framework with persisted URI access where the provider supports it.
- Save updates the tracked source file; Save As changes the document's tracked destination; Export copy writes a separate file without marking the active document as saved.
- Existing files are replaced only after an explicit confirmation in Save As / Export. A revoked or unavailable source grant produces a Save As recovery path instead of silently creating a different file.
- Detect and preserve UTF-8, UTF-8 BOM, UTF-16 LE/BE, Windows-1252 and ISO-8859-1. Unsupported characters are never silently substituted when saving legacy encodings.
- Detect CRLF, LF and CR newline styles, edit normalized text internally, and restore the detected style when saving.
- A confirmation warning appears before opening text files at or above 10 MiB to make the memory cost visible.
- Serialized, atomic snapshot writes with a recoverable temporary snapshot to reduce corruption and stale-write risks.
- Per-document undo/redo history, bounded to 400 snapshots per document, with word-level typing grouping, repeated-backspace grouping and atomic command boundaries.
- Find next/previous, replace one and replace all; search is case-insensitive by default.
- Select All, Cut, Copy and Paste actions in the editor overflow menu.
- Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z, Ctrl+A, Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+F and Ctrl+H shortcuts for hardware keyboards.
- Delimiter pairing supports wrapping selected text and skipping an existing closing bracket or quote.
- Document-local word suggestions, ranked by frequency.
- Editor text-size control and live line, word and character statistics.
- GitHub Actions builds universal APK, ABI-split APKs, and an Android App Bundle.

## Desktop feature parity

The supplied desktop source archive and its DEVELOPMENT_STATUS.md describe a larger feature set. Android will implement it in mobile-appropriate stages rather than copying desktop window chrome literally.

| Area | Desktop reference | Android status |
|---|---|---|
| Plain-text editing | Core editor | Initial implementation |
| Multiple documents | Tabs and session state | Mobile document strip |
| Open / Save / Save As | Native desktop dialogs and backend | SAF source tracking; Save, Save As and Export copy are distinct |
| Smart completion | Active-document identifiers, words, declarations, markup tags and CSS classes | Basic document-local word suggestions |
| Bracket and quote pairing | Optional, including selection wrapping and closer skipping | Pairing, selection wrapping and closer skipping implemented |
| Find / Replace | Find support | Find next/previous, replace one/all implemented |
| Undo / Redo | Native editor history | Bounded per-document history implemented |
| Clipboard actions | Native editor actions | Select All, Cut, Copy, Paste implemented |
| Autosave / recovery | Autosave, snapshots and recovery history | Frequent app-private session checkpoints; recovery history planned |
| Encoding and line endings | UTF-8, UTF-8 BOM, UTF-16 LE/BE, Windows-1252, ISO-8859-1; CRLF/LF/CR | Supported encodings and detected newline styles implemented |
| Themes and styles | 100 colour themes and 162 interface styles in the supplied desktop status | Mobile theme system planned |
| Typography | Detailed per-target typography settings | Basic editor size control |

## Android roadmap

The staged update plan, priorities, dependencies and completion gates live in [docs/ANDROID-ROADMAP.md](docs/ANDROID-ROADMAP.md).

Version 0.3.0 focuses on file handling and format fidelity. The next milestone is session and recovery improvements: timestamped recovery history, document management and stronger process-death safeguards.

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

Document drafts and session metadata are stored in the application's private support directory. Opening and saving documents uses Android's Storage Access Framework. Waffleish stores the granted document or directory URIs in its private session snapshot and does not request broad storage access. Document contents are not sent to a cloud service by this implementation.

## Scope guardrails

Waffleish remains a plain-text editor. Smart completion is not syntax highlighting, code execution, compilation, automatic formatting, or an AI service. Suggestions are local to the active document; document text is not uploaded.

## Source reference

See [docs/PORTING-BASELINE.md](docs/PORTING-BASELINE.md) for the desktop source review and porting principles. The Android application is a Flutter/Dart rewrite, not a WebView around the desktop frontend.
