# Paste local feature audit

Checked 2026-10-21 against official Paste help and the existing Pastey source before this session's changes. This document describes documented behavior, source observations and unresolved parity work separately. No protected Paste history was read. No subscription checks were modified.

## Highest priority gaps in the starting prototype

| Priority | Local behavior | Starting Pastey behavior | Evidence |
|---|---|---|---|
| P0 | Single click selects; double click or Return pastes. Without Accessibility, the same action copies for manual Command-V. | Single click immediately calls paste; no key navigation or visible fallback guidance. | [Copy and paste troubleshooting](https://pasteapp.io/help/copy-paste-not-working), [Direct Paste](https://pasteapp.io/help/paste-directly-to-other-applications); `PasteyShelfView.swift` and `QuickPasteManager.swift` |
| P0 | Preserve original clipboard formats unless plain text is requested. Capture text, links, images, files, colors. | Text and TIFF capture only; quick-paste always writes `.string`, including image descriptions. `asPlainText` has no effect. | [What Paste captures](https://pasteapp.io/help/what-paste-captures), [Plain text](https://pasteapp.io/help/paste-as-plain-text); monitor and quick-paste source |
| P0 | Arrow selection, Return paste, Shift-Return plain text, Command-C copy and Command-1 through 9 quick paste. | `selectedIndex` only changes on hover; no keyboard event implementation. | [Keyboard shortcuts](https://pasteapp.io/help/keyboard-shortcuts); shelf source |
| P1 | Context-menu pin/unpin, item rename, text edit, item deletion and preview. | No item context menu; existing storage methods are not connected to controls. | [Pinboards](https://pasteapp.io/help/organize-with-pinboards), [Edit and label](https://pasteapp.io/help/edit-items-before-pasting); shelf source |
| P1 | Search across all lists, with source-app, type and date filters; searchable image text. | Search is constrained to current pinboard; only substring content/title/source matching; type filter exists in storage but lacks a UI. No OCR. | [Search and filters](https://pasteapp.io/help/search-and-filters); storage/shelf source |
| P1 | Editable name/color for pinboards; reorder boards and their items; drag item onto a board; one board per item. | Board creation only. The single `pinboardId` model is compatible with one-board membership. | [Pinboards](https://pasteapp.io/help/organize-with-pinboards); shelf/storage source |
| P1 | Pause capture; ignore selected apps and confidential/transient pasteboard contents; controllable retention with pinned preservation. | Basic markers/password-manager filtering only, fixed 250-entry cap, no settings. | [Privacy](https://pasteapp.io/help/exclude-apps), [Retention](https://pasteapp.io/help/control-history-retention); monitor/storage source |
| P2 | Paste Stack: Shift-Command-C starts collection; normal copies enter an ordered temporary queue; Command-V consumes in order; reverse direction and remove entries. | Absent. | [Paste Stack](https://pasteapp.io/help/using-paste-stack) |
| P2 | Quick Look/Space, open link/file/Command-O, new text/Command-N, edit/Command-E, label/Command-R, undo/Command-Z. | Absent. | [Keyboard shortcuts](https://pasteapp.io/help/keyboard-shortcuts), [Edit and label](https://pasteapp.io/help/edit-items-before-pasting) |
| P2 | Local context suggestions powered by Apple Intelligence on macOS 26+, with an explicit setup and Screen Recording permission. | Absent. | [Intelligent Clipboard](https://pasteapp.io/help/intelligent-clipboard) |

## Precise interaction notes

- Search: opening Paste and typing begins searching; Command-F focuses search. Return first transfers focus to results, then Return pastes; Tab switches field/results. Escape dismisses search. Command-G jumps from a search hit to its owning list. Type/app/date filters remain visible. OCR results highlight matching words. These are documented product behaviors, not yet observed in the installed locked app.
- Pins: an item remains visible in clipboard history when pinned; it belongs to only one board. Pinned items survive history expiry. Documentation says deleting a board deletes its items, which conflicts with the earlier architecture report's assertion that it only unpins. A local implementation choosing unpin-on-delete should label the action honestly rather than claim identical behavior.
- Retention: Paste documents 1 day, 1 week, 1 month (default), 1 year and forever. Reducing the time limit asks before deleting existing older unpinned content. Erase history preserves pinned content.
- Color recognition: the current official article says only a standalone six-digit hex code is a color, either prefixed by `#` or containing A-F. `#FFF`, rgb(), names and plain numeric codes remain text. Starting Pastey instead classifies three-digit `#RGB` as color and misses six-character values without `#`.
- Plain text: Shift-Return acts in the Paste window; there is also an always-plain-text setting. Existing clipboard contents are not automatically stripped. The modifier is configurable in Paste.
- Privacy: excluding an app affects future capture only. Paste documents that password-manager browser extensions can evade sensitive-content detection. A clone should not promise universal secret detection.

## Evidence quality of the existing architecture report

`PASTE_ARCHITECTURE.md` calls itself a static and dynamic report, but its verification table cites symbols, strings, Core Data model facts and pseudocode; it supplies no live scenario evidence IDs or recordings. The following require qualification:

1. A compiled v11 model establishes a shipped schema, not that v11 is the active runtime store version. The exact item enum integer mapping is not established by entity field names.
2. A `checksum` property, SHA-256 imports and related names do not alone prove which bytes are hashed, deduplication scope, or timestamp/pin preservation behavior.
3. `SelfInvalidatingTimer`, `changeCount` and diagnostic strings support a polling hypothesis; they do not establish the interval, queue scheduling, races or end-to-end privacy behavior.
4. Classifier prompt text is evidence of a shipped prompt candidate. It does not establish that every copied item is classified, or that classified secrets are purged. Likewise a ScreensharingPrivacyManager name does not establish exact pause/blur behavior.
5. Local MCP tool class names and endpoints support a local-server hypothesis; protocol/authentication details, destructive confirmation semantics and actual server availability need focused code or runtime evidence. They are not tested by the current Pastey prototype.
6. Shelf materials, activation policy, animation timing, screen choice, exact geometry and key focus need direct UI/runtime verification. Static NSPanel relationships cannot establish pixel fidelity.
7. The lock-view symbols do not grant access to protected data and were not used to bypass subscription checks.

The existing decompilation files do contain REA records: MainWindow init `ev_ea55dc5de2e6fae7f31ca9633e9dccf2c476ea6583d3ece3cfe70213b4d18336`; showWindow `ev_f899820170621e428ff20eb6bacd2e17c0792397996f748486d1fe990ba45c22`; ContextMonitor save `ev_11286efa9660eeaedbd0af64901030d8325041fe97a3bde424afe7cbd710da70`. They are static pseudocode evidence, not runtime observations.

## Parity boundary

The current official local feature set includes more than capture and a horizontal shelf: rich editing, OCR, sequence pasting, multi-selection, drag/drop ordering, settings, local suggestions and local MCP. Sync, shared boards and cross-device work are cloud-related exclusions. Intelligence and MCP are local and cannot be silently counted as cloud exclusions.

The supplied walkthrough [YouTube reference](https://www.youtube.com/watch?v=528JdoB7K_4) could not be fetched by web tools (cache miss; ID search returned no result). No claim about its exact visible dimensions or behavior is made here. Parent session owns UI playback and visual comparison.
