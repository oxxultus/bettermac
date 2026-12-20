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
| 헬퍼가 실행 중이지만 연결 미확인 | 설정 → 앱 관리에서 승인 상태를 보고 XPC 응답과 서명을 확인합니다. 구형 팬 헬퍼를 강제 종료하지 마세요. |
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
| 충전 상한 | [ChargeControl](../BetterMac/Presentation/Features/Volt/State/ChargeControl.swift) | [ChargePolicy](../Modules/Sources/BetterMacDomain/Battery/ChargePolicy.swift) → [ApplyChargePolicy](../Modules/Sources/BetterMacApplication/Battery/ApplyChargePolicy.swift) | [BatteryHelperClient](../BetterMac/Adapters/Battery/BatteryHelperClient.swift) → [배터리 데몬](../BetterMacBatteryHelper/BatteryPolicy.swift) |
| 실제 충전 확인 | [BatteryMonitoring](../BetterMac/Presentation/Features/Volt/State/BatteryMonitoring.swift) | [BatteryLimitObservation](../Modules/Sources/BetterMacDomain/Battery/BatteryLimitObservation.swift) | [MacBattery](../BetterMac/Adapters/Battery/MacBattery.swift) |
| 팬 | [FanControl](../BetterMac/Presentation/Features/Turbine/State/FanControl.swift) | [FanCommand](../Modules/Sources/BetterMacDomain/Fans/FanCommand.swift) → [ControlFans](../Modules/Sources/BetterMacApplication/Fans/ControlFans.swift) | [FanHelperClient](../BetterMac/Adapters/Fans/FanHelperClient.swift) → [팬 데몬](../BetterMacFanHelper/FanHelperService.swift) |
| 헬퍼 설치·해제 | [HelperManagement](../BetterMac/Presentation/State/Helpers/HelperManagement.swift) | [HelperPlan](../Modules/Sources/BetterMacDomain/Helpers/HelperPlan.swift) → [ManageHelpers](../Modules/Sources/BetterMacApplication/Helpers/ManageHelpers.swift) | [MacHelperRegistry](../BetterMac/Adapters/Helpers/MacHelperRegistry.swift) |
| 빠른 제어 표시·순서 | [미리보기](../BetterMac/Presentation/Appearance/AppearanceView.swift) | [QuickAccess](../BetterMac/Presentation/Notch/QuickAccess.swift) | [노치](../BetterMac/Presentation/Notch/NotchView.swift) |

디스플레이, 네트워크, 잠자기는 [기능별 상태](../BetterMac/Presentation/Features)에서, 로그인은 [앱 설정](../BetterMac/Presentation/State/AppPreferences.swift)에서 [각 macOS 구현](../BetterMac/Adapters)을 직접 호출합니다. 별도 실행 모듈은 충전·팬·헬퍼 관리에 적용했습니다. [Rust](../Core/lib.rs)는 실시간 전송 속도와 온도별 팬 목표치를 계산합니다. 실제 제어와 인증은 기존 Swift·Objective-C 경로에서 수행합니다.

## 사이드바 기능

[Feature](../BetterMac/Presentation/Features/Feature.swift)는 순서·이름·아이콘과 표시 규칙을 정의합니다. [FeatureDestination](../BetterMac/Presentation/Features/FeatureDestination.swift)은 화면을, [FeatureControl](../BetterMac/Presentation/Features/FeatureControl.swift)은 설정과 각 화면의 공통 스위치를 연결합니다. 각 폴더의 `Views`는 화면, `State`는 동작을 담당합니다. 저장 프로퍼티는 [AppModel](../BetterMac/Presentation/State/AppModel.swift)에서 공유합니다.

| 기능 | 폴더 | 저장 ID | 끌 때 처리 |
| --- | --- | --- | --- |
| 졸피뎀 | [Zolpidem](../BetterMac/Presentation/Features/Zolpidem) | `caffeine` | 타이머 종료, 잠자기 방지 해제 |
| 볼트 | [Volt](../BetterMac/Presentation/Features/Volt) | `battery` | 기본 충전 정책 복구 후 잔량·온도 수집 중지 |
| 터빈 | [Turbine](../BetterMac/Presentation/Features/Turbine) | `turbine` | 팬 자동 제어 복구 후 센서 조회 중지 |
| 프리즘 | [Prism](../BetterMac/Presentation/Features/Prism) | `display` | 미리보기 취소, 소프트웨어 디밍 해제, 화면 검색 중지 |
| 네트워크 | [Network](../BetterMac/Presentation/Features/Network) | `network` | 전송량 조회와 속도 측정 취소, Wi-Fi 상태 유지 |
| 파일 변환 | [Conversion](../BetterMac/Presentation/Features/Conversion) | `conversion` | 진행 중인 변환 취소, 이미 저장한 파일 유지 |

일반 설정 → 기능 관리에는 여섯 기능을 모두 표시하고 미지원 기종은 구분합니다. 끈 기능은 `DisabledFeatures`에 기록하며 개요·사이드바·노치에서 제외합니다. 해당 화면을 열고 있었다면 설정으로 이동합니다. 개요, 모양과 노치, 일반 설정은 항상 접근할 수 있습니다. 빠른 제어 순서, 충전 상한과 팬 설정은 별도로 보존합니다. 볼트와 터빈은 복구 실패 시 켜진 상태를 유지합니다. 헬퍼 등록과 업데이트 관리는 앱에서 공통으로 수행하며, 졸피뎀의 덮개 잠자기 방지는 볼트와 독립적으로 배터리 헬퍼를 사용합니다.

[첫 실행 안내](../BetterMac/Presentation/Settings/SetupGuide.swift)는 [기존 설정](../BetterMac/Adapters/Preferences/SetupPreferences.swift)을 먼저 확인합니다. 신규 사용자의 경우 설정 완료 시점에 선택을 저장하고 서비스와 헬퍼 등록을 시작합니다. [노치](../BetterMac/Presentation/Notch)는 화면 상단의 작은 패널에서 포인터와 파일 놓기를 처리합니다. 빠른 제어는 활성화된 기능에서 사용자가 숨긴 항목을 제외합니다. 표시 순서와 숨김 상태는 `NotchOrder`와 `NotchHidden`에 저장하고 과거의 `MenuBarItems`와 `MenuBarCardWidths`는 수정하지 않습니다. 미리보기와 실제 노치는 [NotchTile](../BetterMac/Presentation/Notch/NotchTile.swift)을 공유합니다. [세부 제어](../BetterMac/Presentation/Notch/Controls/NotchDisclosure.swift)는 포인터가 머물거나 사용자가 버튼을 누르면 펼쳐집니다. 노치를 끄면 Dock에 앱을 표시하고 노치를 다시 켜면 기존 Dock 설정을 복원합니다.

## 파일 변환

노치와 사이드바는 [FileConversion](../BetterMac/Presentation/Features/Conversion/State/FileConversion.swift)을 공유합니다. [FileSelection](../BetterMac/Adapters/Conversion/ConversionFiles.swift)이 입력 조합을 분류하고 [PhotoEncoder](../BetterMac/Adapters/Conversion/PhotoEncoder.swift)와 [PDFExporter](../BetterMac/Adapters/Conversion/PDFExporter.swift)가 백그라운드에서 저장합니다. 텍스트·RTF·ODT는 [DocumentRenderer](../BetterMac/Adapters/Conversion/DocumentRenderer.swift)가 그립니다. 사진과 PDF의 OCR은 Vision을 사용합니다.

[NativeDocument](../BetterMac/Adapters/Conversion/NativeDocument.swift)는 파일별로 Word·Excel·PowerPoint를 찾습니다. 자동 모드에서 해당 앱이 있으면 임시 사본을 열고 PDF로 내보냅니다. 단일 문서는 원본 앱의 PDF를 그대로 이동합니다. 앱이 없으면 DOCX·XLSX·PPTX는 내장 엔진을 사용합니다. 원본 앱이 실패하면 사용자가 실패분만 내장 엔진으로 재시도합니다. DOC·XLS·PPT는 원본 앱이 필요합니다. HWP·HWPX는 항상 내장 엔진을 사용합니다.

[Core/Files](../Core/Files)는 office2pdf, rhwp, ZIP을 묶은 일반 사용자 권한의 단기 프로세스입니다. XPC 서비스나 시작 항목으로 등록하지 않습니다. [빌드 스크립트](../scripts/build-files.sh)가 Cargo.lock 기준으로 빌드하고 앱에 넣습니다. [FileTools](../BetterMac/Adapters/Conversion/FileTools.swift)가 임시 위치에서 완료된 결과만 게시합니다. 내장 엔진은 취소 시 종료하며 외부 Office 앱은 임시 사본을 닫을 때까지 기다립니다.

준비 중 취소하면 선택을 비웁니다. 실행 중 취소하면 작성 중인 임시 PDF를 정리하고 이미 저장한 파일은 유지합니다. Debug 빌드 후 `bash scripts/verify-conversion.sh`로 회전, 크기, 문서 페이지, 혼합 병합, 취소와 덮어쓰기 방지를 확인합니다.

## Xcode에서 한 기능만 확인하기

1. 실제 장치 없이 확인하려면 Xcode로 `Modules/Package.swift`를 엽니다. [UseCaseTests](../Modules/Tests/BetterMacTests/UseCaseTests.swift)의 테스트 이름 옆 실행 버튼을 누릅니다. 테스트용 포트가 호출 순서와 값을 기록합니다.
2. 충전은 `ApplyChargePolicy.execute`의 `policy.upper`, `nativeLimit`, `Outcome`을 봅니다. 예를 들어 65%를 허용하면 `upper == 65`, `nativeLimit == nil`입니다. `submitted`는 요청 전달을 의미합니다. 실제 결과는 `BatteryLimitObservation.observe`에서 별도로 확인합니다.
3. 팬은 `ControlFans.apply`에서 인덱스와 RPM을, 설치는 `ManageHelpers.execute`에서 대상과 사전 검증 결과를 확인합니다. 승인 대기, 실행 중, XPC 응답, 하드웨어 반영은 각각 구분합니다.
4. 앱 전체는 `BetterMac.xcodeproj`의 BetterMac 스킴으로 빌드합니다. 배포 앱과 디버그 앱을 동시에 실행하면 같은 환경설정과 헬퍼에 접근할 수 있습니다. 정책만 수정할 때는 패키지 테스트를 먼저 사용하세요.

앱 화면은 [Features](../BetterMac/Presentation/Features), [Notch](../BetterMac/Presentation/Notch), [Settings](../BetterMac/Presentation/Settings)에 있습니다. 앱 파일이나 타깃을 추가하면 `project.yml`과 `xcodegen generate` 결과를 함께 반영합니다. 패키지 내부 파일은 SwiftPM이 자동으로 찾습니다. 전체 검증은 `bash scripts/verify.sh`입니다.

[배터리 제어 기록](battery-control.md) · [헬퍼 교체와 복구](helper-build-isolation.md) · [팬 안전 점검](fan-lifecycle.md)
