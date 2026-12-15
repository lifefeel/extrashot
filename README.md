<div align="right">

[![한국어](https://img.shields.io/badge/lang-한국어-red?style=flat-square)](README_ko.md)

</div>

<div align="center">

# SteamPack

<img src="capture.jpg" width="600" alt="SteamPack Screenshot"/>

**Keep your Mac awake with a single click.**

[![MIT License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Build](https://img.shields.io/badge/build-swiftc-lightgrey?style=for-the-badge)](scripts/build.sh)

*Toggle · Store · Forget — sleep control from the menu bar.*

[Getting Started](#-getting-started) · [How It Works](#-how-it-works) · [Usage](#-usage) · [Build](#-build-from-source) · [Architecture](#-architecture)

</div>

---

## What is this?

SteamPack is a **lightweight macOS menu bar utility** that toggles your Mac's sleep mode with a single click. It runs `pmset -a disablesleep` under the hood — no more typing long terminal commands.

> **Why "SteamPack"?** — Like a steam-powered jetpack that keeps you flying, SteamPack keeps your Mac running without ever touching down to sleep.

---

## ✨ Features

- **One-click toggle** — Enable or disable sleep from the menu bar
- **Scheduled sleep** — Keep Mac awake for 10m / 30m / 1h / 2h / 4h, then auto-sleep
- **Live countdown** — Remaining time displayed in the menu bar
- **Start at Login** — Optional auto-start when you log in
- **Secure password storage** — sudo password stored in macOS Keychain
- **Power Adapter** — Disable sleep automatically when the adapter is connected, and re-enable it when unplugged
- **Battery Guard** — Re-enables sleep when the battery runs low or the Mac overheats
- **Never stuck awake** — Sleep is re-enabled on quit and at every boot, even after a crash or power loss
- **Zero footprint** — No dock icon, no window, just a menu bar icon
- **Universal Binary** — Runs natively on Apple Silicon and Intel
- **No dependencies** — Pure AppKit, no third-party libraries

---

## 🚀 Getting Started

### Download DMG

1. Download `SteamPack.dmg` from [Releases](../../releases)
2. Open the DMG → drag **SteamPack** to **Applications**
3. Launch SteamPack

### Build from Source

```bash
git clone https://github.com/tykimos/steampack.git
cd steampack
bash scripts/build.sh
open build/SteamPack.app
```

> **Requires:** Xcode Command Line Tools (`xcode-select --install`)

To regenerate the app icon after editing `resources/AppIcon.svg` or `resources/AppIcon-small.svg`, run `scripts/make-icon.sh`.

---

## 👁 Usage

| Step | Action |
|------|--------|
| **Launch** | Eye icon appears in the menu bar |
| **First run** | Enter sudo password (stored in Keychain) |
| **Toggle** | Click icon → **Disable Sleep** / **Enable Sleep** |
| **Change password** | Click icon → **Change Password** |
| **Quit** | Click icon → **Quit** (`⌘Q`) |

### Menu Bar Icons

| Icon | State | Meaning |
|------|-------|---------|
| `eye.half.closed.fill` | Normal | Sleep **enabled** — Mac can sleep |
| `eye.fill` | Active | Sleep **disabled** — Mac stays awake |
| `hourglass.badge.eye` + countdown | Timer | Sleep disabled for set duration — countdown shown as `MM:SS` |

<img src="timer.jpg" width="600" alt="Scheduled Sleep Timer"/>

---

## ⚙️ How It Works

SteamPack executes `sudo pmset -a disablesleep 1` (disable) or `0` (enable) using the password stored in your macOS Keychain.

```mermaid
flowchart TB
    subgraph MenuBar["macOS Menu Bar"]
        ICON["👁 SteamPack Icon"]
    end

    subgraph Menu["Drop-down Menu"]
        STATUS["Sleep Enabled / Disabled"]
        TOGGLE["Disable Sleep ⌘T"]
        SCHEDULE["Scheduled Sleep ▸"]
        ADAPTER["Power Adapter ▸"]
        GUARD["Battery Guard ▸"]
        CHANGEPW["Change Password"]
        QUIT["Quit ⌘Q"]
    end

    subgraph Security["Security Layer"]
        KEYCHAIN["🔑 macOS Keychain\n(sudo password)"]
    end

    subgraph System["macOS System"]
        PMSET["sudo pmset -a disablesleep 1/0"]
    end

    ICON -->|Click| Menu
    TOGGLE --> KEYCHAIN
    KEYCHAIN -->|"stdin pipe"| PMSET
    PMSET -->|"State changed"| STATUS

    style MenuBar fill:#e8f4fd,stroke:#2196F3,color:#1565C0
    style Menu fill:#fff3e0,stroke:#FF9800,color:#E65100
    style Security fill:#e8f5e9,stroke:#4CAF50,color:#2E7D32
    style System fill:#fce4ec,stroke:#E91E63,color:#880E4F
```

### Power Adapter

Two options, both off by default:

- **Disable Sleep When Plugged In** — disables sleep when the power adapter is connected, and when SteamPack starts while already on the adapter. It only acts at the moment of connecting: if you enable sleep yourself while plugged in, or a Scheduled Sleep timer ends, it stays enabled until the next time you connect. It waits about 3 seconds for the connection to settle, uses the saved password without asking, and does nothing while the Mac is overheating.
- **Enable Sleep When Unplugged** — re-enables sleep when the adapter is disconnected (formerly *Only While Plugged In*).

With both on, sleep follows the adapter: it is turned off each time you plug in and back on each time you unplug. The status line shows *Sleep Disabled · Power Adapter* when the adapter disabled it. These options are greyed out on Macs without a battery.

### Battery Guard

While sleep is disabled, SteamPack re-enables it when:

- **The battery is low** — on battery power at or below the level set under **Battery Guard** (Off / 10% / 20% / 30% or lower, default 20%). Not used while on the power adapter.
- **The adapter is unplugged** — only if **Power Adapter → Enable Sleep When Unplugged** is checked (off by default).
- **The Mac overheats** — when macOS reports a serious thermal state. Always on.

If the lid is closed, SteamPack also puts the Mac to sleep right away. If one of these already applies, **Disable Sleep** explains why instead of disabling sleep.

### Sleep is always restored

`disablesleep` is saved by macOS and survives quitting and restarting. So that a Mac never stays awake by accident, SteamPack:

- **Re-enables sleep when you quit.** If that fails, it asks before quitting.
- **Installs a boot-time reset** at `/Library/LaunchDaemons/com.steampack.reset-sleep.plist`, which runs `pmset -a disablesleep 0` at every startup. It covers crashes and power loss, even when SteamPack is not running. macOS may show a "Background Items Added" notice when it is installed.
- **Warns at launch** if sleep was left disabled, and offers to re-enable it.

To remove the boot-time reset after deleting the app:

```bash
sudo rm /Library/LaunchDaemons/com.steampack.reset-sleep.plist
```

---

## 🏗 Architecture

```
steampack/
├── src/
│   ├── AppMain.swift          # Entry point, NSStatusItem menu bar
│   ├── SleepToggle.swift      # pmset execution & state detection
│   ├── BootReset.swift        # LaunchDaemon that re-enables sleep at boot
│   ├── PowerGuard.swift       # Battery, adapter and temperature guard
│   ├── KeychainHelper.swift   # Keychain Services wrapper
│   └── PasswordPrompt.swift   # Secure password input dialog
├── resources/
│   ├── AppIcon.svg            # App icon source (64 px and up)
│   ├── AppIcon-small.svg      # App icon source for 16 and 32 px
│   └── AppIcon.icns           # Generated by scripts/make-icon.sh
├── scripts/
│   ├── build.sh               # Build automation (swiftc)
│   ├── make-icon.sh           # Builds AppIcon.icns from the SVGs
│   ├── icon-mask.swift        # Cuts out the icon plate (used by make-icon.sh)
│   └── create-dmg.sh          # DMG packaging (hdiutil)
├── AppInfo.plist              # App bundle configuration
├── capture.jpg                # Screenshot
├── README.md                  # English
└── README_ko.md               # 한국어
```

---

## 🔒 Security

- Passwords stored exclusively in **macOS Keychain** (`com.steampack.sudo`)
- Password passed to sudo via **stdin pipe** — not visible in process list
- Authentication failure triggers password re-entry
- Ad-hoc code signed

---

## 📄 License

MIT License — see [LICENSE](LICENSE) for details.

<div align="center">

*Built with ❤️ and [Claude Code](https://claude.ai/code)*

</div>
