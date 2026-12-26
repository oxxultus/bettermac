import SwiftUI

/// A read-only face shared by the live panel and the layout editor.
struct NotchTile: View {
    let feature: Feature
    @ObservedObject var conversion: FileConversion
    var selected = false
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var look = MacLook.shared

    private var reading: (symbol: String, value: String, tint: Color, lit: Bool) {
        switch feature {
        case .battery:
            let known = model.batteryPowerState != .unknown
            let value = known ? "\(model.batteryLevel)% \(model.batteryPowerStatus)" : "확인 중"
            return ("battery.75percent", value, model.batteryPowerState.color, known)
        case .turbine:
            let rpm = model.fanHelperResponsive ? model.fans.map(\.currentRPM).max() : nil
            return ("fan", rpm.map { "\($0.formatted()) RPM" } ?? "확인 중", .teal, (rpm ?? 0) > 0)
        case .caffeine:
            return ("cup.and.saucer", model.preventSleep ? "켜짐" : "꺼짐", .indigo, model.preventSleep)
        case .display:
            let online = model.displayID != 0
            return ("sun.max", online ? "\(Int(model.brightness.rounded()))%" : "연결 대기", .orange, online && model.brightness > 0)
        case .network:
            let name = model.ethernetConnected && model.wifiRate == 0 ? model.ethernetName : model.networkName
            return ("network", model.isTestingSpeed ? "측정 중" : name, .green,
                    model.ethernetConnected || (model.wifiEnabled && model.wifiRate > 0))
        case .conversion:
            let value = switch conversion.stage {
            case .empty: "파일 선택"
            case .ready: "\(conversion.files.count)개 준비됨"
            case .running: "변환 중"
            case .finished: "결과 보기"
            }
            return ("doc.badge.arrow.up", value, look.tint, conversion.stage == .running)
        default: return (feature.symbol, "", look.tint, false)
        }
    }

    var body: some View {
        let info = reading
        let color = info.lit ? scheme.notchTint(info.tint) : Color.secondary
        let accent = scheme.notchTint(look.tint)
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let neutral = scheme == .light ? Color.white : Color(rgb: 0x15171D)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                color
                    .frame(width: 31, height: 31)
                    .mask { Image(systemName: info.symbol).font(.system(size: 16, weight: .medium)) }
                    .background(info.lit ? info.tint.opacity(0.13) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10))
                Spacer(minLength: 0)
                Circle().fill(info.lit ? color : .clear)
                    .overlay { Circle().strokeBorder(color.opacity(0.75), lineWidth: 1) }
                    .frame(width: 7, height: 7)
                    .padding(.top, 2)
            }
            Spacer(minLength: 5)
            Text(feature.quickTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(info.value)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1).truncationMode(.middle)
                .padding(.top, 5).help(info.value)
        }
        .padding(12)
        .frame(maxWidth: .infinity).frame(height: 106)
        .background(accent.opacity(selected ? 0.105 : 0), in: shape)
        .background(neutral, in: shape)
        .overlay { shape.strokeBorder(selected ? accent : Color.primary.opacity(0.10)) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.quickTitle), \(info.value)")
        .accessibilityValue(info.lit ? "표시등 켜짐" : "표시등 꺼짐")
    }
}
