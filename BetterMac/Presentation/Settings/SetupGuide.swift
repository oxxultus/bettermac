import SwiftUI

struct SetupGuide: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var look = MacLook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var selected = Set(Feature.configurable)
    @State private var notch = true

    private var steps: [Feature] {
        Feature.configurable.filter { !model.unsupportedFeatures.contains($0) } + [.appearance]
    }

    var body: some View {
        let feature = steps[step]
        let last = step == steps.count - 1
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Image(nsImage: look.image(look.icon)).resizable().frame(width: 38, height: 38)
                Text(model.needsSetup ? "BetterMac 시작하기" : "기능 안내").font(.headline)
                Spacer()
                Text("\(step + 1) / \(steps.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: Double(step + 1), total: Double(steps.count))
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: feature.symbol).font(.system(size: 33, weight: .medium))
                    .foregroundStyle(.tint).frame(height: 46)
                Text(guide(feature).0).font(.title.bold())
                Text(guide(feature).1).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 70, alignment: .topLeading)
                Divider()
                HStack {
                    Text(feature == .appearance ? "노치 사용" : "\(feature.title) 사용").font(.headline)
                    Spacer()
                    if model.needsSetup {
                        Toggle("사용하기", isOn: Binding(get: {
                            feature == .appearance ? notch : selected.contains(feature)
                        }, set: { value in
                            if feature == .appearance { notch = value }
                            else if value { selected.insert(feature) }
                            else { selected.remove(feature) }
                        })).labelsHidden().toggleStyle(.switch).accessibilityLabel("\(feature.title) 사용")
                    } else if feature == .appearance {
                        Toggle("노치 사용", isOn: $look.notch).toggleStyle(.switch).labelsHidden()
                    } else { FeatureSwitch(feature: feature) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.11)) }
            Text(model.needsSetup ? "설정을 마치면 선택한 기능이 켜집니다. 나중에 사이드바의 환경설정에서 바꿀 수 있습니다." : "스위치를 바꾸면 바로 적용됩니다.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if !model.needsSetup { Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction) }
                Spacer()
                if step > 0 { Button("이전") { step -= 1 } }
                Button(last ? (model.needsSetup ? "설정 완료" : "완료") : "다음") {
                    if !last { step += 1 }
                    else if model.needsSetup {
                        look.notch = notch
                        model.finishSetup(selected: selected)
                    } else { dismiss() }
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }.padding(26).frame(width: 530)
    }

    private func guide(_ feature: Feature) -> (String, String) {
        switch feature {
        case .battery: ("볼트 · 배터리 보호", "충전 상한을 정하고 상한을 넘으면 자동 방전을 선택할 수 있습니다. 충전 제어를 사용하려면 macOS에서 백그라운드 실행 승인이 필요할 수 있습니다.")
        case .turbine: ("터빈 · 팬과 온도", "온도와 팬 속도를 확인하고 자동 제어나 직접 지정한 속도를 사용합니다. 팬을 제어하려면 macOS의 백그라운드 실행 승인이 필요할 수 있습니다.")
        case .caffeine: ("졸피뎀 · 잠자기 방지", "타이머를 시작하면 설정한 시간 동안 Mac이 깨어 있습니다. 덮개를 닫아도 잠자기를 방지하는 옵션은 따로 켤 수 있습니다.")
        case .display: ("프리즘 · 화면 관리", "연결된 화면의 밝기와 해상도를 관리하고 지원되는 HiDPI 모드를 미리 봅니다. 이 단계를 켜도 현재 해상도는 바뀌지 않습니다.")
        case .network: ("네트워크 · 전송량과 속도", "현재 전송량을 Mac에서 확인합니다. 직접 속도 측정을 시작할 때만 Cloudflare와 약 45MB의 데이터를 주고받습니다.")
        case .conversion: ("파일 변환 · 사진", "사진을 선택하거나 끌어 놓고 JPEG, PNG, WebP로 저장합니다. 원본은 그대로 두며 변환을 위해 사진을 외부로 전송하지 않습니다.")
        case .appearance: ("모양과 노치", "화면 상단 중앙에 포인터를 올리면 눈이 나타납니다. 클릭한 뒤 기능을 선택하면 아래로 조작부가 펼쳐집니다. 모양과 노치에서 표시할 항목과 순서를 정하세요. 노치를 끄면 Dock에서 앱을 열 수 있습니다.")
        default: ("BetterMac", "")
        }
    }
}
