# FrameWinder

[![CI](https://github.com/ggfplanet/FrameWinder/actions/workflows/ci.yml/badge.svg)](https://github.com/ggfplanet/FrameWinder/actions/workflows/ci.yml)
![Platforms](https://img.shields.io/badge/platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange)
![License](https://img.shields.io/badge/license-MIT-green)

**FrameWinder** is a fast, native iOS app (SwiftUI), reusable Swift library (`FrameWinderCore`), and macOS CLI tool (`framewinder-cli`) for wireless communication with compatible **Fujifilm X-Series cameras** (developed and tested on a **Fujifilm X-T4, Firmware 02.12**). It serves as a lightweight, reliable open-source alternative for original JPEG transfers, Live-View control, and Bluetooth LE remote shooting. *(Note: The current iOS app UI copy is localized in German.)*

> **Independence & Trademark Disclaimer:**  
> **FrameWinder** is an independent, unofficial open-source project and is not affiliated with, endorsed by, or sponsored by FUJIFILM Corporation. *FUJIFILM*, *X-Series*, *X-T4*, *XApp*, *XF*, *XC*, *GF*, and film simulation names are trademarks or registered trademarks of FUJIFILM Corporation and are used solely to describe compatibility.

## Table of Contents

- [Key Features & Screenshots](#key-features--screenshots)
- [Tech Stack](#tech-stack)
- [Prerequisites](#prerequisites)
- [Getting Started (iOS App)](#getting-started-ios-app)
- [Camera Setup](#camera-setup)
- [Using FrameWinderCore as a Swift Package](#using-framewindercore-as-a-swift-package)
- [macOS CLI (`framewinder-cli`) & Testing](#macos-cli-framewinder-cli--testing)
- [Architecture & Project Structure](#architecture--project-structure)
- [Troubleshooting](#troubleshooting)
- [Contributing & Camera Compatibility](#contributing--camera-compatibility)
- [Credits & License](#credits--license)

---

## Key Features & Screenshots

<p align="center">
  <img src="docs/screenshots/tab-photos.png" width="31%" alt="Photos Tab – Wi-Fi Pairing & Transfer" />
  &nbsp;
  <img src="docs/screenshots/tab-liveview.png" width="31%" alt="Live-View Tab – Viewfinder & Exposure Control" />
  &nbsp;
  <img src="docs/screenshots/tab-bluetooth.png" width="31%" alt="Bluetooth Tab – Shutter Remote, Firmware Check & Geotagging" />
</p>

FrameWinder intentionally separates **low-power Bluetooth features** from **high-bandwidth Wi-Fi features** across three dedicated tabs:

| Tab | Transport | Capabilities |
| --- | --- | --- |
| **Photos** | **Wi-Fi (PTP/IP)** | SD card slot switching (Slot 1 / 2), full-screen pinch-to-zoom preview, filters by **capture date**, **import status** (*All / New / Imported*), and **camera star ratings** (XApp filter), plus lossless original JPEG import (e.g., 6240 × 4160 with EXIF) straight into Apple Photos |
| **Live-View** | **Wi-Fi (PTP/IP)** | Real-time MJPEG viewfinder stream, still capture, movie recording (start/stop), live telemetry (aperture, shutter speed, ISO, EV, remaining shots), step-by-step exposure control, and ISO & film simulation pickers |
| **Bluetooth** | **BLE only (no Wi-Fi)** | Instant-ready remote shutter (single shot, autofocus, Bulb with live timer), intervalometer / time-lapse, automatic & manual GPS geotagging (coordinates & altitude in EXIF), automatic clock sync, and camera/lens info including a live firmware check against official Fujifilm updates |

### Automatic Bluetooth ↔ Wi-Fi Handoff

Because Fujifilm bodies only permit one active wireless session at a time (either Bluetooth **or** camera Wi-Fi), FrameWinder coordinates transitions automatically:
- **Bluetooth → Wi-Fi:** If the `Bluetooth` tab is connected, tapping *Wake Wi-Fi via BLE* triggers the camera's hotspot over the existing BLE session and cleanly disconnects Bluetooth afterward.
- **Wi-Fi → Bluetooth:** Switching to Bluetooth cleanly exits Live-View, sends a proper PTP/IP `CloseSession`, and reconnects over BLE after the camera restores Bluetooth advertising.
- **Photos ↔ Live-View:** Both tabs share a single open `CameraWiFiClient` session so the camera keeps its Wi-Fi hotspot alive while switching views.

---

## Tech Stack

- **Language & UI:** Swift 5.9+, SwiftUI, `@Observable` (iOS 17+ / macOS 14+)
- **Apple Frameworks:** `CoreBluetooth`, `CoreLocation`, `Photos` (PhotoKit), `Foundation` (`URLSession`)
- **Networking & C Bridge:** BSD sockets (`IP_BOUND_IF` interface binding for reliable camera hotspot routing), custom C bridge (`CFrameWinderBridge`) wrapping a trimmed subset of `libfuji` and `libpict`
- **Tooling & CI:** Swift Package Manager, XcodeGen (`ios/project.yml`), GitHub Actions (`macos-latest`)

---

## Prerequisites

- **Mac** with Xcode 16+ (plus optional [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you modify `ios/project.yml`)
- **iPhone** running iOS 17 or later
- **Fujifilm camera** with Bluetooth LE & Wi-Fi (tested on **Fujifilm X-T4, FW 02.12**; expected to work broadly with other X-Trans IV/V cameras supporting the wireless PTP/IP protocol)

---

## Getting Started (iOS App)

### 1. Clone the Repository and Open Xcode

```bash
git clone https://github.com/ggfplanet/FrameWinder.git
cd FrameWinder
open ios/FrameWinder.xcodeproj
```

### 2. Configure Code Signing in Xcode

1. In Xcode's project navigator, select **FrameWinder** → Target **FrameWinder** → **Signing & Capabilities**.
2. Choose your Apple account under **Team** (a free personal Apple ID works).
3. Set a unique **Bundle Identifier** (for example, `com.yourname.framewinder.app`).
4. Connect your iPhone, select it as the run destination, and press **Cmd + R**.
5. On first launch on your iPhone, trust your developer profile under **Settings → General → VPN & Device Management**.

### 3. Optional: 1-Click Wireless Refresh Script (Every 7 Days on Free Apple Accounts)

Free Apple developer accounts expire sideloaded apps after 7 days. To rebuild, re-sign, and launch Wirelessly in one command, copy the local deployment template:

```bash
cp .deploy.local.example .deploy.local
```

Edit `.deploy.local` with your personal values (find your iPhone UDID with `xcrun devicectl list devices`):

| Variable | Description | Example |
| --- | --- | --- |
| `DEVELOPMENT_TEAM` | Apple Development Team ID from Xcode Signing | `A1B2C3D4E5` |
| `BUNDLE_ID` | Your unique iOS Bundle Identifier | `com.yourname.framewinder.app` |
| `DEVICE_ID` | Target iPhone UDID (`xcrun devicectl list devices`) | `00008110-...` |

Then run the refresh script from Finder or Terminal whenever you need to re-sign:

```bash
./refresh-iphone.command
```

> **Security Note:** `.deploy.local` is intentionally listed in `.gitignore` (just like a `.env` file) so your personal Team ID, Bundle ID, and device UDID remain private on your machine and are never committed to Git.

---

## Camera Setup

1. **One-time BLE pairing:**  
   On the camera, open **Setup → Connection Setting → Bluetooth/Smartphone Setting → Pairing Registration**, then tap **Koppeln** (*Pair*) in the **Photos** tab. Exit the pairing menu back to normal shooting view once paired.
2. **Instant Bluetooth remote (no Wi-Fi needed):**  
   Power on the camera → open the **Bluetooth** tab → tap **Per Bluetooth verbinden**.
3. **Photo transfer & Live-View (Wi-Fi):**  
   Power on the camera → tap **WLAN per BLE wecken** → join the camera's Wi-Fi hotspot (`FUJIFILM-...`) in iOS Settings → tap **Mit Kamera verbinden**.

> **Live-View Exposure & Movie Recording Note:** Aperture, shutter speed, and ISO can only be adjusted over Wi-Fi when the physical camera dials are set to automatic/app control (`A` / `T` / `C`). For movie recording on dual-mode bodies like the X-T4, the physical `STILL / MOVIE` switch must be set to `MOVIE`.

---

## Using `FrameWinderCore` as a Swift Package

You can reuse the networking and BLE library in your own iOS 17+ or macOS 14+ Swift projects by adding the repository in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ggfplanet/FrameWinder.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "FrameWinderCore", package: "FrameWinder")
        ]
    )
]
```

---

## macOS CLI (`framewinder-cli`) & Testing

The Swift package includes a macOS diagnostic CLI (`framewinder-cli`) and automated unit tests (`FrameWinderCoreTests`).

### Running Tests

```bash
# Run unit tests (mocked TCP handshake, models, firmware parser)
swift test

# Optional: run the live firmware check against fujifilm-x.com
FW_LIVE_FIRMWARE_TEST=1 swift test
```

### CLI Commands

| Command | Key Options | Purpose |
| --- | --- | --- |
| `ble-scan` | `--timeout 8`, `--all` | Scan for Fujifilm BLE advertisements and pairing tokens |
| `ble-wifi` | `--name X-T4`, `--token HEX`, `--no-trigger` | Pair/authenticate via BLE, read Wi-Fi credentials, and wake hotspot |
| `probe` | `--host 192.168.0.1`, `--mode auto\|xapp\|wireless`, `--interface en0` | Test Wi-Fi PTP/IP handshake, protocol version, and SD slots |
| `list` | `--limit 20`, `--offset 0`, `--card 1\|2` | List files on the active SD card with handles and dimensions |
| `download` | `--count 1 \| --handle H`, `--thumb`, `--compress`, `--out ./downloads` | Download thumbnails or full-res JPEGs and measure MB/s |
| `test-run` | `--limit 10`, `--count 2`, `--mode xapp\|auto` | Run probe + list + download in one open session |

```bash
swift run framewinder-cli ble-scan
swift run framewinder-cli ble-wifi
swift run framewinder-cli probe --mode auto --verbose
swift run framewinder-cli list --limit 15
swift run framewinder-cli download --count 2 --thumb --out ./downloads
```

---

## Architecture & Project Structure

### Layered Architecture

```text
SwiftUI Views (Photos / Live-View / Bluetooth)
   ↓
@Observable Stores (CameraSessionStore, WiFiLiveViewStore, BLERemoteStore)
   ↓
FrameWinderCore (CameraWiFiClient, CameraBLESession, CameraBLEManager, CameraFirmwareChecker)
   ↓
CFrameWinderBridge (PTP/IP sessions, port 55742 MJPEG stream, IP_BOUND_IF, star filters)
   ↓
vendor/libfuji (Trimmed CLibFuji + CLibPict protocol primitives)
```

### Directory Layout

```text
.
├── Package.swift                 # Swift Package (macOS 14+ & iOS 17+)
├── Sources/
│   ├── CFrameWinderBridge/       # C bridge (PTP/IP, Live-View stream, socket binding, filters)
│   ├── FrameWinderCore/          # Reusable Swift library (Wi-Fi PTP/IP + CoreBluetooth BLE)
│   └── framewinder-cli/          # macOS diagnostic CLI tool
├── Tests/
│   └── FrameWinderCoreTests/     # Unit tests for FrameWinderCore & CFrameWinderBridge
├── ios/
│   ├── project.yml               # XcodeGen project spec (contains no personal IDs)
│   ├── FrameWinder.xcodeproj/    # Generated Xcode project
│   └── FrameWinder/              # Native SwiftUI iOS app (Models, Services, Views)
├── docs/screenshots/             # Simulator screenshots used in documentation
├── vendor/libfuji/               # Trimmed open-source protocol subset (libfuji + libpict)
├── .github/                      # CI workflow & GitHub issue templates
├── refresh-iphone.command        # Optional local re-sign & deploy script (reads .deploy.local)
├── .deploy.local.example         # Template for local signing configuration
├── LICENSE                       # MIT License
└── THIRD_PARTY_LICENSES.md       # Third-party attribution & license details
```

---

## Troubleshooting

- **"Untrusted Developer" on iPhone after install:** Open **Settings → General → VPN & Device Management** on your iPhone and trust your Apple ID certificate. If 7 days have passed on a free Apple account, re-run `./refresh-iphone.command` or build again from Xcode.
- **BLE pairing times out:** Make sure the camera is inside **Pairing Registration** for first-time pairing, and close any previously paired target entry on the camera if slots are full.
- **Wi-Fi connection fails while connected to camera hotspot:** Disable VPNs on the iPhone if active. FrameWinder automatically binds sockets via `IP_BOUND_IF` when needed so iOS does not route `192.168.0.1` over cellular data.
- **Bluetooth tab shows "Wi-Fi active" warning:** Fujifilm cameras disable BLE while Wi-Fi is running. Use the button in the Bluetooth tab to cleanly tear down Wi-Fi and switch back to BLE.
- **Live-View exposure controls don't respond:** Verify your camera's physical aperture, shutter speed, and ISO dials are set to `A` / `T` / `C`.

---

## Contributing & Camera Compatibility

Reports for additional Fujifilm X and GFX bodies are very welcome!
- Tested a camera model? Submit a report via the **Camera Compatibility** issue template (`.github/ISSUE_TEMPLATE/camera_compatibility.yml`).
- Found a bug or protocol quirk? Open an issue using the **Bug Report** template (`.github/ISSUE_TEMPLATE/bug_report.yml`) and include connection logs if possible.

---

## Credits & License

The wireless camera protocol (PTP/IP over TCP ports `55740–55742` and the Bluetooth LE GATT services) builds upon the open reverse-engineering work of:
- **[petabyt/libfuji](https://github.com/petabyt/libfuji)** (MIT License)
- **[petabyt/camlib (`libpict`)](https://github.com/petabyt/camlib)** (Apache-2.0 License)

`CFrameWinderBridge`, the native `CoreBluetooth` stack (`CameraBLEManager`, `CameraBLESession`), the Swift API (`FrameWinderCore`), the Live-View pipeline, the firmware update checker, and the `FrameWinder` SwiftUI iOS app were written specifically for this project.

Released under the [MIT License](LICENSE). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full third-party license details.

---

Developed with AI assistance using Antigravity · Provided without warranty.
