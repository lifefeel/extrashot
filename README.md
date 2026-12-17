<div align="right">

[![한국어](https://img.shields.io/badge/lang-한국어-red?style=flat-square)](README_ko.md)

</div>

<div align="center">

# ExtraShot

<img src="docs/images/app-icon.png" width="160" alt="ExtraShot app icon"/>

**Keep your Mac awake with a single click.**

[![MIT License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Build](https://img.shields.io/badge/build-swiftc-lightgrey?style=for-the-badge)](scripts/build.sh)

*Toggle · Store · Forget — sleep control from the menu bar.*

[Getting Started](#-getting-started) · [How It Works](#-how-it-works) · [Usage](#-usage) · [Build](#build-from-source) · [Architecture](#-architecture)

<img src="docs/images/screenshot-menu.png" width="420" alt="ExtraShot menu"/>

</div>

---

## What is this?

ExtraShot is a **lightweight macOS menu bar utility** that keeps your Mac awake with a single click, at two levels:

- **Keep Awake** — no idle sleep while the lid is open, like `caffeinate -di`. No password needed, and macOS releases it automatically when the app quits.
- **Keep Awake With Lid Closed** — no sleep at all, even with the lid closed. Runs `sudo pmset -a disablesleep 1` under the hood — no more typing long terminal commands.

> **Why "ExtraShot"?** — When you need to stay up a little longer, you order an extra shot of espresso. ExtraShot does the same for your Mac: one click, and it stays up and running instead of drifting off to sleep. The more steam on the cup, the more awake your Mac.

---

## ✨ Features

- **One-click toggle** — Keep Awake from the menu bar
- **Two levels** — Keep Awake (lid open, no password) or Keep Awake With Lid Closed (sudo)
- **Keep Awake For** — Stay awake for 10m / 30m / 1h / 2h / 4h, then sleep normally again
- **Live countdown** — Remaining time displayed in the menu bar
- **Start at Login** — Optional auto-start when you log in
- **Secure password storage** — sudo password stored in macOS Keychain
- **Power Adapter** — Keep the Mac awake automatically when the adapter is connected, and (optionally) stop keeping it awake with the lid closed when unplugged
- **Battery Guard** — Lets the Mac sleep again when the battery runs low or the Mac overheats
- **Sleep recovery** — ExtraShot attempts to restore sleep on quit and installs a boot reset when enabling lid-closed mode
- **Quick controls** — Press ⌃⌥⌘E or reopen ExtraShot from Spotlight when the menu bar is crowded. No Dock icon.
- **Universal Binary** — Runs natively on Apple Silicon and Intel
- **No dependencies** — Pure AppKit, no third-party libraries

---

## 🚀 Getting Started

### Homebrew

Install from the [lifefeel Homebrew tap](https://github.com/lifefeel/homebrew-tap) starting with v1.10.0. If you already installed the DMG, quit ExtraShot and move the existing app out of Applications before switching.

```bash
brew install --cask lifefeel/tap/extrashot
```

Quit ExtraShot before updating. Run `brew update` followed by `brew upgrade --cask lifefeel/tap/extrashot`. Before uninstalling, follow [Recovery & Privacy](#recovery--privacy), quit the app, then run `brew uninstall --cask lifefeel/tap/extrashot`. The first-launch warning below also applies to Homebrew.

### Download DMG

1. Download `ExtraShot.dmg` from [Releases](../../releases)
2. Open the DMG → drag **ExtraShot** to **Applications**
3. Launch ExtraShot

> **If macOS blocks it the first time:** ExtraShot is not notarized by Apple, so the first launch may show a "cannot be opened" warning. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the ExtraShot message (it appears after the first blocked launch, and macOS may ask for your password). Or run `xattr -dr com.apple.quarantine /Applications/ExtraShot.app` in Terminal.

### Build from Source

```bash
git clone https://github.com/lifefeel/extrashot.git
cd extrashot
bash scripts/build.sh
open build/ExtraShot.app
```

> **Requires:** Xcode Command Line Tools (`xcode-select --install`)

Run `bash scripts/test.sh` to test power transitions and `pmset` parsing without changing system settings.

In a logged-in macOS session, run `bash scripts/test-panel.sh` to check control panel actions and state updates.

Run `bash scripts/test-display.sh` to briefly hold process-scoped power assertions and check their release across mode changes.

`build.sh` signs with the `ExtraShot Local Signing` certificate from your login Keychain if it is there, and ad-hoc otherwise. With the certificate, every build has the same designated requirement, so macOS sees each build as the same app. It does not stop the Keychain prompt after a rebuild: without an Apple-issued certificate, the Keychain still tells builds apart. To create one (once):

```bash
cat > cert.cnf <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ExtraShot Local Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -config cert.cnf
security import key.pem -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
security import cert.pem -k ~/Library/Keychains/login.keychain-db
rm -P key.pem cert.pem cert.cnf
```

Keychain Access lists it as not trusted; that does not matter for signing. Back up its private key (export it from Keychain Access as a .p12), so later releases are signed with the same certificate.

To regenerate the app icon after editing `resources/AppIcon.svg` or `resources/AppIcon-small.svg`, run `scripts/make-icon.sh`.

---

## ☕ Usage

| Step | Action |
|------|--------|
| **Launch** | Cup icon appears in the menu bar |
| **Keep Awake** | Click the icon → **Keep Awake** (`⌘K`) — no password needed |
| **Lid closed** | Menu → **Keep Awake With Lid Closed** — asks for the sudo password the first time (stored in Keychain) |
| **Change password** | Menu → **Change Password** |
| **Quit** | Menu → **Quit** (`⌘Q`) |

In the menu, **Keep Awake** (`⌘K`) and **Keep Awake With Lid Closed** (`⌘T`) work like radio buttons: choosing one switches to it, choosing the checked one turns it off. While either is on, **Turn Off** appears above them. **Keep Awake For** keeps the current level (Keep Awake if nothing is on) for a set time.

A `?` in the menu bar and **Sleep Status Unknown** mean ExtraShot could not read the sleep setting. Reopen the menu to retry. New sessions and timers are blocked until the setting is known. If lid-closed mode was last confirmed active, **Turn Off** can still attempt to restore sleep.

### Open controls without the menu bar

While ExtraShot is running, press **Control + Option + Command + E** from any app. Alternatively, press **⌘ Space**, search for **ExtraShot** and press Return. Opening the app again from Finder works too. The first launch starts the menu bar app quietly. Reopening it shows the same controls without changing your sleep settings.

Press **Esc** or switch to another app to dismiss the panel. If the shortcut is already taken, reopen ExtraShot via Spotlight or Finder.

With the lid open, both modes prevent idle display sleep. Locking your Mac with Touch ID can still turn off the screen without ending the awake session.

In **Keep Awake With Lid Closed**, the Mac keeps running. With the lid closed and no external monitor, ExtraShot attaches a temporary virtual display so macOS can deactivate the built-in panel and keep a desktop available for screen sharing. Opening the lid, connecting an external monitor or ending the mode releases the virtual display. Windows may move and the screen sharing resolution may change during the transition.

If macOS leaves the built-in display active, ExtraShot checks for another active screen before disabling the built-in panel. It re-enables a panel it disabled when you reopen the lid or end the mode. This feature uses the private macOS APIs `CGVirtualDisplay` and `CGSConfigureDisplayEnabled`, so behavior can vary by OS version.

If the built-in panel still remains active, ExtraShot uses `DisplayServices` to lower only its brightness to zero, restoring it on reopen or mode exit. This fallback does not guarantee panel power-off. ExtraShot does not directly change external brightness or resolution.

### Menu Bar Icons

The icon is the app icon's cup: the more steam, the more awake.

| Icon | State | Meaning |
|------|-------|---------|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-off-dark.png"><img src="docs/images/menubar-off-light.png" height="20" alt="Empty cup"></picture> | Off | Mac sleeps as usual |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-awake-dark.png"><img src="docs/images/menubar-awake-light.png" height="20" alt="One wisp of steam"></picture> | Keep Awake | Awake while the lid is open |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-lid-closed-dark.png"><img src="docs/images/menubar-lid-closed-light.png" height="20" alt="Three wisps of steam"></picture> | Lid Closed | Awake even with the lid closed |
| + countdown | Timer | Remaining time of **Keep Awake For**, shown as `MM:SS` |

<img src="docs/images/screenshot-timer.png" width="560" alt="Keep Awake For submenu"/>

---

## 🔧 How It Works

**Keep Awake** holds `PreventUserIdleDisplaySleep` and `PreventUserIdleSystemSleep` power assertions (the same ones `caffeinate -di` uses). **Keep Awake With Lid Closed** keeps the display assertion while the lid is open or an external or virtual display is connected and executes `sudo pmset -a disablesleep 1` (and `0` to undo) using the password stored in your macOS Keychain.

```mermaid
flowchart TB
    subgraph MenuBar["macOS Menu Bar"]
        ICON["☕ ExtraShot Icon"]
    end

    subgraph Menu["Drop-down Menu"]
        STATUS["Sleep Enabled / Awake / Awake · Lid Closed"]
        TURNOFF["Turn Off (while awake)"]
        AWAKE["Keep Awake ⌘K"]
        TOGGLE["Keep Awake With Lid Closed ⌘T"]
        SCHEDULE["Keep Awake For ▸"]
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
        ASSERT["Power assertions\n(PreventUserIdleDisplaySleep,\nPreventUserIdleSystemSleep)"]
    end

    ICON -->|Click| Menu
    AWAKE --> ASSERT
    TURNOFF -->|release| ASSERT
    TURNOFF -->|"re-enable sleep"| KEYCHAIN
    TOGGLE -->|display only| ASSERT
    TOGGLE --> KEYCHAIN
    KEYCHAIN -->|"stdin pipe"| PMSET
    PMSET -->|"State changed"| STATUS

    style MenuBar fill:#e8f4fd,stroke:#2196F3,color:#1565C0
    style Menu fill:#fff3e0,stroke:#FF9800,color:#E65100
    style Security fill:#e8f5e9,stroke:#4CAF50,color:#2E7D32
    style System fill:#fce4ec,stroke:#E91E63,color:#880E4F
```

### Power Adapter

- **When Plugged In** — *Do Nothing* (default), *Keep Awake* or *Keep Awake With Lid Closed*. Turns that level on when the power adapter is connected, and when ExtraShot starts while already on the adapter. It only raises the level, and only at the moment of connecting. If you turn ExtraShot off yourself while plugged in (**Turn Off**, choosing the checked level, or a **Keep Awake For** timer ending), connecting the adapter turns nothing on until you turn a level on from the menu again or choose a **When Plugged In** option; the submenu then reads *When Plugged In (Paused)*. This is remembered across launches, so **Start at Login** does not turn it back on. Turning it off on battery, or Battery Guard turning it off, does not pause it. It waits about 3 seconds for the connection to settle, never asks for the password (Keep Awake With Lid Closed uses the saved one), and does nothing while the Mac is overheating. If a **Keep Awake For** timer is running, the adapter takes over and cancels it.
- **Enable Sleep When Unplugged** — when the adapter is disconnected, Keep Awake With Lid Closed steps down to Keep Awake, so the Mac sleeps when you close the lid, as in a bag. Keep Awake stays on. While on battery, Keep Awake With Lid Closed cannot be turned on. A lid-closed setting ExtraShot did not turn on (left by a crash or another tool) is turned off instead (off by default).

With both set, the Mac follows the adapter: awake (with the lid closed, if chosen) each time you plug in, and sleeping when you close the lid after you unplug. The status line shows *· Power Adapter* when the adapter turned it on. These options are greyed out on Macs without a battery.

### Battery Guard

While either level is on, ExtraShot turns it off when:

- **The battery is low** — on battery power at or below the level set under **Battery Guard** (Off / 10% / 20% / 30% or lower, default 20%). Not used while on the power adapter.
- **The Mac overheats** — when macOS reports a serious thermal state. Always on.

It also steps Keep Awake With Lid Closed down to Keep Awake when **the adapter is unplugged**, only if **Power Adapter → Enable Sleep When Unplugged** is checked (off by default).

If the lid is closed (at the Lid Closed level), ExtraShot also puts the Mac to sleep right away. If one of these already applies, or the adapter is unplugged and you choose Keep Awake With Lid Closed, ExtraShot explains why instead of turning it on.

### Sleep recovery

`disablesleep` is saved by macOS and survives quitting and restarting. So that a Mac never stays awake by accident, ExtraShot:

- **Re-enables sleep when you quit.** If that fails, it asks before quitting.
- **Installs a boot-time reset** at `/Library/LaunchDaemons/com.lifefeel.extrashot.reset-sleep.plist`, which runs `pmset -a disablesleep 0` at every startup. It covers crashes and power loss, even when ExtraShot is not running. macOS may show a "Background Items Added" notice when it is installed.
- **Warns at launch** if sleep was left disabled, and offers to re-enable it.

### Recovery & Privacy

Before uninstalling, open **Recovery & Privacy** and use these actions in order. Each asks for confirmation.

1. **Restore System Sleep** stops Keep Awake and its timer. If sleep is disabled or its status is unknown, it uses sudo to allow sleep system-wide, including settings left by other tools. It does not force immediate sleep.
2. **Remove Boot Reset Service** removes ExtraShot’s startup file for all users. The next boot will skip this reset. Enabling lid-closed mode again reinstalls it. If ExtraShot cannot verify the service, it will not enable lid-closed mode.
3. **Forget Saved Password** deletes ExtraShot’s login Keychain entry. Your Mac account password stays unchanged.

The last two actions require a fresh check confirming sleep is enabled. Both switch **When Plugged In** from lid-closed mode to **Do Nothing** if needed. Other adapter choices stay unchanged. Recovery uses the saved password when needed or asks for a one-time password without saving it. **Change Password** and setting up lid-closed mode save the password in Keychain.

If you already deleted the app, remove the boot-time reset manually:

```bash
sudo rm /Library/LaunchDaemons/com.lifefeel.extrashot.reset-sleep.plist
```

---

### Release builds

macOS CI runs tests on pull requests and pushes to main, checks both architectures and verifies packaging. Publish the signed DMG first. Then update the version and SHA-256 of that exact release asset in `Casks/extrashot.rb` in [lifefeel/homebrew-tap](https://github.com/lifefeel/homebrew-tap). The tap’s CI tests installation and removal.

## 🏗 Architecture

```
extrashot/
├── src/
│   ├── AwakePolicy.swift      # Sleep status parsing and level transitions
│   ├── ControlPanel.swift     # Control panel and global shortcut
│   ├── AppMain.swift          # Entry point, NSStatusItem menu bar
│   ├── SleepToggle.swift      # pmset execution & state detection
│   ├── BootReset.swift        # LaunchDaemon that re-enables sleep at boot
│   ├── PowerGuard.swift       # Battery, adapter and temperature guard
│   ├── LidDisplay.swift       # Lid and display policy
│   ├── VirtualDisplay.m       # Temporary virtual display
│   ├── KeepAwake.swift        # Keep Awake power assertion
│   ├── MenuBarIcon.swift      # Menu bar cup icons
│   ├── KeychainHelper.swift   # Keychain Services wrapper
│   └── PasswordPrompt.swift   # Secure password input dialog
├── resources/
│   ├── AppIcon.svg            # App icon source (64 px and up)
│   ├── AppIcon-small.svg      # App icon source for 16 and 32 px
│   └── AppIcon.icns           # Generated by scripts/make-icon.sh
├── scripts/
│   ├── test.sh                # Power policy tests
│   ├── build.sh               # Build automation (swiftc)
│   ├── make-icon.sh           # Builds AppIcon.icns from the SVGs
│   ├── icon-mask.swift        # Cuts out the icon plate (used by make-icon.sh)
│   └── create-dmg.sh          # DMG packaging (hdiutil)
├── AppInfo.plist              # App bundle configuration
├── docs/images/               # README images (app icon, menu bar icons, screenshots)
├── README.md                  # English
└── README_ko.md               # 한국어
```

---

## 🔒 Security

- Passwords stored exclusively in **macOS Keychain** (`com.lifefeel.extrashot.sudo`)
- Password passed to sudo via **stdin pipe** — not visible in process list
- Authentication failure triggers password re-entry
- Signed with a self-signed certificate, the same for every release. Not notarized by Apple, and without an Apple-issued certificate macOS asks again for Keychain access after each update

---

## 💖 Support

ExtraShot is free and open source. It is not notarized by Apple yet, which is why macOS warns on the first launch. Notarizing needs an Apple Developer membership, which costs US$99 a year. If ExtraShot is useful to you, [sponsoring on GitHub](https://github.com/sponsors/lifefeel) helps cover it.

---

## 🙏 Acknowledgements

For years I kept my Mac awake with [Caffeine](https://www.intelliscapesolutions.com/apps/caffeine). When a macOS update stopped it from working for a while, I found [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake), and it became part of my daily setup for a long time.

Later I started using SteamPack, which began as [tykimos/steampack](https://github.com/tykimos/steampack), to keep my Mac awake even with the lid closed. For a while I ran it side by side with KeepingYouAwake. The two did so much of the same job that I decided to bring them together in one app. It was called SteamPack until it was renamed ExtraShot.

ExtraShot stands on the ideas of these apps. Thank you to everyone who built them and to everyone who helped shape this one.

---

## 📄 License

MIT License — see [LICENSE](LICENSE) for details.

<div align="center">

*Built with ❤️ and [Claude Code](https://claude.ai/code)*

</div>
