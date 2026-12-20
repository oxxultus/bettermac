# BetterMac 구조와 디버깅

## 먼저 확인할 것

저장소 루트에서 다음 명령을 실행합니다. 관리자 권한이나 헬퍼 설치가 필요하지 않습니다.

```bash
bash scripts/diagnose.sh
swift test --package-path Modules --scratch-path "$PWD/.build/modules"
```

[진단 스크립트](../scripts/diagnose.sh)는 응용 프로그램 폴더의 버전과 소스 ID, 저장된 충전 상한, macOS의 전원 상태, 두 헬퍼의 실행 위치와 PID를 읽습니다. `app`, `battery`, `fans`, `helpers` 중 하나를 인수로 주면 그 부분만 출력합니다. 진단은 XPC 요청을 보내거나 하드웨어를 변경하지 않습니다. 팬 RPM과 연결 응답은 앱의 터빈에서 확인하세요.

| 관찰한 현상 | 다음 확인 |
| --- | --- |
| 설치 소스와 작업 소스가 다름 | 설정의 소스 ID와 `bash scripts/build-info.sh` 첫 줄을 비교합니다. Git 커밋이 달라도 빌드 입력은 같을 수 있습니다. |
| 저장 상한 두 개가 다름 | 볼트가 켜져 있는지, 헬퍼가 승인됐는지, 교정 중인지 확인합니다. |
| 두 상한이 같지만 계속 충전됨 | 전류와 전원 연결을 확인하고 볼트의 관측 메시지를 봅니다. macOS 잔량 보정 여부도 확인합니다. 정책 파일만으로 제어 성공을 판단할 수 없습니다. |
| 헬퍼가 실행 중이지만 연결 미확인 | 설정 → 헬퍼 관리에서 승인 상태를 보고 XPC 응답과 서명을 확인합니다. 구형 팬 헬퍼를 강제 종료하지 마세요. |
| 팬에 RPM만 표시됨 | 팬별 `controllable` 값과 센서 응답을 확인합니다. 읽기 전용 기종은 제어를 숨깁니다. |

## 의존성 방향

[Swift 패키지](../Modules/Package.swift)가 두 모듈의 경계를 정의합니다. 앱은 둘을 사용하고 위젯은 도메인만 사용합니다. 두 모듈에는 SwiftUI, IOKit, ServiceManagement, XPC 연결이 없습니다.

```text
BetterMac/Presentation       화면과 입력, 관측 상태
           ↓
BetterMacApplication         실행 순서와 출력 포트 → BetterMacDomain  정책과 값
           ↑
BetterMac/Adapters           포트 구현 → PowerUI, XPC, launchd
BetterMac/Composition        화면, 실행 로직, 구현체를 조립
```

[AppServices](../BetterMac/Composition/AppServices.swift)가 실제 구현을 연결합니다. [출력 포트](../Modules/Sources/BetterMacApplication/Ports)에는 제어에 필요한 동작을 정의합니다. 앱 전용 [연결 인터페이스](../BetterMac/Ports/HelperConnections.swift)는 상태 조회, 연결 초기화, 승인 화면을 담당합니다. [AppModel](../BetterMac/Presentation/State/AppModel.swift)은 화면이 공유하는 상태와 초기화를 보관합니다. 기능별 이벤트 처리는 같은 폴더의 확장에 있습니다.

| 기능 | 시작점 | 정책과 실행 | macOS 접점 |
| --- | --- | --- | --- |
| 충전 상한 | [ChargeControl](../BetterMac/Presentation/State/Battery/ChargeControl.swift) | [ChargePolicy](../Modules/Sources/BetterMacDomain/Battery/ChargePolicy.swift) → [ApplyChargePolicy](../Modules/Sources/BetterMacApplication/Battery/ApplyChargePolicy.swift) | [BatteryHelperClient](../BetterMac/Adapters/Battery/BatteryHelperClient.swift) → [배터리 데몬](../BetterMacBatteryHelper/BatteryPolicy.swift) |
| 실제 충전 확인 | [Refresh](../BetterMac/Presentation/State/Refresh.swift) | [BatteryLimitObservation](../Modules/Sources/BetterMacDomain/Battery/BatteryLimitObservation.swift) | [MacBattery](../BetterMac/Adapters/Battery/MacBattery.swift) |
| 팬 | [FanControl](../BetterMac/Presentation/State/Fans/FanControl.swift) | [FanCommand](../Modules/Sources/BetterMacDomain/Fans/FanCommand.swift) → [ControlFans](../Modules/Sources/BetterMacApplication/Fans/ControlFans.swift) | [FanHelperClient](../BetterMac/Adapters/Fans/FanHelperClient.swift) → [팬 데몬](../BetterMacFanHelper/FanHelperService.swift) |
| 헬퍼 설치·해제 | [HelperManagement](../BetterMac/Presentation/State/Helpers/HelperManagement.swift) | [HelperPlan](../Modules/Sources/BetterMacDomain/Helpers/HelperPlan.swift) → [ManageHelpers](../Modules/Sources/BetterMacApplication/Helpers/ManageHelpers.swift) | [MacHelperRegistry](../BetterMac/Adapters/Helpers/MacHelperRegistry.swift) |
| 카드 순서·너비 | [MenuBarView](../BetterMac/Presentation/MenuBar/MenuBarView.swift) | [MenuBarConfiguration](../BetterMac/Presentation/MenuBar/MenuBarConfiguration.swift) | [Rust 계산](../Core/lib.rs) |

디스플레이, 네트워크, 잠자기, 로그인은 [기능별 상태](../BetterMac/Presentation/State)에서 [각 macOS 구현](../BetterMac/Adapters)을 직접 호출합니다. 별도 실행 모듈은 충전·팬·헬퍼 관리에 적용했습니다. [Rust](../Core/lib.rs)는 카드 배치, 실시간 전송 속도, 온도별 팬 목표치만 계산합니다. 실제 제어와 인증은 기존 Swift·Objective-C 경로에서 수행합니다.

## Xcode에서 한 기능만 확인하기

1. 실제 장치 없이 확인하려면 Xcode로 `Modules/Package.swift`를 엽니다. [UseCaseTests](../Modules/Tests/BetterMacTests/UseCaseTests.swift)의 테스트 이름 옆 실행 버튼을 누릅니다. 테스트용 포트가 호출 순서와 값을 기록합니다.
2. 충전은 `ApplyChargePolicy.execute`의 `policy.upper`, `nativeLimit`, `Outcome`을 봅니다. 예를 들어 65%를 허용하면 `upper == 65`, `nativeLimit == nil`입니다. `submitted`는 요청 전달을 의미합니다. 실제 결과는 `BatteryLimitObservation.observe`에서 별도로 확인합니다.
3. 팬은 `ControlFans.apply`에서 인덱스와 RPM을, 설치는 `ManageHelpers.execute`에서 대상과 사전 검증 결과를 확인합니다. 승인 대기, 실행 중, XPC 응답, 하드웨어 반영은 각각 구분합니다.
4. 앱 전체는 `BetterMac.xcodeproj`의 BetterMac 스킴으로 빌드합니다. 배포 앱과 디버그 앱을 동시에 실행하면 같은 환경설정과 헬퍼에 접근할 수 있습니다. 정책만 수정할 때는 패키지 테스트를 먼저 사용하세요.

앱 화면은 [Features](../BetterMac/Presentation/Features), [MenuBar](../BetterMac/Presentation/MenuBar), [Settings](../BetterMac/Presentation/Settings)에 있습니다. 앱 파일이나 타깃을 추가하면 `project.yml`과 `xcodegen generate` 결과를 함께 반영합니다. 패키지 내부 파일은 SwiftPM이 자동으로 찾습니다. 전체 검증은 `bash scripts/verify.sh`입니다.

[배터리 제어 기록](battery-control.md) · [헬퍼 교체와 복구](helper-build-isolation.md) · [팬 안전 점검](fan-lifecycle.md)
