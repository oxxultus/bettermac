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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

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
        .background(Color(nsColor: .textBackgroundColor).opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(isHovering ? Color.accentColor.opacity(0.38) : Color(nsColor: .separatorColor).opacity(0.9), lineWidth: 1)
        }
        .shadow(color: .black.opacity(isHovering ? 0.16 : 0.12), radius: isHovering ? 9 : 4, y: isHovering ? 4 : 2)
        .scaleEffect(isHovering && !reduceMotion ? 1.002 : 1)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                isHovering = hovering
            }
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
