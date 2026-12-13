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

**Status:** implemented.

- Custom Waffleish launcher icon: legacy launcher image, Android adaptive icon, and Android 13+ monochrome themed icon.
- Initial layout, system inset and editor typography polish.
- Basic settings for suggestions, delimiter pairing and editor text size.

### 0.1.2 — Durable session persistence

**Status:** implemented; force-stop/relaunch behaviour verified by the user on a real device.

- Checkpoint all open documents, including unsaved notes and the in-memory contents of opened files, to app-private storage while typing.
- Restore document contents, names, order, saved/dirty state, source URI metadata and the active document on relaunch.
- Use short debounced checkpoints after typing pauses and a one-second maximum checkpoint interval during continuous typing.
- Serialize writes so older snapshots cannot overwrite newer edits.
- Commit snapshots through a flushed temporary file and atomic rename; recover the newest valid snapshot if termination happens during a write.
- Keep drafts local and independent from the external file provider.

### 0.2.0 — Editing essentials

**Status:** implemented in source; automated regression suite added.

- Bounded, per-document undo and redo history, with word-level typing coalescing, repeated-backspace grouping, explicit command boundaries and redo-branch invalidation.
- Undo/redo restores both text and selection. Returning to a document's saved baseline clears its Modified state.
- Find next / previous, replace one and replace all, with case-insensitive search by default.
- Selection wrapping for brackets and quotes; skip an already-present closing delimiter rather than duplicating it.
- Select All, Cut, Copy and Paste actions in the editor menu.
- Hardware-keyboard shortcuts: Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z, Ctrl+A, Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+F and Ctrl+H.
- Unit and widget tests cover history grouping, redo branching, bounded history, Unicode replacement, selection wrapping, closer skipping, undo/redo and replace-all undo.

**Completion gate:** CI formatting, analysis, unit and widget tests, plus a release build. Final keyboard/IME behaviour should also be checked on the target Samsung device.

### 0.3.0 — File handling and format fidelity

**Status:** implemented in source with automated codec and persistence coverage; real-device validation across local and cloud document providers remains required.

**Focus:** make Save mean what users expect and preserve imported text.

- Use Android's Storage Access Framework with persistable document/tree URI grants; retain source URI and format metadata in the app-private session.
- Separate Save (write back to the tracked source), Save As (change the tracked destination) and Export copy (write a separate file without changing the active document's saved state).
- Confirm before replacing an existing destination; report a revoked or unavailable source grant and offer Save As rather than silently redirecting the save.
- Support UTF-8, UTF-8 BOM, UTF-16 little-endian/big-endian, Windows-1252 and ISO-8859-1. Reject unrepresentable characters when saving legacy encodings instead of substituting them.
- Detect CRLF, LF and CR newline styles, normalize to LF for in-app editing, then restore the detected style on save.
- Warn before opening files at or above 10 MiB; show explicit errors for malformed UTF-8/UTF-16 data and offer legacy-encoding selection for invalid UTF-8.

**Completion gate:** automated round-trip fixtures cover supported encodings and newline styles; CI formatting, analysis, tests and Android package builds pass. Real-device tests still need to cover local storage and cloud document providers through Android's system picker.

### 0.4.0 — Session, recovery and workspace

**Status:** implemented in source with automated recovery-store and session-metadata tests; GitHub Actions and real-device process-death validation are the remaining gates.

**Focus:** build trust around multiple documents and interrupted work.

- Create immutable timestamped full-session recovery checkpoints. Automatic checkpoints are deduplicated, rate-limited to a five-minute interval after changes and retained for up to 30 days / 20 snapshots, with a 64 MiB total storage budget. The newest valid checkpoint is preserved even when it alone exceeds that budget.
- Force a checkpoint when the app is backgrounded or detached and before a recovery restore. Recover a completely flushed temporary checkpoint after an interrupted rename; ignore corrupt entries and clean expired/excess snapshots safely.
- Browse recovery history, compare the current active document with a selected recovery version, restore a complete workspace, delete individual entries or clear recovery history.
- Persist active document, document order, names, source/parent URIs, encoding, newline style, BOM state and per-document cursor/selection offsets.
- Improve document management: rename linked SAF files where supported, duplicate into an independent unsaved document, close other documents, close all documents, detect already-open source URIs and confirm once before bulk-discarding modified documents.
- Lightweight workspace profiles remain deferred until recovery and document lifecycle behaviour are proven on real devices.

**Completion gate:** CI formatting, analysis, unit/widget tests and all Android package builds pass. Real-device checks still need to verify process-death restoration, cleanup under low storage, local/cloud providers and SAF rename behaviour.

### 0.5.0 — Smart completion parity

**Status:** implemented in source with automated completion and formatter tests; CI and real-device keyboard/IME validation are the remaining release gates.

- Rank recurring words, identifiers and common declaration forms found in the active document.
- Suggest common and document-local markup tags while completing an unfinished tag in HTML, HTM, XHTML, XML, SVG, JSX, TSX, Vue and Svelte files.
- Suggest classes collected from local class/className attributes and CSS class selectors while completing an attribute value or CSS selector in markup, CSS, SCSS, Sass and Less files.
- Refresh suggestions as the caret moves, suppress the strip for selected ranges, and keep the existing explicit-tap insertion model.
- Add optional automatic closing tags when the user types >; the setting is off by default and skips void elements, self-closing tags, unfinished quoted attributes and an existing matching closer.
- Keep the feature lexical and lightweight: it does not parse, highlight, execute, compile or format source code.

**Completion gate:** suggestions never leak across documents, never alter text without an explicit user action, and remain responsive in large documents. CI formatting, analysis, tests and Android package builds must pass; the actual Android IME/keyboard flow still needs a device check.

### 0.6.0 — Appearance and typography

**Status:** typography foundation implemented in source; exact theme/style catalogue port and full appearance validation remain open.

**Catalogues are separate contracts:** the desktop baseline documents 100 built-in colour themes and 162 interface styles, split into 115 structural and 47 expressive styles. Android must preserve these as two independent catalogues. Do not replace them with a smaller invented set or turn a theme into a style. The current desktop `waffleish.zip` and its `DEVELOPMENT_STATUS.md` / catalogue implementation are required to port exact names, IDs, tokens and style behaviour. The older GlassPad predecessor archives are not the source of truth.

**Typography foundation now in source**
- Persist independent application/interface and editor font choices.
- Import TrueType (.ttf) and OpenType (.otf) files into Waffleish's app-private font storage; validate file signatures and apply bounded file/count/storage limits. Imported fonts are not installed system-wide.
- Restore registered fonts on launch and fall back safely if a stored font is missing or cannot load.
- Adjust editor size, line height, letter spacing, horizontal editor margins and top margin without changing document contents.
- Preview changes live in the editor. Apply commits a settings batch; Cancel restores the pre-preview settings and removes fonts imported only during the cancelled batch.
- Improve the app wordmark hierarchy and animate document-title changes.

**Still required for this milestone**
- Port all 100 exact desktop colour themes and 162 exact structural/expressive interface styles as independent registries with the matching Liquid Glass / Minimal Liquid Glass material controls.
- Implement the desktop Appearance Studio transaction model for appearance changes, including preview, apply, cancel, and undo/redo, without conflating theme and style.
- Add accurate previews, search/filtering, persistence and migration for both catalogues.
- Validate contrast, font fallback, Android text scaling, reduced motion and performance on real devices.

**Completion gate:** source catalogue parity is verified against desktop IDs/names/definitions; theme and style selections remain independent; cancel leaves no persisted changes; custom fonts restore safely; formatting, analysis, tests and APK/AAB builds pass; real-device contrast, IME and performance checks are recorded.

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

The 0.4.0 Android implementation includes the editor shell, multiple documents, SAF-backed source tracking, Save / Save As / Export copy, explicit overwrite confirmation, supported text encodings and newline-style handling, durable app-private session recovery, timestamped recovery history, cursor/selection restoration, recovery compare/restore/cleanup, document rename/duplicate/close operations, per-document undo/redo, Find & Replace, clipboard actions, selection-aware delimiter pairing, context-aware document-local completion for words, declarations, markup tags and CSS classes, optional markup tag auto-closing, and text-size control.
