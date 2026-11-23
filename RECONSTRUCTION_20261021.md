# Pastey Local reconstruction ledger — 21 October 2026

## Target and evidence

- Installed target: `/Applications/Paste.app`, `com.wiheads.paste`, Paste **7.0.2**, build **29858846**.
- Universal binary SHA-256: `6b0925d59a31ed5d68b91c6924f76bfc4c3b2f244ade4c362036d7332ff97256`.
- Freshly extracted arm64 slice matched the prior local analysis artifact byte-for-byte: `40659898a28854154e3bf0db0d9b29dffa539a047aeed90ac43be68b27be46e9`.
- REA `inspect_plist`: `ev_a026034d780a4f9d95f8f7d60797bfc27782aa0cd54c9d2a34c62737890c4c2e` establishes bundle/version, accessory application and macOS minimum declaration.
- REA `inspect_macho`: parent `ev_7f284f104c9cb087849a9ede8153b622f4b8f9f0bd50e972793ea708750d467d`, summary `ev_4b516956e33f8e1ffcd2869d9976b0fc6c1d7873f7cf1636495c8351a354848a`. It establishes two architectures and 75 linked dependencies including AppKit, SwiftUI, CoreData, Carbon, Vision, LinkPresentation and CloudKit. Linkage is not proof of a particular runtime behavior. Import/export coverage is explicitly non-exhaustive.
- Export: `rea-session-20261021.json`; REA session closed after export.
- Previous REA Ghidra observations in `decomp/` and `work/paste.snapshot` have a matching arm64 target identity. Fresh Ghidra analysis hit its 330-second startup timeout; no fresh whole-program decompilation is claimed. The saved MainWindow initializer is an unimplemented-initializer trap and does not establish all window flags asserted in the older architecture report.
- Native visible shelf was inspected for spacing/material/card proportions. No subscription checks were patched and no locked-history database was imported.
- Supplied reference video: [Paste Review - Best Clipboard Manager for Mac!](https://www.youtube.com/watch?v=528JdoB7K_4). The page and chapter frames were inspected in the browser, including the shelf at 2:01. Transcript loading did not complete; the whole spoken walkthrough is not claimed as transcribed or verified.
- Public behavior references and specific gaps: [LOCAL_FEATURE_AUDIT.md](LOCAL_FEATURE_AUDIT.md).

## Implementation choices, distinct from observations

The independent application uses its own SwiftUI shelf, native AppKit panel, Carbon shortcut registration, a serial capture queue, a standard pasteboard representation whitelist, binary property-list payloads and atomic JSON metadata. It does not reproduce Paste's Core Data model or original source code. Its pinboard removal preserves clips; this is an explicit local design choice. Clipboard capture and search are offline; website preview fetching is an explicit opt-in.

The earlier Gemini prototype was retained and backed up before editing. New application: `../Pastey Local.app`; source: `../Pastey/`.

## Verification

- Release builds compile with the installed Xcode toolchain; local app is ad-hoc signed.
- Tests cover legacy migration, corrupt-store protection, deduplication preserving user labels/pins, retention preserving pins, rich-text/file capture, confidentiality exclusions, representation-aware hashes, immutable payload persistence, failed migration preserving prior metadata, global search, delete/prune/undo payload lifecycle, cleanup boundaries, pinboard order, RTF/plain-text restoration, image binary restoration and multi-file restoration.
- Native runtime checks exercised shelf opening, pinboard switching, keyboard preview, entering/cancelling editing, and Settings controls. Accessibility was not granted automatically; synthetic insertion and the global paste queue require the user's OS permission and were not verified with that permission.
- Final test totals and release signature checks are recorded in `VERIFICATION.md` after the final build.

## Remaining scope

See the README parity boundary. Full product equivalence has not been established: screen-context Apple Intelligence suggestions, the local MCP server, the entire Paste Stack collection workflow, arbitrary custom clipboard formats, App Intents/gestures and complete cross-app/full-screen/multi-display coverage remain open. Cloud synchronization, accounts and subscription machinery are excluded by request.
