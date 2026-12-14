<div align="center">
  <img src="docs/assets/icon.png" width="88" alt="">
  <h1>BetterMac</h1>
  <p><strong>자주 쓰는 맥 설정을 메뉴 막대 한곳에.</strong><br>
  밝기와 음량, 배터리, 팬, 네트워크, 잠자기 방지를 원하는 순서로 배치하세요.</p>
  <p><a href="https://oxxultus.github.io/bettermac/">제품 소개</a> · <a href="https://github.com/oxxultus/bettermac/releases/tag/v0.3.1">v0.3.1 소스</a> · <a href="#install">빌드 방법</a> · <a href="#compatibility">호환성</a> · <a href="https://github.com/oxxultus/bettermac/issues">문제 제보</a></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/compact.png">
    <img src="docs/assets/popup.png" alt="BetterMac 메뉴 막대에서 배터리와 팬 상태, 밝기, 잠자기 타이머, 네트워크 속도, 음량을 확인하는 화면" width="660">
  </picture>
  <p><sub>실제 앱에 예시 데이터를 표시한 화면입니다. 기종과 헬퍼 설치 여부에 따라 보이는 카드가 달라집니다.</sub></p>
</div>

**Apple Silicon · macOS 14 이상 · SwiftUI · 한국어**

BetterMac은 소스 코드로 배포합니다. Xcode에서 직접 빌드할 수 있으며, 공증된 앱이나 설치 패키지는 아직 제공하지 않습니다. 기본 기능에는 관리자 권한이 필요하지 않습니다.

> 현재 `main`은 0.3.6 개발판입니다. 네이티브 HiDPI를 사용하려면 아래 Git 명령으로 최신 코드를 빌드하세요. v0.3.1 소스 ZIP에는 이 기능이 없습니다.

## 주요 기능

| 기능 | 할 수 있는 일 |
| --- | --- |
| 메뉴 막대 | 편집 모드에서 카드를 끌어 순서 변경, 너비를 1칸 또는 2칸으로 지정, 숨긴 카드의 설정 보존 |
| 배터리 · 볼트 | 잔량, 온도, 사이클, 충전 추이 확인. 지원되는 헬퍼로 충전 상한 설정 |
| 팬 · 터빈 | 온도와 팬별 RPM 확인. 제어가 지원되면 자동, 저소음, 균형, 최대, 사용자 프리셋과 온도별 속도 사용 |
| 디스플레이 · 프리즘 | 화면별 밝기, HiDPI와 일반 해상도, 주사율 선택. 외장 모니터 밝기는 DDC와 연결 방식에 따라 제한 |
| 오디오 | 출력 장치 전환, 음량 조절, 음소거 |
| 네트워크 | 실시간 전송량과 인터넷 속도 측정 결과를 구분해 표시. 속도 측정은 외부 통신과 데이터 사용이 발생하며 취소 가능 |
| 잠자기 방지 · 졸피뎀 | 프리셋, 최대 24시간 타이머, 직접 중지할 때까지 무기한 유지 |

<details>
<summary>카드 배치와 너비를 바꾸는 화면 보기</summary>
<p align="center"><img src="docs/assets/editing.png" alt="편집 모드에서 카드별 1열과 2열을 선택하는 화면" width="620"></p>
</details>

<a id="install"></a>
## Mac에서 실행하기

Apple Silicon Mac에 Xcode를 설치하고 한 번 실행해 초기 설정을 마칩니다. 프로젝트 파일이 포함되어 있어 XcodeGen은 일반 빌드에 필요하지 않습니다.

```bash
git clone https://github.com/oxxultus/bettermac.git
cd bettermac
bash scripts/build-mac.sh && open .build/Build/Products/Release/BetterMac.app
```

[소스 ZIP](https://github.com/oxxultus/bettermac/releases/download/v0.3.1/BetterMac-0.3.1-source.zip)을 받았다면 압축을 푼 폴더에서 마지막 줄만 실행하세요. 빌드가 끝나면 메뉴 막대에서 BetterMac 아이콘을 찾으세요. Xcode에서 직접 실행하려면 `BetterMac.xcodeproj`를 열고 **BetterMac → My Mac**을 선택합니다.

기본 빌드는 앱과 내장 헬퍼의 arm64 아키텍처, 로컬 서명을 검사합니다. 화면과 오디오, 네트워크, 잠자기 방지, 배터리 정보부터 사용할 수 있습니다. 팀 서명이 없는 빌드에서는 관리자 헬퍼를 설치할 수 없습니다.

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

충전 제어와 팬 센서 접근에는 각각 별도의 헬퍼가 필요합니다. 지원되는 기종에서 필요한 것만 설치하세요. 앱과 두 헬퍼는 같은 Apple 개발팀으로 서명해야 합니다.

1. 키체인에 유효한 **Apple Development** 또는 **Developer ID Application** 인증서가 있으면 아래 명령을 실행하세요. 인증서가 하나면 자동으로 선택합니다.

   ```bash
   bash scripts/local-release.sh
   ```

   여러 개라면 첫 명령으로 목록을 확인하고, 두 번째 명령의 꺾쇠 부분을 사용할 인증서의 SHA-1 값으로 교체하세요.

   ```bash
   security find-identity -v -p codesigning
   SIGN_IDENTITY="<인증서 SHA-1>" bash scripts/local-release.sh
   ```

2. 기본 빌드를 종료하고, 마지막 줄에 출력된 경로의 서명된 앱을 실행하세요. 계속 사용할 경우 해당 앱을 응용 프로그램 폴더에 복사해 두세요.
3. **볼트** 또는 **터빈** 상단에서 **설치**를 누르고 macOS 관리자 승인을 완료하세요. 연결 상태와 실제 센서 값을 확인한 다음 제어를 사용하세요.

**업데이트** 시 기존 앱을 종료하고 같은 팀으로 빌드한 새 앱을 실행하세요. 배터리와 팬 헬퍼의 업데이트는 각각 표시됩니다. 같은 버전을 다시 설치하려면 **관리 → 재설치**를 선택하세요.

**삭제** 시 앱을 지우기 전에 설치한 헬퍼 각각에서 **관리 → 제거**를 실행하세요. 충전과 팬 제어를 macOS에 반환하는 과정에서 오류가 나면 앱을 유지하고 메시지를 확인하세요. 이전 팬 헬퍼의 센서 연결 누적 경고가 표시되면 교체를 강행하지 마세요. [팬 복구 기록](docs/fan-lifecycle.md)과 [헬퍼 업데이트 구조](docs/helper-build-isolation.md)를 참고하세요.

이 스크립트는 로컬 실행용입니다. 외부 배포에 필요한 [Developer ID 서명](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)과 [Apple 공증](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)은 별도 절차입니다. SIP나 Gatekeeper 설정을 변경할 필요가 없습니다.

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

```bash
bash scripts/verify.sh
bash scripts/build-info.sh
```

검증 스크립트는 디스플레이 모드 선택과 크기 제한, 메뉴 배치와 기기 감지, 충전 관찰, 팬 제어 및 복구, 임시 환경의 헬퍼 유지보수 테스트를 실행한 뒤 Debug와 Release를 빌드합니다. 실제 헬퍼를 교체하거나 하드웨어에 값을 쓰지 않습니다.

빌드 정보의 첫 줄은 소스와 리소스, 프로젝트 설정을 포함한 SHA-256입니다. 설정 화면의 소스 ID와 비교할 수 있습니다. Git 체크아웃에서는 커밋도 표시합니다. 타깃 파일을 추가하거나 빌드 구성을 바꿀 때는 `project.yml` 수정 후 `xcodegen generate`를 실행하세요.

[문제 제보](https://github.com/oxxultus/bettermac/issues)에는 Mac 모델과 칩, macOS 버전, 앱 버전, 재현 순서와 오류 문구를 적어 주세요. 개인 이메일, 기기 일련번호, 네트워크 이름, 서명 정보는 가려 주세요.

[외부 구성 요소 고지](THIRD_PARTY_NOTICES.md) · [안정성 검토 기록](docs/stability-review.md)
