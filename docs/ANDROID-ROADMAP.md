# Waffleish Android — Update Roadmap

## Product direction

Waffleish Android is a native, offline-first plain-text editor. It should feel immediate and quiet: open the app, write, switch documents, and trust that drafts survive interruptions.

The Android version follows the desktop product's capabilities, but its navigation, controls and workflows must be designed for touch, the Android keyboard, hardware keyboards, small phones and larger screens. Desktop chrome will not be copied literally.

## Delivery principles

1. **Reliability before feature count.** File safety, session restoration and editor correctness take priority over visual extras.
2. **Plain text stays plain text.** No syntax highlighting, code execution, compilation, auto-formatting or cloud-based writing service.
3. **Local by default.** Suggestions are computed from the active document on-device. Document text is not uploaded.
4. **Explicit file semantics.** Opening, saving, exporting and recovering a document must be distinguishable and predictable.
5. **Mobile-first interaction.** Respect IME behaviour, touch target sizes, system insets, selection handles, accessibility and hardware-keyboard conventions.
6. **Desktop compatibility where it matters.** Encoding, line-ending and recovery behaviour should eventually preserve files rather than silently normalize them.
7. **Every milestone has a test gate.** Do not call a capability complete until its core paths have automated coverage and a real-device check.

## Milestones

### 0.1.1 — Identity and first-device polish

**Focus:** replace the stock Flutter launcher identity and make the first daily-use build feel finished.

- Custom Waffleish launcher icon: legacy launcher image, Android adaptive icon, and Android 13+ monochrome themed icon.
- Validate title/action spacing, status and navigation bar insets, editor padding, cursor visibility and bottom statistics around the on-screen keyboard.
- Tune touch targets and overflow-menu placement for narrow screens.
- Persist the user's basic editor preferences (font size, smart suggestions, delimiter pairing).
- Add clearer feedback for empty documents, file-picker cancellation and file-operation errors.

**Completion gate:** CI generates all launcher resources; formatting, analysis and tests pass; install a fresh build on a Samsung device and confirm the icon, keyboard, navigation insets and basic writing flow.

### 0.1.2 — Durable session persistence

**Focus:** restore the complete writing session after the app is removed from recents, backgrounded, or its process is reclaimed.

- Checkpoint all open documents, including unsaved notes and the in-memory contents of opened files, to app-private storage while typing.
- Restore document contents, names, order, saved/dirty state, source URI metadata and the active document on relaunch.
- Use short debounced checkpoints after typing pauses and a one-second maximum checkpoint interval during continuous typing; lifecycle callbacks provide an extra flush, not the only persistence mechanism.
- Serialize writes so older snapshots cannot overwrite newer edits.
- Commit snapshots through a flushed temporary file and atomic rename; attempt the pending snapshot if the committed snapshot is damaged.
- Keep drafts local and independent from the external file provider, so recovery does not depend on the original document URI remaining available.

**Completion gate:** automated tests cover multi-document restore, unsaved drafts, opened-file content, active-document selection, queued writes and damaged-snapshot recovery; real-device testing must include swipe-away from recents, force-stop/relaunch, and ordinary app switching.

### 0.2.0 — Editing essentials

**Focus:** make the text-editing core dependable before expanding the workspace.

- Undo and redo with predictable behaviour across typing, pairing and suggestion insertion.
- Find and Replace, including next/previous match, replace-one and replace-all.
- Reliable selection, cursor movement and selection wrapping for paired delimiters.
- Skip an existing closing delimiter instead of inserting a duplicate.
- Select All, Cut, Copy, Paste and useful editor actions in a compact mobile-friendly menu.
- Add tests for selection boundaries, Unicode text, multiline edits and undo grouping.

**Completion gate:** editing operations work with both the soft keyboard and a hardware keyboard; tests cover cursor/selection and undo history edge cases.

### 0.3.0 — File handling and format fidelity

**Focus:** make Save mean what users expect and preserve imported text.

- Separate Save, Save As and Export behaviours; retain the source document reference where Android's Storage Access Framework permits it.
- Safely overwrite an existing user-selected file and handle revoked permissions or moved files.
- Show useful file names and saved/unsaved state without confusing an exported copy with the open source.
- Add explicit encoding support: UTF-8, UTF-8 BOM, UTF-16 little-endian/big-endian, Windows-1252 and ISO-8859-1.
- Detect and preserve CRLF, LF and CR line endings; never silently rewrite a file's line endings.
- Add large-file and malformed-input handling with clear error messages.

**Completion gate:** round-trip fixtures prove the supported encodings and line endings survive open/edit/save; real-device tests cover local storage and cloud document providers through Android's system picker.

### 0.4.0 — Session, recovery and workspace

**Focus:** build trust around multiple documents and interrupted work.

- Recovery history with timestamped snapshots, restore/compare and safe cleanup.
- More robust autosave scheduling and recovery after process death, force-stop and low-storage conditions.
- Persist active document, document order, names and relevant per-document state.
- Improve tab/document management: rename, close others, close all, duplicate detection and unsaved-change handling.
- Introduce lightweight workspace profiles only after document/session behaviour is stable.

**Completion gate:** deterministic tests cover interrupted writes, corrupt snapshots, restore ordering and recovery cleanup; real-device process-death tests recover the expected drafts.

### 0.5.0 — Smart completion parity

**Focus:** bring the useful parts of desktop document-local completion to Android.

- Suggestions for recurring words, identifiers and declarations from the active document.
- Markup tag and CSS class suggestions when editing relevant plain-text files.
- Automatic closing markup tags as an optional setting.
- Selection wrapping, closer skipping and better cursor-aware suggestion refresh.
- Keep suggestions lightweight, dismissible and respectful of the mobile keyboard.

**Completion gate:** suggestions never leak across documents, never alter text without an explicit user action, and remain responsive in large documents.

### 0.6.0 — Appearance and typography

**Focus:** a coherent mobile appearance system rather than a literal port of desktop window styles.

- Curated colour themes designed for phone OLED/LCD displays and readable contrast.
- Typography controls beyond size: font family, line spacing and editor margins where the platform supports them.
- Separate editor appearance from interface density and control styling.
- Preview / Apply / Cancel behaviour for batches of appearance changes.
- Optional import/export of appearance profiles after the internal model is stable.

**Completion gate:** theme changes do not affect document content; contrast and text scaling are checked; settings survive app restarts.

### 0.7.0 — Device workflows and accessibility

**Focus:** make Waffleish work well beyond a single portrait phone layout.

- Hardware-keyboard shortcuts for common editing and file commands.
- Tablet, landscape, split-screen and foldable layout refinements.
- TalkBack labels, focus order, scalable controls and adequate contrast.
- Test common Android IMEs and selection handles across supported Android versions.

**Completion gate:** complete a documented device matrix and accessibility pass for the core editing flows.

### 1.0.0 — Release hardening

- Resolve all high-priority file-integrity, recovery, accessibility and performance issues.
- Finalize privacy and data-storage documentation.
- Configure reproducible release signing outside the public CI workflow; never store signing secrets in the repository.
- Validate APK installation/update paths and Play Store App Bundle requirements.
- Publish a feature matrix that distinguishes shipped capabilities from desktop-only or deferred features.

**Completion gate:** release candidate passes the full automated suite and real-device regression checklist.

## Explicitly out of scope

- Syntax highlighting, code execution, compilation and automatic code formatting.
- Cloud sync or uploading document contents for suggestions.
- Copying the desktop's full window chrome or all 162 interface styles onto a phone.
- Large AI models or online completion services.

## Current baseline

The 0.1.2 Android implementation includes the editor shell, multiple documents, system file picking/export, frequent app-private session checkpoints with multi-document recovery, basic Find Next, document-local word suggestions, delimiter pairing and text-size control. See the feature matrix in the [README](../README.md) and the [porting baseline](PORTING-BASELINE.md).
