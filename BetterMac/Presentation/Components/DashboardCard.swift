import SwiftUI

struct DashboardCard<Content: View>: View {
    let title: String
    let symbol: String
    let minimumHeight: CGFloat
    let isEnabled: Binding<Bool>?
    let helpText: String?
    let actionTitle: String?
    let actionSymbol: String?
    let actionDisabled: Bool
    let action: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(title: String, symbol: String, minimumHeight: CGFloat = 220, isEnabled: Binding<Bool>? = nil, helpText: String? = nil, actionTitle: String? = nil, actionSymbol: String? = nil, actionDisabled: Bool = false, action: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.minimumHeight = minimumHeight
        self.isEnabled = isEnabled
        self.helpText = helpText
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionDisabled = actionDisabled
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 9) {
                    Image(systemName: symbol)
                        .foregroundStyle(.tint)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                    Text(title).font(.headline)
                }
                if let helpText {
                    InfoTip(helpText)
                }
                Spacer()
                if let actionTitle, let action {
                    Button(action: action) {
                        Label(actionTitle, systemImage: actionSymbol ?? "arrow.right")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .foregroundStyle(.white)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .disabled(actionDisabled)
                    .opacity(actionDisabled ? 0.5 : 1)
                }
                if let isEnabled {
                    Toggle("", isOn: isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("\(title) 사용")
                }
            }
            Divider()
            content
                .opacity(isEnabled?.wrappedValue == false ? 0.62 : 1)
                .disabled(isEnabled?.wrappedValue == false)
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(16)
        .background(scheme == .dark ? Color(rgb: 0x191A1E) : .white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(contrast == .increased ? 0.32 : 0.1))
        }
    }
}

struct InfoTip: View {
    let text: String
    @State private var isPresented = false

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(text)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
        .accessibilityLabel("기능 설명")
        .accessibilityHint(text)
    }
}
