import SwiftUI

struct SleepPreventionMenu: View {
    @ObservedObject var model: AppModel
    var compact = false
    @State private var isHovering = false
    @State private var showsPicker = false
    @State private var showsCustomEditor = false
    @State private var customHours = "1"
    @State private var customMinutes = "0"

    private var parsedMinutes: Int? {
        guard let hours = Int(customHours), let minutes = Int(customMinutes),
              (0...24).contains(hours), (0...59).contains(minutes) else { return nil }
        let total = hours * 60 + minutes
        return (1...1440).contains(total) ? total : nil
    }

    private var configuredMinutes: Int? {
        guard model.preventSleep, let start = model.preventSleepStartedAt, let end = model.preventSleepUntil else { return nil }
        return Int((end.timeIntervalSince(start) / 60).rounded())
    }

    var body: some View {
        Button { showsPicker.toggle() } label: {
            if compact {
                HStack {
                    Image(systemName: "clock")
                    Text(model.preventSleep ? "시간 변경" : "시간 선택")
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.accentColor)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 30)
                .background(Color.accentColor.opacity(isHovering ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.22)) }
            } else {
                Label(model.preventSleep ? model.preventSleepStatus : "켜기", systemImage: model.preventSleep ? "pills.fill" : "pills")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5) }
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !compact, vertical: true)
        .accessibilityLabel("졸피뎀 타이머 시간 선택")
        .onHover { isHovering = $0 }
        .popover(isPresented: $showsPicker, arrowEdge: .trailing) {
            VStack(spacing: 14) {
                HStack {
                    if showsCustomEditor {
                        Button { showsCustomEditor = false } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(showsCustomEditor ? "사용자 지정" : "졸피뎀 타이머").font(.headline)
                        Text(showsCustomEditor ? "최대 24시간" : model.preventSleepStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "pills.fill").foregroundStyle(.tint)
                }
                Divider()

                if showsCustomEditor {
                    HStack(spacing: 16) {
                        compactDurationField("시간", text: $customHours)
                        compactDurationField("분", text: $customMinutes)
                    }
                    if parsedMinutes == nil {
                        Text("1분 이상, 최대 24시간까지 입력하세요.")
                            .font(.caption2).foregroundStyle(.red)
                    }
                    Button("적용") { applyCustomDuration() }
                        .buttonStyle(.borderedProminent)
                        .disabled(parsedMinutes == nil)
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(SleepPreventionDuration.allCases) { duration in
                            pickerButton(duration.title, symbol: duration.rawValue < 60 ? "timer" : "clock", active: configuredMinutes == duration.rawValue) {
                                model.startPreventSleep(minutes: duration.rawValue)
                                showsPicker = false
                            }
                        }
                        pickerButton("사용자 지정", symbol: "slider.horizontal.3", active: configuredMinutes.map { value in !SleepPreventionDuration.allCases.contains { $0.rawValue == value } } ?? false) {
                            showsCustomEditor = true
                        }
                    }
                    HStack(spacing: 8) {
                        pickerButton("항상 켜기", symbol: "infinity", active: model.preventSleep && model.preventSleepUntil == nil) {
                            model.startPreventSleep(minutes: nil)
                            showsPicker = false
                        }
                        pickerButton("끄기", symbol: "power", active: !model.preventSleep) {
                            model.stopPreventSleep()
                            showsPicker = false
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 300)
        }
    }

    private func pickerButton(_ title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: active ? "checkmark.circle.fill" : symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(active ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(active ? 0 : 0.7)) }
        }
        .buttonStyle(.plain)
    }

    private func compactDurationField(_ label: String, text: Binding<String>) -> some View {
        VStack(spacing: 5) {
            TextField("0", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.title3.monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 74)
                .onChange(of: text.wrappedValue) { _, value in text.wrappedValue = String(value.filter(\.isNumber).prefix(2)) }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func applyCustomDuration() {
        guard let parsedMinutes else { return }
        model.startPreventSleep(minutes: parsedMinutes)
        showsPicker = false
        showsCustomEditor = false
    }
}
