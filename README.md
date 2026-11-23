# Pastey Local

An independent native macOS clipboard manager built using SwiftUI and AppKit, informed by REA inspection of the installed Paste 7.0.2 app, its public help, and the supplied video. This replaces the earlier prototype with working clipboard behavior and a rebuilt shelf. It does not modify Paste or import its subscription-locked history.

Open `../Pastey Local.app`. The menu-bar clipboard icon opens the shelf. The requested shortcut is **⇧⌘V**; if another app already owns it, Pastey tries **⌥⌘V**, then **⌃⌥V** and displays the active shortcut.

## Included

- A bottom shelf with light/system/dark appearance, selectable cards, scrolling and keyboard navigation.
- Text, RTF/RTFD, HTML, images, colors, links and multiple Finder file references, with original standard pasteboard representations restored when pasting.
- Single click selects; double click or Return pastes. Shift-Return pastes plain text. Command-1–9 quick-pastes the first nine visible cards.
- Multi-selection, combined text paste, a sequential paste queue, copy, delete and session undo.
- Global search across history and pinboards; app, content-type and date filters. On-device Vision OCR indexes image text.
- Full previews, explicit text/title editing, image OCR extraction and file reveal.
- Pinboards with names/colors, pin/unpin, board order, and manual item order by dragging cards before another card in the same pinboard.
- Capture pause, excluded apps, confidential pasteboard filtering, retention and capacity settings with pinned items preserved.
- Optional direct website title/image previews. These are **off by default**; enabling them visits copied URLs. Clipboard storage and OCR remain local.
- Local persistence with atomic metadata commits, separate binary payload files, legacy history migration, payload cleanup after deletion and visible storage errors.

## Permissions

Clipboard capture, search and copy work without Accessibility. To insert directly into another app or use the paste queue, enable **Pastey Local** under System Settings → Privacy & Security → Accessibility. Settings has an Enable button; the app never grants this permission itself. Until then, selecting Paste copies the item and returns to the destination app so you can press Command-V.

Launch at login is optional and off by default. Files are stored by reference; keep the original files available.

## Keyboard and mouse

| Action | Control |
| --- | --- |
| Select | Click, Left/Right arrow |
| Multi-select | Command-click, Shift-click, Shift-arrow, Command-A |
| Paste | Double-click or Return |
| Plain-text paste | Shift-Return |
| Quick paste | Command-1 through Command-9 |
| Search all history | Command-F or start typing |
| Preview / edit | Space / Command-E |
| Copy | Command-C |
| Delete / undo | Delete / Command-Z |
| New pinboard | Shift-Command-N |
| Close shelf / clear search | Escape |

Right-click a card for pin, preview/edit and sequence actions. Right-click a pinboard to rename, recolor, reorder or remove it. Removing a pinboard preserves its clips in history. Drag clips onto a pinboard to pin them. The sequence queue advances after observing Command-V; because macOS does not acknowledge when a receiving app has read the clipboard, very fast repeated or delayed-reading pastes may need manual pacing. An unrelated new copy stops the queue.

## Data and compatibility

Data lives at `~/Library/Application Support/Pastey/`: `pastey_data.json`, `Payloads/`, and `ocr_index.json`. The old prototype used this same folder; its history is migrated, so run only the new version. An untouched copy of the earlier project source is in `../backup-20261021/`.

Payloads are loaded into memory at startup. Metadata writes no longer re-encode all the stored images, but a very large image library will still consume substantial memory. Deletions remove payload files after committing metadata; session undo keeps deleted records in memory until replaced or the process exits. Filesystem removal is not a forensic secure erase.

Private/custom application pasteboard flavors outside the standard whitelist are not retained. Search OCR accuracy depends on image quality and available Vision support. Local history is not separately encrypted; it has owner-only permissions and inherits the Mac's disk protection.

## Parity boundary

This is a working independent implementation, **not a verified exact copy of every Paste 7 feature**. Cloud/account/subscription functionality is intentionally absent. Paste's screen-context Apple Intelligence suggestions, its local MCP server, gestures/App Intents, collaboration, full undo/redo history and arbitrary per-app binary clipboard formats are not implemented. This app provides a paste queue rather than a complete recreation of Paste Stack's collection hotkey behavior. Pixel-for-pixel parity, full-screen/multi-display behavior and every receiving application's custom formats have not been comprehensively verified.

The evidence and feature ledger are in `../analysis/RECONSTRUCTION_20261021.md`. Earlier static-analysis reports contain inferences that should not be treated as observed runtime behavior.

## Build

Requires an installed full Xcode for XCTest; the project supports macOS 13 or later. On this Mac the build script selects `/Applications/Xcode.app` for its process without changing the system developer selection.

```sh
./scripts/build-app.sh
```

The script builds an optimized binary, creates the independent app icon and ad-hoc signs `../Pastey Local.app`. For distribution to other Macs, a Developer ID signature and notarization would be additional work.

To run tests on this Mac:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CLANG_MODULE_CACHE_PATH=/private/tmp/pastey-clang-cache \
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/pastey-clang-cache \
swift test --scratch-path /private/tmp/pastey-test-build --disable-sandbox
```

Tests use isolated named pasteboards and temporary stores. They need access to the macOS pasteboard service; an enclosing filesystem/process sandbox can prevent that even with SwiftPM's own sandbox disabled.
