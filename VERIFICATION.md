# Verification — Pastey Local 2.0.0

- Full XCTest suite: **18 tests passed, zero failures** on 21 October 2026. Detailed output: `final-tests-20261021.log`.
- Coverage includes clipboard representation capture/restoration, legacy migration, deduplication, privacy filtering, retention, payload lifecycle and cleanup boundaries, pinboard ordering, and actual Vision OCR recognition of a generated image.
- The OCR integration took about 60 seconds on its initial system-model invocation. OCR runs on a background queue in the app.
- Optimized release build: successful. Bundle: `../Pastey Local.app`, identifier `com.pastey.local`, version 2.0.0.
- App signature verification: `codesign --verify --deep --strict` passed. This is an ad-hoc local signature, not a notarized distribution signature.
- Info.plist validation: passed.
- Runtime checks: native shelf opened, pinboard selection worked, Space opened a full preview, Edit entered a draft editor, Cancel returned without saving, Settings exposed General/Privacy/Shortcuts, and Command-Q quit the new app.
- macOS Accessibility was not enabled automatically. Direct synthetic insertion and paste-queue consumption therefore remain dependent on user permission and have not been exercised with that permission.
- The old Gemini-built Pastey process was stopped to prevent competing history writers. Its app bundle and earlier source backup remain available.
- Optional website previews are disabled by default. Clipboard capture, storage and Vision OCR use local APIs.
- After the test suite, native live checks exposed a conditional search-focus issue. Separate search visibility and focus state fixed Command-F; global search from the Brand Elements board found the SQL clip in Code Snippets. Single-click selection and arrow navigation were verified. Escape now clears search visibility as well as focus. These UI changes and a warning cleanup were rebuilt into the release. Final native checks confirmed Command-F followed by Escape collapses the field, the pinboard editor opens and Cancel returns to the shelf, and each card exposes its own accessible button. The final signature check passed after this rebuild.

Full Paste 7 feature parity is not asserted. See `../Pastey/README.md` and `RECONSTRUCTION_20261021.md` for the explicit remaining feature and verification gaps.
