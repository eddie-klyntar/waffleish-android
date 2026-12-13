# Android porting baseline

## Supplied desktop source reviewed

The supplied `waffleish.zip` contains the Wails v2 / Go desktop project, frontend source and generated frontend assets, Go tests, and `DEVELOPMENT_STATUS.md`.

The desktop status documents:

- 100 built-in colour themes and 162 interface styles (115 structural and 47 expressive).
- Transactional Appearance Studio changes with Apply / Cancel and undo / redo.
- Workspace profiles, toolbar customisation, tab naming modes, and recovery browsing.
- Minimal Mode with a reduced tab-first workspace and five focused settings.
- Document-local smart completion for identifiers/declarations, recurring words, markup tag names and CSS class names.
- Optional paired brackets/quotes, selection wrapping, closer skipping, and automatic closing markup tags.
- Autosave, recovery snapshots, session restoration and file-change handling.
- Encoding and line-ending handling including UTF-8, UTF-8 BOM, UTF-16 LE/BE, Windows-1252, ISO-8859-1, CRLF, LF and CR.

## Porting principles

1. Keep the Android app a real Flutter application, not a WebView around the desktop frontend.
2. Preserve plain-text behaviour; do not add syntax highlighting, execution, compilation or automatic formatting under the guise of smart completion.
3. Learn suggestions from the active document only. Do not upload document content.
4. Use Android's Storage Access Framework for user-selected files.
5. Adapt desktop interactions for touch, the Android system keyboard, hardware keyboards and narrow displays.
6. Preserve desktop compatibility for encodings and line endings as a later explicit milestone; the first Android build intentionally starts with UTF-8.
7. Track desktop feature parity in the README rather than representing planned work as completed.
