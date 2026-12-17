<div align="right">

[![English](https://img.shields.io/badge/lang-English-blue?style=flat-square)](README.md)

</div>

<div align="center">

# ExtraShot

<img src="docs/images/app-icon.png" width="160" alt="ExtraShot 앱 아이콘"/>

**클릭 한 번으로 Mac의 잠자기를 방지합니다.**

[![MIT License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Build](https://img.shields.io/badge/build-swiftc-lightgrey?style=for-the-badge)](scripts/build.sh)

*토글 · 저장 · 잊기 — 메뉴바에서 잠자기 제어.*

[시작하기](#-시작하기) · [동작 원리](#-동작-원리) · [사용법](#-사용법) · [빌드](#소스에서-빌드) · [아키텍처](#-아키텍처)

<img src="docs/images/screenshot-menu.png" width="420" alt="ExtraShot 메뉴"/>

</div>

---

## 이게 뭔가요?

ExtraShot은 클릭 한 번으로 Mac을 깨어 있게 하는 **경량 macOS 메뉴바 유틸리티**입니다. 두 단계가 있습니다:

- **Keep Awake** — 덮개가 열린 동안 잠들지 않습니다 (`caffeinate -di`와 같은 방식). 비밀번호가 필요 없고, 앱이 꺼지면 macOS가 자동으로 해제합니다.
- **Keep Awake With Lid Closed** — 덮개를 닫아도 잠들지 않습니다. 내부적으로 `sudo pmset -a disablesleep 1`을 실행합니다. 더 이상 터미널에서 긴 명령어를 입력할 필요가 없습니다.

> **왜 "ExtraShot"?** — 조금 더 버텨야 할 때 카페에서 "샷 추가"를 하듯, ExtraShot은 클릭 한 번으로 Mac이 잠들지 않고 깨어 있게 합니다. 컵에 김이 많을수록 더 깨어 있다는 뜻입니다.

---

## ✨ 주요 기능

- **원클릭 토글** — 메뉴바에서 바로 Keep Awake
- **두 단계** — Keep Awake(덮개 열림, 비밀번호 불필요) 또는 Keep Awake With Lid Closed(sudo)
- **시간 지정 (Keep Awake For)** — 10분 / 30분 / 1시간 / 2시간 / 4시간 뒤 다시 평소처럼 잠들기
- **실시간 카운트다운** — 남은 시간이 메뉴바에 표시
- **로그인 시 자동 실행** — 로그인 시 자동으로 시작하는 옵션
- **안전한 비밀번호 저장** — sudo 비밀번호를 macOS Keychain에 저장
- **전원 어댑터 연동** — 어댑터를 꽂으면 자동으로 깨어 있고, 뽑으면 덮개를 닫았을 때 잠들도록 낮춤(선택)
- **배터리 지킴이** — 배터리 부족·과열 시 다시 잠들 수 있게 되돌림
- **잠자기 복구** — 종료할 때 잠자기 복구를 시도하고 덮개 닫힘 유지 모드를 켤 때 부팅 복구 서비스를 설치
- **빠른 제어** — 메뉴바가 가려져도 ⌃⌥⌘E 또는 Spotlight 재실행으로 제어창 열기. Dock 아이콘 없음
- **Universal Binary** — Apple Silicon과 Intel 네이티브 지원
- **의존성 없음** — 순수 AppKit, 서드파티 라이브러리 불필요

---

## 🚀 시작하기

### Homebrew

v1.10.0부터 [lifefeel 전용 Tap](https://github.com/lifefeel/homebrew-tap)에서 설치할 수 있습니다. DMG로 이미 설치했다면 ExtraShot을 종료하고 기존 앱을 응용 프로그램 폴더 밖으로 옮긴 뒤 전환하세요.

```bash
brew install --cask lifefeel/tap/extrashot
```

업데이트하려면 앱을 종료하고 `brew update`와 `brew upgrade --cask lifefeel/tap/extrashot`을 차례로 실행하세요. 삭제 전에는 [Recovery & Privacy](#recovery--privacy) 절차를 마치고 앱을 종료한 뒤 `brew uninstall --cask lifefeel/tap/extrashot`을 실행하세요. 아래의 첫 실행 경고는 Homebrew로 설치할 때도 적용됩니다.

### DMG 다운로드

1. [Releases](../../releases)에서 `ExtraShot.dmg` 다운로드
2. DMG 열기 → **ExtraShot**을 **Applications**로 드래그
3. ExtraShot 실행

> **처음 열 때 macOS가 막으면:** ExtraShot은 Apple 공증(notarization)을 받지 않은 앱이라, 처음 실행할 때 "열 수 없음" 경고가 뜰 수 있습니다. **시스템 설정 → 개인정보 보호 및 보안**을 열고 아래쪽 ExtraShot 안내 옆의 **그래도 열기**를 누르세요 (한 번 막힌 뒤에 나타나며, 암호를 물을 수 있습니다). 또는 터미널에서 `xattr -dr com.apple.quarantine /Applications/ExtraShot.app` 을 실행하세요.

### 소스에서 빌드

```bash
git clone https://github.com/lifefeel/extrashot.git
cd extrashot
bash scripts/build.sh
open build/ExtraShot.app
```

> **요구사항:** Xcode Command Line Tools (`xcode-select --install`)

`bash scripts/test.sh`로 전원 설정을 변경하지 않고 상태 전환 규칙과 `pmset` 출력 해석을 테스트할 수 있습니다.

macOS에 로그인한 상태에서 `bash scripts/test-panel.sh`를 실행하면 제어창 동작과 상태 갱신을 검사합니다.

`bash scripts/test-display.sh`는 테스트 프로세스에서만 잠깐 잠자기 방지 요청을 생성하고, 모드를 바꾸거나 끌 때 macOS에 남는 요청을 검사합니다.

`build.sh`는 로그인 키체인에 `ExtraShot Local Signing` 인증서가 있으면 그것으로 서명하고, 없으면 ad-hoc으로 서명합니다. 인증서로 서명하면 모든 빌드의 지정 요구조건(designated requirement)이 같아서, macOS가 빌드마다 같은 앱으로 봅니다. 다만 다시 빌드한 뒤 뜨는 키체인 창은 없어지지 않습니다. Apple이 발급한 인증서가 없으면 키체인은 여전히 빌드를 구별합니다. 인증서 만드는 법(한 번만):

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

키체인 접근 앱에는 "신뢰되지 않음"으로 표시되지만 서명에는 문제가 없습니다. 이후 릴리스도 같은 인증서로 서명할 수 있도록 개인 키를 백업해 두세요(키체인 접근에서 .p12로 내보내기).

`resources/AppIcon.svg` 나 `resources/AppIcon-small.svg` 를 고친 뒤 앱 아이콘을 다시 만들려면 `scripts/make-icon.sh` 를 실행하세요.

---

## ☕ 사용법

| 단계 | 동작 |
|------|------|
| **실행** | 메뉴바에 컵 모양 아이콘 표시 |
| **Keep Awake** | 아이콘 클릭 → **Keep Awake** (`⌘K`) — 비밀번호 불필요 |
| **덮개 닫아도 유지** | 메뉴 → **Keep Awake With Lid Closed** — 처음 쓸 때 sudo 비밀번호 입력 (Keychain에 저장) |
| **비밀번호 변경** | 메뉴 → **Change Password** |
| **종료** | 메뉴 → **Quit** (`⌘Q`) |

메뉴의 **Keep Awake** (`⌘K`)와 **Keep Awake With Lid Closed** (`⌘T`)는 라디오 버튼처럼 동작합니다: 고르면 그 단계로 바뀌고, 체크된 것을 다시 고르면 꺼집니다. 어느 하나가 켜져 있으면 그 위에 **Turn Off** 항목이 나타납니다. **Keep Awake For**는 현재 단계(아무것도 안 켜져 있으면 Keep Awake)를 정한 시간 동안 유지합니다.

메뉴바의 `?`와 **Sleep Status Unknown**은 잠자기 설정 조회에 실패했다는 뜻입니다. 메뉴를 다시 열면 재시도합니다. 상태를 확인할 때까지 새 세션과 타이머 시작을 차단합니다. 이전에 덮개 닫힘 유지가 확인됐다면 **Turn Off**로 복구를 시도할 수 있습니다.

### 메뉴바 없이 제어창 열기

ExtraShot이 실행 중이면 다른 앱을 쓰다가 **Control + Option + Command + E**를 누르세요. 또는 **⌘ Space**로 Spotlight를 열고 **ExtraShot**을 검색해 Return을 누르세요. Finder에서 앱을 다시 열어도 됩니다. 처음 실행하면 메뉴바에만 표시되고, 다시 열면 잠자기 설정을 바꾸지 않고 제어창이 나타납니다.

**Esc**를 누르거나 다른 앱으로 전환하면 제어창이 닫힙니다. 다른 앱이 단축키를 이미 사용 중이면 Spotlight나 Finder에서 ExtraShot을 다시 여세요.

덮개가 열려 있으면 두 모드 모두 화면 자동 꺼짐을 방지합니다. Touch ID 버튼으로 직접 잠그면 화면이 꺼질 수 있으며, 잠금 자체로 모드가 해제되지는 않습니다.

**Keep Awake With Lid Closed**에서 덮개를 닫으면 Mac은 계속 실행됩니다. 외부 모니터가 없으면 ExtraShot이 임시 가상 화면을 연결해 macOS가 내장 화면을 비활성화하고 화면 공유에 사용할 데스크탑을 유지하도록 합니다. 덮개를 열거나 외부 모니터를 연결하거나 모드를 종료하면 가상 화면을 해제합니다. 이 과정에서 창 위치나 화면 공유 해상도가 바뀔 수 있습니다.

macOS가 자동으로 내장 화면을 비활성화하지 않으면 다른 화면이 활성화됐는지 확인한 뒤 내장 화면만 비활성화합니다. 덮개를 열거나 모드를 종료하면 앱이 비활성화한 내장 화면을 다시 활성화합니다. 이 기능은 macOS 비공개 API인 `CGVirtualDisplay`와 `CGSConfigureDisplayEnabled`를 사용하므로 macOS 버전에 따라 동작이 달라질 수 있습니다.

이후에도 내장 화면이 계속 활성 상태라면 `DisplayServices`로 내장 화면 밝기만 0으로 낮추고, 다시 열거나 모드를 끝내면 이전 밝기를 복원합니다. 이 대체 동작은 패널 전원 차단을 보장하지 않습니다. 외부 모니터의 밝기와 해상도는 직접 변경하지 않습니다.

### 메뉴바 아이콘

아이콘은 앱 아이콘과 같은 컵입니다. 김이 많을수록 더 깨어 있다는 뜻입니다.

| 아이콘 | 상태 | 의미 |
|--------|------|------|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-off-dark.png"><img src="docs/images/menubar-off-light.png" height="20" alt="빈 컵"></picture> | 꺼짐 | 평소처럼 잠듦 |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-awake-dark.png"><img src="docs/images/menubar-awake-light.png" height="20" alt="김 한 줄기"></picture> | Keep Awake | 덮개가 열린 동안 깨어 있음 |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menubar-lid-closed-dark.png"><img src="docs/images/menubar-lid-closed-light.png" height="20" alt="김 세 줄기"></picture> | Lid Closed | 덮개를 닫아도 깨어 있음 |
| + 카운트다운 | 타이머 | **Keep Awake For** 남은 시간을 `MM:SS`로 표시 |

<img src="docs/images/screenshot-timer.png" width="560" alt="Keep Awake For 하위 메뉴"/>

---

## 🔧 동작 원리

**Keep Awake**는 `PreventUserIdleDisplaySleep`, `PreventUserIdleSystemSleep` 전원 assertion(`caffeinate -di`와 같은 것)을 잡습니다. **Keep Awake With Lid Closed**는 덮개가 열려 있거나 외부 또는 가상 화면이 연결된 동안 `PreventUserIdleDisplaySleep`을 유지하고 macOS Keychain에 저장된 비밀번호로 `sudo pmset -a disablesleep 1` (차단) 또는 `0` (허용) 명령어를 실행합니다.

```mermaid
flowchart TB
    subgraph MenuBar["macOS 메뉴바"]
        ICON["☕ ExtraShot 아이콘"]
    end

    subgraph Menu["드롭다운 메뉴"]
        STATUS["Sleep Enabled / Awake / Awake · Lid Closed"]
        TURNOFF["Turn Off (깨어 있을 때만)"]
        AWAKE["Keep Awake ⌘K"]
        TOGGLE["Keep Awake With Lid Closed ⌘T"]
        SCHEDULE["Keep Awake For ▸"]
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
        ASSERT["전원 assertion\n(PreventUserIdleDisplaySleep,\nPreventUserIdleSystemSleep)"]
    end

    ICON -->|클릭| Menu
    AWAKE --> ASSERT
    TURNOFF -->|해제| ASSERT
    TURNOFF -->|"잠자기 다시 켜기"| KEYCHAIN
    TOGGLE -->|디스플레이만| ASSERT
    TOGGLE --> KEYCHAIN
    KEYCHAIN -->|"stdin 파이프"| PMSET
    PMSET -->|"상태 변경"| STATUS

    style MenuBar fill:#e8f4fd,stroke:#2196F3,color:#1565C0
    style Menu fill:#fff3e0,stroke:#FF9800,color:#E65100
    style Security fill:#e8f5e9,stroke:#4CAF50,color:#2E7D32
    style System fill:#fce4ec,stroke:#E91E63,color:#880E4F
```

### 전원 어댑터 연동 (Power Adapter)

- **When Plugged In** — *Do Nothing*(기본) / *Keep Awake* / *Keep Awake With Lid Closed*. 어댑터를 꽂으면 그 단계를 켭니다. ExtraShot이 시작될 때 이미 꽂혀 있어도 켭니다. 단계를 올리기만 하고 꽂는 순간에만 동작합니다. 어댑터를 꽂은 채로 ExtraShot을 직접 끄면(**Turn Off**, 체크된 단계를 다시 고르기, **Keep Awake For** 타이머 종료) 메뉴에서 단계를 다시 켜거나 **When Plugged In** 항목을 고를 때까지 어댑터를 꽂아도 아무것도 켜지 않습니다. 이때 하위 메뉴에 *When Plugged In (Paused)*로 표시됩니다. 이 상태는 앱을 다시 실행해도 기억하므로 **Start at Login**으로 저절로 켜지지 않습니다. 배터리로 쓰는 중에 끄거나 Battery Guard가 끈 경우는 멈추지 않습니다. 연결이 안정될 때까지 약 3초 기다리고, 비밀번호를 묻지 않으며(Lid Closed는 저장된 비밀번호 사용), 과열 중에는 켜지 않습니다. **Keep Awake For** 타이머가 돌고 있었다면 어댑터가 넘겨받고 타이머는 취소합니다.
- **Enable Sleep When Unplugged** — 어댑터를 뽑으면 Keep Awake With Lid Closed를 Keep Awake로 낮춰, 가방에 넣듯 덮개를 닫으면 잠들게 합니다. Keep Awake는 그대로 둡니다. 배터리로 쓰는 동안에는 Keep Awake With Lid Closed를 켤 수 없습니다. ExtraShot이 켜지 않은 Lid Closed 설정(비정상 종료나 다른 도구가 남긴 것)은 낮추지 않고 끕니다 (기본은 꺼짐).

둘 다 설정하면 어댑터를 따라갑니다: 꽂을 때마다 깨어 있고(골랐다면 덮개를 닫아도), 뽑은 뒤에는 덮개를 닫으면 잠듭니다. 어댑터가 켠 경우 상태 줄에 *· Power Adapter*가 표시됩니다. 배터리가 없는 Mac에서는 비활성화됩니다.

### 배터리 지킴이 (Battery Guard)

어느 단계든 켜져 있는 동안 다음 경우에는 ExtraShot이 끕니다:

- **배터리가 부족할 때** — 배터리로 동작 중이고 잔량이 **Battery Guard**에서 고른 기준(끄기 / 10% / 20% / 30%, 기본 20%) 이하일 때. 어댑터에 연결되어 있으면 동작하지 않습니다.
- **맥이 과열될 때** — macOS가 심각한 과열 상태를 알릴 때. 항상 켜져 있습니다.

또 **어댑터를 뽑으면** Keep Awake With Lid Closed를 Keep Awake로 낮춥니다. **Power Adapter → Enable Sleep When Unplugged**를 켠 경우에만 해당합니다 (기본은 꺼짐).

Lid Closed 단계에서 덮개가 닫혀 있으면 바로 잠들게 합니다. 이미 위 조건에 해당하거나, 어댑터를 뽑은 상태에서 Keep Awake With Lid Closed를 고르면 켜지 않고 이유를 알려줍니다.

### 잠자기 복구

`disablesleep` 값은 macOS에 저장되어 앱을 종료하거나 재부팅해도 남습니다. 맥이 실수로 계속 깨어 있지 않도록 ExtraShot은:

- **종료할 때 잠자기를 다시 켭니다.** 실패하면 종료할지 먼저 묻습니다.
- **부팅 시 복구 서비스를 설치합니다.** `/Library/LaunchDaemons/com.lifefeel.extrashot.reset-sleep.plist`가 부팅할 때마다 `pmset -a disablesleep 0`을 실행합니다. ExtraShot이 실행되지 않아도 크래시·전원 꺼짐 후에 복구됩니다. 설치할 때 macOS가 "백그라운드 항목이 추가됨" 알림을 띄울 수 있습니다.
- **실행할 때 남은 값을 알려줍니다.** 잠자기가 꺼진 채로 남아 있으면 다시 켤지 묻습니다.

### Recovery & Privacy

앱을 삭제하기 전에 **Recovery & Privacy** 메뉴에서 아래 순서로 진행하세요. 각 작업 전에 확인 창이 열립니다.

1. **Restore System Sleep**은 Keep Awake와 타이머를 종료합니다. 잠자기가 차단됐거나 상태를 확인할 수 없으면 sudo로 다른 도구가 남긴 설정까지 포함해 시스템 전체의 잠자기를 허용합니다. 즉시 잠자기를 강제하지는 않습니다.
2. **Remove Boot Reset Service**는 모든 사용자에게 적용되는 ExtraShot의 부팅 복구 파일을 제거합니다. 다음 부팅부터 복구 서비스가 실행되지 않습니다. 덮개 닫힘 유지 모드를 다시 켜면 재설치합니다. 서비스를 확인할 수 없으면 이 모드를 켜지 않습니다.
3. **Forget Saved Password**는 로그인 Keychain에서 ExtraShot 항목을 삭제합니다. Mac 계정 비밀번호는 그대로입니다.

마지막 두 작업은 잠자기가 허용된 상태인지 다시 확인한 후에만 진행합니다. 두 작업 모두 **When Plugged In**이 덮개 닫힘 유지 모드라면 **Do Nothing**으로 변경합니다. 다른 어댑터 설정은 유지합니다. 복구에 필요한 비밀번호는 저장된 값을 사용하거나 한 번만 입력받아 저장하지 않습니다. **Change Password**와 덮개 닫힘 유지 모드 설정 시에는 Keychain에 저장합니다.

이미 앱을 지웠다면 다음 명령으로 부팅 시 복구 서비스를 제거할 수 있습니다.

```bash
sudo rm /Library/LaunchDaemons/com.lifefeel.extrashot.reset-sleep.plist
```

---

### 릴리스 빌드

macOS CI는 PR과 main 푸시마다 테스트를 실행하고 두 아키텍처와 패키징 결과를 확인합니다. 서명한 DMG를 먼저 게시한 뒤 [lifefeel/homebrew-tap](https://github.com/lifefeel/homebrew-tap) 저장소의 `Casks/extrashot.rb`에 게시한 파일의 버전과 SHA-256을 반영하세요. Tap의 CI에서 설치와 삭제를 검증합니다.

## 🏗 아키텍처

```
extrashot/
├── src/
│   ├── AwakePolicy.swift      # 잠자기 상태 해석과 단계 전환 규칙
│   ├── ControlPanel.swift     # 제어창과 전역 단축키
│   ├── AppMain.swift          # 앱 진입점, NSStatusItem 메뉴바
│   ├── SleepToggle.swift      # pmset 실행 및 상태 감지
│   ├── BootReset.swift        # 부팅 시 잠자기를 되돌리는 LaunchDaemon
│   ├── PowerGuard.swift       # 배터리·어댑터·온도 지킴이
│   ├── LidDisplay.swift       # 덮개 상태에 따른 화면 관리
│   ├── VirtualDisplay.m       # 임시 가상 화면 생성
│   ├── KeepAwake.swift        # Keep Awake 전원 assertion
│   ├── MenuBarIcon.swift      # 메뉴바 컵 아이콘
│   ├── KeychainHelper.swift   # Keychain Services 래퍼
│   └── PasswordPrompt.swift   # 비밀번호 입력 다이얼로그
├── resources/
│   ├── AppIcon.svg            # 앱 아이콘 원본 (64px 이상)
│   ├── AppIcon-small.svg      # 앱 아이콘 원본 (16·32px)
│   └── AppIcon.icns           # scripts/make-icon.sh 로 생성
├── scripts/
│   ├── test.sh                # 상태 전환 테스트
│   ├── build.sh               # 빌드 자동화 (swiftc)
│   ├── make-icon.sh           # SVG 로 AppIcon.icns 생성
│   ├── icon-mask.swift        # 아이콘 판 모양 자르기 (make-icon.sh 가 사용)
│   └── create-dmg.sh          # DMG 패키징 (hdiutil)
├── AppInfo.plist              # 앱 번들 설정
├── docs/images/               # README 이미지 (앱 아이콘, 메뉴바 아이콘, 스크린샷)
├── README.md                  # English
└── README_ko.md               # 한국어
```

---

## 🔒 보안

- 비밀번호는 **macOS Keychain**에만 저장 (`com.lifefeel.extrashot.sudo`)
- 비밀번호는 **stdin 파이프**로 sudo에 전달 — 프로세스 목록에 노출 안됨
- 인증 실패 시 비밀번호 재입력 요청
- 릴리스마다 같은 자체 서명 인증서로 서명. Apple 공증은 받지 않았고, Apple이 발급한 인증서가 아니어서 업데이트할 때마다 macOS가 키체인 접근을 다시 물음

---

## 💖 후원

ExtraShot은 무료 오픈소스입니다. 아직 Apple 공증을 받지 않아서 처음 실행할 때 macOS가 경고를 보여줍니다. 공증을 받으려면 Apple 개발자 등록이 필요하고, 비용은 1년에 99달러입니다. ExtraShot이 쓸모 있었다면 [GitHub에서 후원](https://github.com/sponsors/lifefeel)해 주세요. 이 비용을 채우는 데 쓰입니다.

---

## 🙏 감사의 글

오랫동안 [Caffeine](https://www.intelliscapesolutions.com/apps/caffeine)으로 Mac을 깨워 두며 잘 써 왔습니다. macOS 업데이트 뒤 한동안 Caffeine이 동작하지 않던 때가 있었는데, 그때 [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake)를 알게 되어 오랫동안 매일 써 왔습니다.

그러다 덮개를 닫아도 Mac을 깨워 두려고 SteamPack을 쓰게 되었고, [tykimos/steampack](https://github.com/tykimos/steampack)에서 시작한 이 앱을 한동안 KeepingYouAwake와 함께 썼습니다. 두 앱이 하는 일이 많이 겹치다 보니, 하나로 합쳐 개발하게 되었습니다. 그 앱은 SteamPack이라는 이름으로 지내다가 ExtraShot으로 이름을 바꿨습니다.

ExtraShot은 이 앱들의 아이디어 위에 서 있습니다. 이 앱들을 만든 분들과 ExtraShot에 영향을 준 모든 분들께 감사드립니다.

---

## 📄 라이선스

MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참조하세요.

<div align="center">

*Built with ❤️ and [Claude Code](https://claude.ai/code)*

</div>
