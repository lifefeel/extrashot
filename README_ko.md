<div align="right">

[![English](https://img.shields.io/badge/lang-English-blue?style=flat-square)](README.md)

</div>

<div align="center">

# SteamPack

<img src="capture.jpg" width="600" alt="SteamPack 스크린샷"/>

**클릭 한 번으로 Mac의 잠자기를 방지합니다.**

[![MIT License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Build](https://img.shields.io/badge/build-swiftc-lightgrey?style=for-the-badge)](scripts/build.sh)

*토글 · 저장 · 잊기 — 메뉴바에서 잠자기 제어.*

[시작하기](#-시작하기) · [동작 원리](#-동작-원리) · [사용법](#-사용법) · [빌드](#-소스에서-빌드) · [아키텍처](#-아키텍처)

</div>

---

## 이게 뭔가요?

SteamPack은 Mac의 잠자기 모드를 클릭 한 번으로 토글하는 **경량 macOS 메뉴바 유틸리티**입니다. 내부적으로 `pmset -a disablesleep` 명령어를 실행합니다. 더 이상 터미널에서 긴 명령어를 입력할 필요가 없습니다.

> **왜 "SteamPack"?** — 증기 제트팩처럼 계속 날게 해주듯, SteamPack은 Mac이 잠들지 않고 계속 달리게 합니다.

---

## ✨ 주요 기능

- **원클릭 토글** — 메뉴바에서 잠자기 모드 켜고 끄기
- **예약 잠자기** — 10분 / 30분 / 1시간 / 2시간 / 4시간 후 자동으로 잠자기 복귀
- **실시간 카운트다운** — 남은 시간이 메뉴바에 표시
- **로그인 시 자동 실행** — 로그인 시 자동으로 시작하는 옵션
- **안전한 비밀번호 저장** — sudo 비밀번호를 macOS Keychain에 저장
- **전원 어댑터 연동** — 어댑터를 꽂으면 잠자기를 자동으로 끄고, 뽑으면 다시 켬
- **배터리 지킴이** — 배터리 부족·과열 시 잠자기를 되돌림
- **깨어 있는 채로 남지 않음** — 종료할 때와 부팅할 때마다 잠자기를 되돌림 (크래시·전원 꺼짐 포함)
- **제로 풋프린트** — 도크 아이콘 없음, 창 없음, 메뉴바 아이콘만
- **Universal Binary** — Apple Silicon과 Intel 네이티브 지원
- **의존성 없음** — 순수 AppKit, 서드파티 라이브러리 불필요

---

## 🚀 시작하기

### DMG 다운로드

1. [Releases](../../releases)에서 `SteamPack.dmg` 다운로드
2. DMG 열기 → **SteamPack**을 **Applications**로 드래그
3. SteamPack 실행

### 소스에서 빌드

```bash
git clone https://github.com/tykimos/steampack.git
cd steampack
bash scripts/build.sh
open build/SteamPack.app
```

> **요구사항:** Xcode Command Line Tools (`xcode-select --install`)

`resources/AppIcon.svg` 나 `resources/AppIcon-small.svg` 를 고친 뒤 앱 아이콘을 다시 만들려면 `scripts/make-icon.sh` 를 실행하세요.

---

## 👁 사용법

| 단계 | 동작 |
|------|------|
| **실행** | 메뉴바에 눈 모양 아이콘 표시 |
| **첫 실행** | sudo 비밀번호 입력 (Keychain에 저장) |
| **토글** | 아이콘 클릭 → **Disable Sleep** / **Enable Sleep** |
| **비밀번호 변경** | 아이콘 클릭 → **Change Password** |
| **종료** | 아이콘 클릭 → **Quit** (`⌘Q`) |

### 메뉴바 아이콘

| 아이콘 | 상태 | 의미 |
|--------|------|------|
| `eye.half.closed.fill` | 일반 | 잠자기 **허용** — Mac이 정상적으로 잠들 수 있음 |
| `eye.fill` | 활성 | 잠자기 **차단** — Mac이 깨어 있음 |
| `hourglass.badge.eye` + 카운트다운 | 타이머 | 설정 시간 동안 잠자기 차단 — `MM:SS` 형태로 표시 |

<img src="timer.jpg" width="600" alt="예약 잠자기 타이머"/>

---

## ⚙️ 동작 원리

SteamPack은 macOS Keychain에 저장된 비밀번호로 `sudo pmset -a disablesleep 1` (차단) 또는 `0` (허용) 명령어를 실행합니다.

```mermaid
flowchart TB
    subgraph MenuBar["macOS 메뉴바"]
        ICON["👁 SteamPack 아이콘"]
    end

    subgraph Menu["드롭다운 메뉴"]
        STATUS["Sleep Enabled / Disabled"]
        TOGGLE["Disable Sleep ⌘T"]
        SCHEDULE["Scheduled Sleep ▸"]
        ADAPTER["Power Adapter ▸"]
        GUARD["Battery Guard ▸"]
        CHANGEPW["Change Password"]
        QUIT["Quit ⌘Q"]
    end

    subgraph Security["보안 레이어"]
        KEYCHAIN["🔑 macOS Keychain\n(sudo 비밀번호)"]
    end

    subgraph System["macOS 시스템"]
        PMSET["sudo pmset -a disablesleep 1/0"]
    end

    ICON -->|클릭| Menu
    TOGGLE --> KEYCHAIN
    KEYCHAIN -->|"stdin 파이프"| PMSET
    PMSET -->|"상태 변경"| STATUS

    style MenuBar fill:#e8f4fd,stroke:#2196F3,color:#1565C0
    style Menu fill:#fff3e0,stroke:#FF9800,color:#E65100
    style Security fill:#e8f5e9,stroke:#4CAF50,color:#2E7D32
    style System fill:#fce4ec,stroke:#E91E63,color:#880E4F
```

### 전원 어댑터 연동 (Power Adapter)

두 가지 옵션이 있으며 기본은 모두 꺼져 있습니다:

- **Disable Sleep When Plugged In** — 어댑터를 꽂으면 잠자기를 끕니다. SteamPack이 시작될 때 이미 꽂혀 있어도 끕니다. 꽂는 순간에만 동작하므로, 꽂힌 상태에서 직접 잠자기를 켜거나 Scheduled Sleep 타이머가 끝나 켜지면 다음에 다시 꽂을 때까지 그대로 둡니다. 연결이 안정될 때까지 약 3초 기다리고, 저장된 비밀번호를 써서 묻지 않으며, 과열 중에는 끄지 않습니다.
- **Enable Sleep When Unplugged** — 어댑터를 뽑으면 잠자기를 다시 켭니다 (예전 *Only While Plugged In*).

둘 다 켜면 잠자기가 어댑터를 따라갑니다: 꽂을 때마다 꺼지고, 뽑을 때마다 켜집니다. 어댑터 때문에 꺼진 경우 상태 줄에 *Sleep Disabled · Power Adapter*가 표시됩니다. 배터리가 없는 Mac에서는 비활성화됩니다.

### 배터리 지킴이 (Battery Guard)

잠자기를 꺼 둔 동안 다음 경우에는 SteamPack이 잠자기를 다시 켭니다:

- **배터리가 부족할 때** — 배터리로 동작 중이고 잔량이 **Battery Guard**에서 고른 기준(끄기 / 10% / 20% / 30%, 기본 20%) 이하일 때. 어댑터에 연결되어 있으면 동작하지 않습니다.
- **어댑터를 뽑았을 때** — **Power Adapter → Enable Sleep When Unplugged**를 켠 경우에만 (기본은 꺼짐).
- **맥이 과열될 때** — macOS가 심각한 과열 상태를 알릴 때. 항상 켜져 있습니다.

덮개가 닫혀 있으면 바로 잠들게 합니다. 이미 위 조건에 해당하면 **Disable Sleep**을 눌러도 잠자기를 끄지 않고 이유를 알려줍니다.

### 잠자기는 항상 복구됩니다

`disablesleep` 값은 macOS에 저장되어 앱을 종료하거나 재부팅해도 남습니다. 맥이 실수로 계속 깨어 있지 않도록 SteamPack은:

- **종료할 때 잠자기를 다시 켭니다.** 실패하면 종료할지 먼저 묻습니다.
- **부팅 시 복구 서비스를 설치합니다.** `/Library/LaunchDaemons/com.steampack.reset-sleep.plist`가 부팅할 때마다 `pmset -a disablesleep 0`을 실행합니다. SteamPack이 실행되지 않아도 크래시·전원 꺼짐 후에 복구됩니다. 설치할 때 macOS가 "백그라운드 항목이 추가됨" 알림을 띄울 수 있습니다.
- **실행할 때 남은 값을 알려줍니다.** 잠자기가 꺼진 채로 남아 있으면 다시 켤지 묻습니다.

앱을 지운 뒤 부팅 시 복구 서비스를 없애려면:

```bash
sudo rm /Library/LaunchDaemons/com.steampack.reset-sleep.plist
```

---

## 🏗 아키텍처

```
steampack/
├── src/
│   ├── AppMain.swift          # 앱 진입점, NSStatusItem 메뉴바
│   ├── SleepToggle.swift      # pmset 실행 및 상태 감지
│   ├── BootReset.swift        # 부팅 시 잠자기를 되돌리는 LaunchDaemon
│   ├── PowerGuard.swift       # 배터리·어댑터·온도 지킴이
│   ├── KeychainHelper.swift   # Keychain Services 래퍼
│   └── PasswordPrompt.swift   # 비밀번호 입력 다이얼로그
├── resources/
│   ├── AppIcon.svg            # 앱 아이콘 원본 (64px 이상)
│   ├── AppIcon-small.svg      # 앱 아이콘 원본 (16·32px)
│   └── AppIcon.icns           # scripts/make-icon.sh 로 생성
├── scripts/
│   ├── build.sh               # 빌드 자동화 (swiftc)
│   ├── make-icon.sh           # SVG 로 AppIcon.icns 생성
│   ├── icon-mask.swift        # 아이콘 판 모양 자르기 (make-icon.sh 가 사용)
│   └── create-dmg.sh          # DMG 패키징 (hdiutil)
├── AppInfo.plist              # 앱 번들 설정
├── capture.jpg                # 스크린샷
├── README.md                  # English
└── README_ko.md               # 한국어
```

---

## 🔒 보안

- 비밀번호는 **macOS Keychain**에만 저장 (`com.steampack.sudo`)
- 비밀번호는 **stdin 파이프**로 sudo에 전달 — 프로세스 목록에 노출 안됨
- 인증 실패 시 비밀번호 재입력 요청
- Ad-hoc 코드 서명

---

## 📄 라이선스

MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참조하세요.

<div align="center">

*Built with ❤️ and [Claude Code](https://claude.ai/code)*

</div>
