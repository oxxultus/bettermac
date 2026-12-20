<div align="center">
  <img src="docs/assets/icon.png" width="88" alt="">
  <h1>BetterMac</h1>
  <p><strong>자주 쓰는 맥 설정을 메뉴 막대와 데스크탑 위젯에서.</strong><br>
  밝기와 충전 상한을 조절하고 배터리, 팬, 네트워크 상태를 확인하세요.</p>
  <p><a href="https://github.com/oxxultus/bettermac/releases/download/v0.5.1/BetterMac-0.5.1-arm64.dmg"><strong>0.5.1 DMG 다운로드</strong></a> · <a href="https://oxxultus.github.io/bettermac/">제품 소개</a> · <a href="#install">설치와 업데이트</a> · <a href="#compatibility">호환성</a> · <a href="https://github.com/oxxultus/bettermac/issues">문제 제보</a></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/compact.png">
    <img src="docs/assets/popup.png" alt="BetterMac 메뉴 막대에서 배터리와 팬 상태, 밝기, 잠자기 타이머, 네트워크 속도를 확인하는 화면" width="660">
  </picture>
  <p><sub>실제 앱에 예시 데이터를 표시한 화면입니다. 기종과 헬퍼 설치 여부에 따라 보이는 카드가 달라집니다.</sub></p>
</div>

**Apple Silicon · macOS 14 이상 · SwiftUI · 한국어**

Developer ID로 서명하고 Apple 공증을 받은 [설치 파일과 SHA-256 체크섬](https://github.com/oxxultus/bettermac/releases/tag/v0.5.1)을 제공합니다. 기본 기능은 Xcode나 관리자 권한 없이 사용할 수 있습니다.

## 개인정보와 이용약관

[개인정보 처리방침](https://oxxultus.github.io/bettermac/privacy.html) · [이용약관](https://oxxultus.github.io/bettermac/terms.html) · [외부 구성 요소](THIRD_PARTY_NOTICES.md)

두 문서는 **설정 → 개인정보 및 약관**에서 인터넷 연결 없이 읽을 수 있습니다.

- 직접 시작하는 속도 측정은 Cloudflare에 접속 IP를 전달하고 약 45 MB를 사용합니다. 이 Mac에 저장한 최근 30건은 **네트워크 → 측정 기록 → 기록 삭제**에서 지울 수 있습니다.
- 앱 업데이트는 GitHub Pages와 Releases에 연결합니다. 자동 확인은 기본으로 꺼져 있습니다.
- 개인정보 문의는 [개발자 GitHub 프로필](https://github.com/oxxultus)의 연락처를 이용하세요. **개인정보가 포함된 내용은 공개 이슈에 올리지 마세요.**

## 데스크탑 위젯

<img src="docs/assets/widget-combined.png" width="344" alt="예시 데이터로 본 한눈에 보기 중형 위젯">

앱을 한 번 실행한 뒤 데스크탑을 보조 클릭하고 **위젯 편집 → BetterMac**을 선택하세요. 메뉴 막대와 독립적으로 배치할 수 있습니다.

- **소형**은 배터리, 팬, 잠자기 방지 중 하나를 표시합니다. 배터리나 팬을 누르면 해당 설정이 열립니다.
- **한눈에 보기**는 세 기능을 중형과 대형으로 제공합니다. 대형에는 배터리 온도와 팬별 회전수도 표시합니다.
- **잠자기 방지**는 위젯에서 30분 또는 1시간으로 시작하거나 중지할 수 있습니다. 측정값은 주기적으로 갱신되며 팬 속도 표시에는 터빈 헬퍼가 필요합니다.

## 주요 기능

| 기능 | 할 수 있는 일 |
| --- | --- |
| 메뉴 막대 | 편집 모드에서 카드를 끌어 순서 변경, 너비를 1칸 또는 2칸으로 지정, 숨긴 카드의 설정 보존 |
| 배터리 · 볼트 | 잔량, 온도, 사이클, 충전 추이 확인. 지원되는 헬퍼로 충전 상한 설정 |
| 팬 · 터빈 | 온도와 팬별 RPM 확인. 제어가 지원되면 자동, 저소음, 균형, 최대, 사용자 프리셋과 온도별 속도 사용 |
| 디스플레이 · 프리즘 | 화면별 밝기, HiDPI와 일반 해상도, 주사율 선택. 외장 모니터 밝기는 DDC와 연결 방식에 따라 제한 |
| 네트워크 | 실시간 전송량과 인터넷 속도 측정 결과를 구분해 표시. 속도 측정은 외부 통신과 데이터 사용이 발생하며 취소 가능 |
| 잠자기 방지 · 졸피뎀 | 프리셋, 최대 24시간 타이머, 무기한 유지, MacBook 덮개를 닫아도 잠자기 방지 |

<details>
<summary>카드 배치와 너비를 바꾸는 화면 보기</summary>
<p align="center"><img src="docs/assets/editing.png" alt="편집 모드에서 카드별 1열과 2열을 선택하는 화면" width="620"></p>
</details>

<a id="install"></a>
## 설치와 업데이트

1. [DMG](https://github.com/oxxultus/bettermac/releases/download/v0.5.1/BetterMac-0.5.1-arm64.dmg)를 열고 BetterMac을 **응용 프로그램** 폴더에 복사합니다. 이전 버전이 실행 중이면 먼저 종료합니다.
2. 응용 프로그램에서 BetterMac을 열고 메뉴 막대의 아이콘을 선택합니다. 처음 실행하면 지원 기종에 필요한 헬퍼 등록을 요청합니다. macOS가 요청하면 관리자 승인과 백그라운드 실행 허용을 완료하세요.
3. 메뉴 막대나 사이드바의 **설정 오른쪽**에서 **업데이트 확인**을 누릅니다. 새 버전이 있으면 같은 자리에 파란색 **다운로드** 버튼이 나타납니다. 다운로드 후 **설치 및 재실행**을 선택합니다. 앱이 다시 열리면 필요한 헬퍼 업데이트를 함께 시도합니다.

**설정 → 앱 업데이트**에서 버전과 진행 상태를 확인할 수 있습니다. **새 버전 자동 확인**은 기본적으로 꺼져 있으며, 켜도 다운로드는 직접 시작합니다. 0.4.1은 이 화면의 **업데이트 확인…**에서 설치하고, 0.4.0 이하는 DMG로 한 번 교체하세요.

### MacBook 덮개를 닫고 작업 계속하기

**졸피뎀 → 화면을 닫아도 잠자기 방지**를 켜고 타이머를 시작합니다. 처음에는 꺼져 있습니다. 설치나 업데이트 안내가 보이면 배터리 헬퍼 8 이상을 승인하세요. 기존 충전 제한은 헬퍼 7에서도 작동합니다.

- 타이머가 작동 중이면 토글 변경을 바로 반영합니다. 앱, 메뉴 막대, 위젯에서 시작한 타이머에 같은 설정을 사용합니다.
- **덮개를 닫아도 잠자기 방지 중** 표시를 확인하고 덮개를 닫으세요. 외장 화면을 연결할 필요는 없습니다. 전원이나 macOS 상태에 따라 잠들 수 있습니다.
- 타이머가 끝나면 이 기능의 잠자기 방지 요청을 해제합니다. 토글 설정은 다음에도 유지됩니다. 클램쉘 자동 방전이 별도로 작동 중이면 해당 보호는 계속됩니다.
- 수동 잠자기도 제한될 수 있습니다. 통풍이 잘되는 곳에서 사용하고 가방에 넣기 전에 타이머를 끄세요.

### 직접 빌드하기

Apple Silicon Mac에 Xcode와 [Rust](https://rustup.rs/)를 설치합니다. Xcode 초기 설정 후 터미널에서 `rustc -V`를 확인하세요. 프로젝트 파일이 포함되어 있어 XcodeGen은 일반 빌드에 필요하지 않습니다.

```bash
git clone https://github.com/oxxultus/bettermac.git
cd bettermac
bash scripts/build-mac.sh && open .build/Build/Products/Release/BetterMac.app
```

[0.5.1 소스 ZIP](https://github.com/oxxultus/bettermac/archive/refs/tags/v0.5.1.zip)을 받았다면 압축을 푼 폴더에서 마지막 줄만 실행하세요. 첫 빌드에는 Sparkle 패키지를 받을 인터넷 연결이 필요합니다. Xcode에서는 `BetterMac.xcodeproj`를 열고 **BetterMac → My Mac**을 선택합니다.

기본 빌드는 앱과 내장 헬퍼의 arm64 아키텍처, 로컬 서명을 검사합니다. 화면, 네트워크, 잠자기 방지, 배터리 정보부터 사용할 수 있습니다. 팀 서명이 없는 빌드에서는 관리자 헬퍼를 설치할 수 없습니다.

<a id="hidpi"></a>
## HiDPI 화면 크기 변경하기

**프리즘 → 화면 크기**에서 macOS가 제공하는 HiDPI 또는 일반 모드를 선택합니다. 15초 안에 **유지**를 누르면 확인된 모드를 macOS에 저장합니다. 확인하지 않으면 이전 모드로 복구를 시도합니다. 재연결 시 모드 복원은 macOS가 관리하며 연결 단자나 어댑터가 바뀌면 다시 선택해야 할 수 있습니다.

**패널 해상도**는 모니터의 기본 픽셀 수, **화면 크기**는 보이는 작업 공간, **렌더링 해상도**는 macOS가 그리는 픽셀 수입니다. 예를 들어 FHD 모니터에서 1920 × 1080 HiDPI를 사용하면 3840 × 2160으로 렌더링한 뒤 FHD로 출력할 수 있습니다.

외장 모니터에서 회전과 미러링을 끈 뒤 **프리즘 → 네이티브 HiDPI**를 열고 원하는 가로 크기를 입력합니다. 지원 모드를 선택하면 별도 화면 없이 직접 출력합니다.

- **네이티브 모드 등록**은 실험 기능입니다. 패널 해상도 이내에서 macOS 목록에 없는 크기 한 개를 모델별로 요청합니다. 관리자 인증이 필요하며 같은 모델의 모든 모니터에 적용됩니다. 재연결이나 재시동 후에도 macOS가 제공하지 않는 모드는 적용할 수 없습니다.
- **등록 해제**는 BetterMac이 만든 원본 설정 파일만 제거합니다. 기존 파일은 덮어쓰지 않습니다. 앱을 삭제해도 등록 파일은 남으므로 먼저 해제하세요.
- **가상 미러링 옵션**은 직접 선택할 때만 동작합니다. 예를 들어 [Apple Silicon에서 FHD 패널보다 큰 작업 공간](https://github.com/waydabber/BetterDisplay/discussions/2400)이 필요할 때 사용할 수 있습니다. 시스템 설정에 가상 화면이 추가되며 60 Hz를 요청합니다. HDR과 창 배치가 달라질 수 있고, 비공개 API를 사용해 macOS 버전에 따라 동작이 제한됩니다. **미러링 해제** 또는 앱 종료로 해제합니다.

<a id="helpers"></a>
## 충전·팬 제어용 헬퍼

충전 제어와 팬 센서 접근에는 각각 별도의 헬퍼가 필요합니다. **DMG 사용자는 서명이 끝난 앱이므로 아래 3번부터 진행하세요.** 직접 빌드하면 위젯 데이터 공유와 헬퍼 설치를 위해 앱, 위젯, 두 헬퍼를 같은 개발팀으로 서명하세요.

1. 아래 명령은 키체인의 **Developer ID Application** 인증서를 우선 사용합니다. 없으면 **Apple Development**를 사용합니다.

   ```bash
   bash scripts/local-release.sh
   ```

   여러 개라면 첫 명령으로 목록을 확인하고, 두 번째 명령의 꺾쇠 부분을 사용할 인증서의 SHA-1 값으로 교체하세요.

   ```bash
   security find-identity -v -p codesigning
   SIGN_IDENTITY="<인증서 SHA-1>" bash scripts/local-release.sh
   ```

2. 기본 빌드를 종료하고, 마지막 줄에 출력된 경로의 서명된 앱을 실행하세요. 계속 사용할 경우 해당 앱을 응용 프로그램 폴더에 복사해 두세요.
3. 응용 프로그램에서 서명된 앱을 열고 **설정 → 헬퍼 관리**를 확인하세요. 승인이 필요하면 **시스템 설정에서 승인**을 선택합니다. 연결 상태와 실제 센서 값을 확인한 다음 제어를 사용하세요.

**헬퍼는 앱에 포함됩니다.** 응용 프로그램에서 실행하면 필요한 헬퍼의 등록과 업데이트를 자동으로 시도합니다. 승인 요청이 보이면 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램**에서 BetterMac의 백그라운드 실행을 허용합니다.

**기존 사용자**는 별도의 전환 메뉴를 선택할 필요가 없습니다. 기존 설치를 발견하면 내장 헬퍼가 승인되고 실행된 뒤 관리자 인증을 거쳐 예전 파일을 정리합니다. 관리자 인증을 취소하거나 안전 확인에 실패하면 **설정 → 헬퍼 관리**에서 상태를 확인하고 **내장 헬퍼 다시 연결**을 사용하세요. 방전·교정·덮개 보호 중에는 전환을 보류합니다.

**삭제**는 **설정 → 헬퍼 관리 → BetterMac 제거…**에서 진행하세요. 헬퍼 등록을 해제한 뒤 앱을 휴지통으로 옮깁니다. Finder에서 앱만 지우면 헬퍼가 남을 수 있습니다. 개인 설정과 네이티브 HiDPI 등록은 별도로 관리합니다. 충전과 팬 제어를 macOS에 반환하는 과정에서 오류가 나면 앱을 유지하고 메시지를 확인하세요. 이전 팬 헬퍼의 센서 연결 누적 경고가 표시되면 교체를 강행하지 마세요. [팬 복구 기록](docs/fan-lifecycle.md)과 [헬퍼 업데이트 구조](docs/helper-build-isolation.md)를 참고하세요.

### 배포판 만들기

배포 관리자는 깨끗한 체크아웃에서 `bash scripts/distribute.sh`로 [Developer ID 서명](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)과 [Apple 공증](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)을 진행합니다. 기본 공증 프로필은 키체인의 `BetterMac`입니다. DMG와 체크섬을 GitHub Releases에 올린 다음 `bash scripts/sign-appcast.sh <DMG 경로>`로 업데이트 목록을 서명하고 `docs/appcast.xml`을 그대로 게시합니다. 변경 사항을 함께 표시하려면 서명할 때 `RELEASE_NOTES` 환경 변수에 릴리스 설명을 지정하세요. 기존 앱의 공개 키와 일치하는 Sparkle 개인 키가 필요합니다. 개인 키와 공증 자격 증명은 저장소에 넣지 마세요.

<a id="compatibility"></a>
## M 시리즈 호환성

모든 대상은 arm64로 빌드합니다. 지원 여부는 기기 정보와 실제 하드웨어 응답을 기준으로 결정합니다.

| 기기 | 예상 동작 | 검증 범위 |
| --- | --- | --- |
| MacBook Pro · M4 Pro | 내장 배터리와 팬 감지 대상 | macOS 27.2.1에서 빌드와 내장 배터리 감지 확인. 이전 버전에서 충전 및 팬 동작 일부 확인 |
| 다른 M 시리즈 MacBook Pro | 지원되는 센서와 팬 제어 범위를 조회 | 다른 칩 실기 미검증 |
| M 시리즈 MacBook Air | Air로 식별되면 팬 제어와 헬퍼 설치 숨김 | 기기 정보 모의 테스트 |
| M 시리즈 Mac mini, iMac, Mac Studio, Mac Pro | 내장 배터리가 없으면 충전 관리 숨김. 외장 UPS 제외 | 데스크톱과 UPS 모의 테스트 |

- 팬 센서가 일시적으로 비어 있어도 사용자의 기능 설정을 변경하지 않습니다. 읽기 전용 센서에는 저장한 속도를 쓰지 않습니다.
- 배터리 개요와 메뉴 막대 카드의 색은 충전 중(초록), 어댑터 사용(주황), 헬퍼가 확인한 자동 방전(보라), 배터리 사용(파랑)을 나타냅니다.
- 배터리 상한은 30~100% 범위에서 설정하며 80% 미만은 명시적으로 허용해야 합니다. macOS와 펌웨어에 따라 적용되지 않을 수 있습니다. 충전 보류와 어댑터 차단은 별개입니다.
- [macOS 잔량 보정](https://support.apple.com/ko-kr/102338) 중에는 설정한 상한을 넘어 100%까지 충전될 수 있습니다. 자동 방전을 켜면 보정 상태가 남아 있어도 배터리가 완충을 보고하고 충전 중지가 10초 이상 확인된 뒤 상한으로 한 번 복귀합니다.
- **볼트 → 상한 초과 시 자동 방전**은 상한을 넘을 때 어댑터 공급을 일시 차단하고 상한에서 복구합니다. 앱을 실행해 두세요. 0.3.6 이상에서는 배터리 헬퍼 7 이상이 필요합니다.
- **클램쉘에서도 자동 방전**은 외장 화면이 활성화된 동안 화면 및 시스템 잠자기를 먼저 제한합니다. 덮개를 닫기 전부터 수동 잠자기도 제한될 수 있습니다. 덮개가 닫힌 상태에서 화면이 사라지거나 앱과의 통신이 끊기면 헬퍼가 어댑터 전원과 잠자기 설정을 복구합니다. 도크나 모니터에 따라 전환 중 화면이 꺼질 수 있습니다.
- 설정 전송 성공만으로 실제 충전 중지·재개를 판단하지 마세요. 온도 보호, 재충전 하한, 교정, 강제 방전은 기종별 검증이 필요한 실험 기능입니다. [배터리 제어 조사 기록](docs/battery-control.md)
- 비공개 macOS API와 기기별 SMC 인터페이스를 사용하는 기능은 OS 업데이트 후 달라질 수 있습니다. Intel Mac은 이 배포의 대상에 포함되지 않습니다.

## 개발과 검증

[프로젝트 구현 규칙](CONTRIBUTING.md)과 [구조 및 디버깅 가이드](docs/architecture.md)에서 기능별 진입점과 중단점, 상태 확인 순서를 볼 수 있습니다. Swift 패키지의 도메인과 실행 모듈은 실제 헬퍼 없이 테스트할 수 있습니다. Rust는 메뉴 배치, 전송 속도와 팬 목표 RPM을 계산합니다.

```bash
bash scripts/diagnose.sh
swift test --package-path Modules --scratch-path "$PWD/.build/modules"
bash scripts/verify.sh
bash scripts/build-info.sh
```

검증 스크립트는 디스플레이 모드 선택과 크기 제한, 메뉴 배치와 기기 감지, 충전 관찰, 팬 제어 및 복구, 임시 환경의 헬퍼 유지보수 테스트를 실행한 뒤 Debug와 Release를 빌드합니다. 실제 헬퍼를 교체하거나 하드웨어에 값을 쓰지 않습니다.

빌드 정보의 첫 줄은 소스와 리소스, 프로젝트 설정을 포함한 SHA-256입니다. 설정 화면의 소스 ID와 비교할 수 있습니다. Git 체크아웃에서는 커밋도 표시합니다. 타깃 파일을 추가하거나 빌드 구성을 바꿀 때는 `project.yml` 수정 후 `xcodegen generate`를 실행하세요.

[문제 제보](https://github.com/oxxultus/bettermac/issues)에는 Mac 모델과 칩, macOS 버전, 앱 버전, 재현 순서와 오류 문구를 적어 주세요. 개인 이메일, 기기 일련번호, 네트워크 이름, 서명 정보는 가려 주세요.

[외부 구성 요소 고지](THIRD_PARTY_NOTICES.md) · [안정성 검토 기록](docs/stability-review.md)
