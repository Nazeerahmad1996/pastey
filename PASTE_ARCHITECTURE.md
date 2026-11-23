# Reverse Engineering Architecture Specification: Paste for macOS (v7.0.2)

> **Document Type:** Static & Dynamic Reverse Engineering Architecture Report  
> **Target Application:** Paste for Mac (`/Applications/Paste.app`, bundle `com.wiheads.paste`, version 7.0.2)  
> **Toolchain Used:** REA (Reverse Engineer Anything v6.7.0), Ghidra 12.1.4, LLVM otool/nm, Apple binary triage tools  
> **Scope:** Subsystems 1 (Clipboard Capture), 2 (Data Storage, Schema & Local MCP Server), and 3 (Overlay UI & Hotkey / Quick-Paste). *Excludes CloudKit and multi-device sync.*

---

## 1. System Overview & Modular Architecture

Paste is a visual clipboard manager compiled as a 64-bit universal Mach-O binary (`arm64` and `x86_64`) targeting macOS. The core runtime is constructed using contemporary Swift with Swift Concurrency (`@MainActor`, async tasks) and modern AppKit paired with SwiftUI hosting.

The application architecture is cleanly factored into dedicated Swift packages and modular subsystems:

```mermaid
graph TD
    subgraph macOS Environment
        PB[NSPasteboard.general]
        CG[Carbon HotKey / Accessibility API]
        TGT[Active Target Application]
    end

    subgraph "Subsystem 1: Capture Engine"
        MON[PasteboardHistoryManager]
        TIMER[SelfInvalidatingTimer]
        COMP[PasteboardItemComposer]
        PROC[PasteboardItemProcessor]
        PRIV[ScreensharingPrivacyManager & Banned Types]
    end

    subgraph "Subsystem 2: Storage & MCP"
        CD[Core Data Stack v11]
        SQL[SQLite Persistent Store]
        CAP[PasteboardHistoryCapacity]
        MCP[HummingbirdMCPBridge /mcp]
    end

    subgraph "Subsystem 3: Presentation & Dispatch"
        HOT[GlobalShortcutMonitor]
        WIN[MainWindowController / MainWindow NSPanel]
        COLL[ItemCollectionView]
        ACT[DirectPasteAction & AccessibilityService]
    end

    TIMER -->|Poll changeCount| PB
    PB -->|Extract Data| COMP
    COMP -->|Sanitize & Filter| PROC
    PRIV -.-> PROC
    PROC -->|SHA-256 Checksum & Dedup| MON
    MON -->|Persist Records| CD
    CD --> SQL
    CAP -->|Prune Expired| CD

    MCP <-->|Query & Mutate| CD

    CG -->|Trigger Activation| HOT
    HOT -->|Toggle Display| WIN
    WIN --> COLL
    COLL -->|Select Item| ACT
    ACT -->|Write Selected Format| PB
    ACT -->|Post Synthetic ⌘V| TGT
```

---

## 2. Subsystem 1: Clipboard Monitoring & Capture Engine

### 2.1 Pasteboard Polling Mechanism
macOS does not provide a kernel push notification or broadcast event when arbitrary applications write to `NSPasteboard.general`. Paste relies on polling the pasteboard's generational counter:
* **Core Class:** `PasteCore.PasteboardHistoryManager` (`_TtC9PasteCore24PasteboardHistoryManager`)
* **Timer Primitive:** `PasteCore.SelfInvalidatingTimer` (`_TtC9PasteCore21SelfInvalidatingTimer`) wrapping an `OS_dispatch_source_timer` on a dedicated background dispatch queue.
* **Polling Strategy:**
  1. The background timer inspects `NSPasteboard.general.changeCount`.
  2. If `changeCount == previousChangeCount`, the cycle terminates immediately with near-zero CPU overhead.
  3. When a delta is observed (`changeCount != previousChangeCount`), Paste logs:
     `"Pasteboard change detected, starting sync timer"`
  4. The capture pipeline activates `PasteCore.PasteboardItemComposer` and `PasteCore.PasteboardItemProcessor`.

### 2.2 Content Extraction & Multi-Type Ingestion
Paste extracts raw pasteboard records into a unified container `PasteCore.PasteboardItem`, which conforms to `NSSecureCoding`:
* **Text / Rich Text:** Ingests `NSPasteboard.PasteboardType.string`, `NSPasteboard.PasteboardType.rtf`, and `NSPasteboard.PasteboardType.html`.
* **Colors:** Detects `NSPasteboard.PasteboardType.color` or content strings conforming to 6-digit hex color representations (`#RRGGBB`), mapping them to `ItemType.color`.
* **Images:** Ingests `NSPasteboard.PasteboardType.tiff`, `NSPasteboard.PasteboardType.png`, generating downsampled previews for thumbnail caching.
* **Files:** Ingests `NSPasteboard.PasteboardType.fileURL`, tracking file system references (`file` vs `files`).
* **Source Attribution:** Simultaneously queries `NSWorkspace.shared.frontmostApplication` at the instant of change detection to capture:
  * Application display name
  * Bundle identifier (e.g. `com.apple.Safari`)
  * Application icon image bitmap (persisted in `ApplicationEntity.rawIcon`)
  * Dominant UI branding color (persisted in `ApplicationEntity.rawColor`)

### 2.3 Deduplication & Hashing
To prevent redundant database growth and duplicate consecutive history entries:
* `ItemEntity` maintains an explicit `checksum` attribute.
* The content bytes of the primary data payload are hashed using **SHA-256** (via `CryptoKit`).
* When a newly captured item produces a checksum identical to the most recent entry, insertion is skipped or the timestamp is updated in place.

### 2.4 Privacy, Security & Exclusion Architecture
Paste implements a comprehensive, multi-layered filtering system to protect sensitive data:
1. **System & Standard Privacy Pasteboard Types:**
   * `org.nspasteboard.ConcealedType`: Standard marker for confidential items (passwords, tokens). Completely ignored.
   * `org.nspasteboard.TransientType`: Ephemeral clipboard items that should not be remembered. Ignored.
   * `org.nspasteboard.AutoGeneratedType`: Machine-generated clipboard contents. Filtered.
   * `org.nspasteboard.source`: Checked to prevent capturing items that Paste itself wrote during paste simulation (`isAutoGeneratedTransaction`).
2. **Password Manager Hardcoded Protections:**
   * Dedicated bundle filters for password vaults:
     * `com.agilebits.onepassword-osx`
     * `com.agilebits.onepassword4`
     * `com.agilebits.onepassword7`
3. **User-Defined Exclusion Lists:**
   * `_ignoredBundleIdentifiers`: Stored in user defaults; bypasses capture for designated user applications.
   * `_ignoredPasteboardTypes`: Allows exclusion of specific UTIs/pasteboard types.
4. **Context-Aware Screensharing Privacy:**
   * `ScreensharingPrivacyManager` (`Paste.ScreensharingPrivacyManager.swift`):
   * Interfaces with macOS `ScreenCaptureKit`. When active screen-capture or window-sharing sessions are detected, capture or preview rendering can be temporarily paused or obscured to prevent credential leakage.
5. **On-Device Machine Learning Classifier:**
   * The binary includes an Apple FoundationModels heuristic classification prompt:
     `"Classify the kind of text a person copied to their clipboard. Answer with the single best category. Use secret for passwords, API keys, tokens and private keys. Use other when unsure."`
   * Text classified as confidential is assigned `ItemType.secret` and isolated or purged according to user privacy preferences.

---

## 3. Subsystem 2: Data Storage, Schema & Local MCP Server

### 3.1 Core Data Object Model (Model Version 11)
The application bundle embeds compiled Core Data models (`v5Paste.momd`). Inspection confirms active runtime schema **v11**:

```mermaid
erDiagram
    ApplicationEntity ||--o{ ItemEntity : "items"
    DeviceEntity ||--o{ ItemEntity : "items"
    ItemEntity ||--|| ItemDataEntity : "data"
    ListEntity ||--o{ ItemEntity : "items"
    ListEntity ||--|| ListMetadataEntity : "metadata"

    ApplicationEntity {
        string bundleIdentifier
        string name
        int rawColor
        data rawIcon
        date createdAt
        date updatedAt
    }

    DeviceEntity {
        string identifier
        string name
        string appVersion
        int rawType
        date createdAt
        date updatedAt
    }

    ItemEntity {
        string identifier PK
        string title
        string checksum
        int rawType
        int displayOrderInPinboard
        data rawPreview
        date timestamp
        date createdAt
        date updatedAt
    }

    ItemDataEntity {
        data rawPasteboardItems
    }

    ListEntity {
        string identifier PK
        string name
        int rawType
        data rawAttributes
        data rawShareRecord
        date createdAt
        date updatedAt
    }

    ListMetadataEntity {
        string identifier
        int index
        date createdAt
        date updatedAt
    }
```

#### Entity Details:
* **`ItemEntity`:** The primary metadata entity representing a clipboard item.
  * `rawType` maps directly to the `ItemType` enumeration:
    * `0: text`
    * `1: link`
    * `2: color`
    * `3: image`
    * `4: file / files`
    * `5: code`
    * `6: secret`
    * `7: unknown`
  * `rawPreview`: Compressed bitmap data for fast shelf rendering without inflating the main payload.
* **`ItemDataEntity`:** Separated 1-to-1 from `ItemEntity` to optimize Core Data faulting. The heavy payload (`rawPasteboardItems`) containing full RTF data, full-size images, or file buffers is only loaded when an item is selected or previewed.
* **`ListEntity`:** Represents user **Pinboards**.
  * `rawAttributes`: Encodes pinboard custom visual appearance (e.g., color dot: purple, red, yellow, orange, green, and custom title styling).
* **`ListMetadataEntity`:** Maintains `index` sequence for pinboard tabs across the UI.

### 3.2 Storage Optimization & Retention Policies
* **Storage Location:** `~/Library/Containers/com.wiheads.paste/Data/Library/Application Support/` (managed under App Sandbox).
* **Retention Management:** `PasteboardHistoryCapacity` and `HistoryCapacitySlider`:
  * Supports bounded storage quotas (e.g., 50, 100, 500 items, or time limits like 1 day, 1 week, 1 month, or Unlimited).
  * An automated background cleaner observes `NSPersistentHistoryTransaction` changes, executing batch deletes on `ItemEntity` records where `timestamp < expirationDate` and `list == nil` (pinned items in pinboards are permanently preserved).

### 3.3 Embedded Model Context Protocol (MCP) Server
Paste 7.0 ships with a built-in, local **Model Context Protocol (MCP)** server enabling AI agents to search and manipulate clipboard history and pinboards programmatically.

* **Server Stack:** Built on **Apple Swift-NIO** and **Hummingbird** (`PasteMCP.HummingbirdMCPBridge`).
* **Transport & Endpoints:**
  * Transport: Local HTTP server on loopback (`127.0.0.1`).
  * Endpoint: `/mcp`
  * Protocol: JSON-RPC 2.0 with session headers (`MCP-Session-Id`).
* **Authentication:**
  * OAuth 2.0 authorization server endpoint: `/.well-known/oauth-authorization-server`
  * Requires PKCE (`S256`) and Bearer token verification.
* **Tool Catalog Implemented by Paste:**

| Tool Identifier | Access Mode | Description |
|---|---|---|
| `SearchTool` | Read-only | Search clipboard history and pinboards with keywords and type filters. |
| `ReadItemTool` | Read-only | Retrieve full content, previews, and metadata for a specific item ID. |
| `CreateItemTool` | Mutating | Create new history item or pinned item; auto-detects type (text, color hex, URL). |
| `UpdateItemTool` | Mutating | Updates title or replaces content (re-triggering auto-detection). |
| `DeleteItemTool` | Destructive | Two-phase deletion (requires `confirm: true`) removing item from DB. |
| `ListPinboardsTool` | Read-only | Lists all configured user pinboards (IDs, names, item counts). |
| `CreatePinboardTool` | Mutating | Creates a new named pinboard. |
| `RenamePinboardTool` | Mutating | Modifies the title of an existing pinboard. |
| `DeletePinboardTool` | Destructive | Two-phase deletion of a pinboard container (leaves items in history). |
| `AddItemToPinboardTool` | Mutating | Pins a clipboard history item into a target pinboard. |
| `RemoveItemFromPinboardTool` | Mutating | Unpins an item while retaining it in clipboard history. |

---

## 4. Subsystem 3: Overlay UI & Hotkey Activation System

### 4.1 Global Hotkey Registration
* **Module:** `PasteShortcut` (`PasteShortcut.GlobalShortcutMonitor`, `PasteShortcut.HotKeyRegistrar`).
* **Mechanism:**
  * Uses the low-level **Carbon Event Manager** API (`RegisterEventHotKey`, `InstallEventHandler`).
  * Carbon hotkey events fire globally across all spaces and full-screen applications without requiring accessibility input monitoring permissions for simple shortcut triggers.
  * Internal structure `HotKey`:
    * `combination`: Packed integer representing virtual keycode + Carbon modifier mask (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    * `caller`: `@MainActor` dispatch block routing directly to `MainWindowController.showWindow:`.

### 4.2 Floating Shelf Window Architecture (`MainWindow`)
Paste’s bottom-anchored shelf utilizes a custom `NSWindow` / `NSPanel` implementation:

```
+----------------------------------------------------------------------------------------------------+
|  [Logo] [Search Field / Q]  [Clipboard Tab]  [● Brand]  [● Links]  [● Snippets]  [+]          [...] |
+----------------------------------------------------------------------------------------------------+
| +-----------------+  +-----------------+  +-----------------+  +-----------------+  +------------+ |
| | Header (App/Icon|  | Header (App/Icon|  | Header (Color)  |  | Header (App/Icon|  |            | |
| | Content Preview |  | Content Preview |  | Color Swatch    |  | Link Preview    |  |            | |
| | Character Count |  | Image Thumbnail |  | Hex Code        |  | Domain Name     |  |            | |
| +-----------------+  +-----------------+  +-----------------+  +-----------------+  +------------+ |
+----------------------------------------------------------------------------------------------------+
```

* **Window Subclass:** `_TtC5Paste10MainWindow` (subclass of `NSPanel` / `NSWindow`, conforming to `NSWindowDelegate`).
* **Window Configuration Flags:**
  * `styleMask`: Borderless (`.borderless`), Non-activating panel (`.nonactivatingPanel`).
  * `level`: Elevated floating window level (`.floating` / `.popUpMenu`).
  * `collectionBehavior`: `[.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]`. This allows the shelf to display over full-screen apps and across all macOS desktop spaces.
  * `canBecomeKeyWindow`: Returns `true` so the search field and keyboard arrow keys can receive input.
  * `canBecomeMainWindow`: Returns `false` to avoid stealing application-level focus from the user's active working app.
* **Auto-Dismissal & Screen Adaptation:**
  * `windowDidResignKey:` Intercepts window focus loss. When the user clicks anywhere outside the shelf or presses Escape, `performClose:` executes immediately.
  * `windowDidChangeScreen:` Listens for display configuration updates, re-anchoring the panel layout dynamically to the bottom frame of the active display.
* **Backdrop & Material:**
  * Integrates `NSVisualEffectView` with dark material blur (`behindWindow` blending mode).
  * Implements `MainWindow.ResizeHandle` for dynamic height adjustments.

### 4.3 Visual Presentation & Cell Polymorphism
* **Presentation Layer:** `ItemCollectionView` (`NSCollectionView` or SwiftUI equivalent wrapped in `NSHostingView`) managed by `ItemCollectionViewModel`.
* **Polymorphic Cell Hierarchy (`PasteCoreUI`):**
  * `TextItemCell` / `TextItemContentView`: Shows text body, syntax highlights if code, displays character and word counters in the footer.
  * `ColorItemCell` / `ColorItemContentView`: Displays a prominent solid color tile with the uppercase hex string (`#215B58`).
  * `LinkItemCell` / `LinkItemContentView`: Displays rich website metadata (OpenGraph previews, page title, destination hostname) resolved via `LinkPresentation.framework`.
  * `ImageItemCell` / `ImageItemContentView`: Aspect-fit image thumbnail with dimension overlays.
  * `FilesItemCell` / `FileItemContentView`: File system icon, file name, and file path.
  * `ItemCell.LockView`: In locked/paywall states, dynamically overlays a lock badge and Gaussian blur over the content layer without destroying underlying data representations.

### 4.4 Quick-Paste & Keystroke Simulation (`DirectPasteAction`)
When a user double-clicks an item or selects it and hits `Return`:
1. **Action Handler:** `_TtC5PasteP33_16CD034C0A0F4F2E25A6B5B5E128F7CB17DirectPasteAction` is invoked.
2. **Formatting Resolution:**
   * Checks `_isPasteAsPlainTextEnabled`.
   * If enabled, extracts solely `NSPasteboard.PasteboardType.string` from `ItemDataEntity`, stripping RTF and HTML styling.
3. **Clipboard Population:**
   * Writes the payload into `NSPasteboard.general` via `PasteboardWriter`.
   * Sets temporary change token metadata so Paste’s own capture monitor ignores the write event.
4. **Window Dismissal:**
   * Dismisses the `MainWindow` panel, returning active keyboard focus to the previously foregrounded application.
5. **Keystroke Synthesis (Direct Paste):**
   * If `_isDirectPasteEnabled` is true, calls `PasteSystemPermissions.AccessibilityService`.
   * Emits low-level CoreGraphics keyboard events:
     ```c
     CGEventRef keyDown = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)0x09, true); // 'v'
     CGEventSetFlags(keyDown, kCGEventFlagMaskCommand);
     CGEventPost(kCGHIDEventTap, keyDown);

     CGEventRef keyUp = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)0x09, false);
     CGEventSetFlags(keyUp, kCGEventFlagMaskCommand);
     CGEventPost(kCGHIDEventTap, keyUp);
     ```
   * *Note:* Keystroke synthesis requires macOS Accessibility permissions (`AXIsProcessTrusted`). If permissions are not granted, Paste falls back to copying the item to the clipboard and presenting an onboarding banner.

---

## 5. Verification, Evidence & Limitations

| Architectural Claim | Binary / Runtime Evidence | Verification Type |
|---|---|---|
| Universal 64-bit Mach-O | `lipo -info`, Mach-O header analysis (`arm64` + `x86_64`) | Static binary observation |
| Polling via Timer & `changeCount` | `_TtC9PasteCore21SelfInvalidatingTimer`, `changeCount` selectors in `PasteboardHistoryManager` | Decompiled symbols & strings |
| Privacy & Concealed Type Filtering | `org.nspasteboard.ConcealedType`, `TransientType`, `AutoGeneratedType`, `bannedTypes` ivar in `PasteboardItemComposer` | Demangled metadata & strings |
| Deduplication via SHA-256 | `setChecksum:`, `sha256` in `PasteCore`, `ItemEntity.checksum` attribute | Core Data model & symbol tables |
| Full Core Data Schema v11 | Extracted and parsed from `v5Paste.momd/v11.mom` binary plist | Model deserialization |
| Embedded MCP HTTP Server | `HummingbirdMCPBridge`, `/mcp`, JSON-RPC tools (`SearchTool`, `CreateItemTool`, etc.) | Decompiled class references |
| Global Hotkey via Carbon | `_TtC13PasteShortcut21GlobalShortcutMonitor`, `RegisterEventHotKey`, Carbon linkage | Framework linkage & ivar layouts |
| Non-activating Floating Panel | `_TtC5Paste10MainWindow`, `canBecomeMainWindow=false`, `canBecomeKeyWindow=true`, `NSPanel` | Decompiled methods & otool |
| Keystroke Simulation via CGEvent | `DirectPasteAction`, `AccessibilityService`, `kCGHIDEventTap` | Demangled metadata & otool |

### Limitations
1. **Source Code vs Decompiled Reconstruction:** Swift binaries heavily optimize away intermediate variable names and inline closures; all architectural descriptions represent faithful behavioral reconstructions based on verified symbols, protocols, and pseudocode.
2. **Entitlements & Sandbox Boundaries:** Live database inspection on macOS requires Full Disk Access due to system TCC restrictions protecting container sandbox folders; schema analysis was conducted directly on the shipped compiled model definitions.
