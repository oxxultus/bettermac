import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: NotchController
    @ObservedObject private var look = MacLook.shared
    @State private var isEditing = false
    @State private var draggedItem: MenuBarItem?
    @State private var lastDropTarget: MenuBarItem?
    @State private var previewWidths: [String: Int] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visibleItems: [MenuBarItem] { model.visibleMenuBarItems }

    private func span(_ item: MenuBarItem) -> Int {
        previewWidths[item.rawValue] ?? model.menuBarWidth(item)
    }

    private func endEditing() {
        isEditing = false
        draggedItem = nil
        lastDropTarget = nil
        previewWidths.removeAll()
    }

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var available: [MenuBarItem] {
        MenuBarItem.allCases.visible(disabled: model.hiddenFeatures,
                                     showChargeLimit: model.batteryProtection && model.chargeEnforcementAvailable)
    }

    private func open(_ feature: Feature) {
        endEditing()
        controller.open(feature)
    }

    var body: some View {
        let items = visibleItems
        let layout = SummaryPackedLayout(spans: items.map(span))
        let popupWidth = layout.panelWidth
        let height = min(max(176, layout.height), controller.cardHeightLimit)
        VStack(spacing: 0) {
            toolbar(popupWidth: popupWidth)
            if items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.grid.2x2").font(.largeTitle).foregroundStyle(.secondary)
                    Text("표시할 제어 항목이 없습니다").font(.headline)
                    Button("앱 설정 열기") { open(.appSettings) }
                }
                .frame(maxWidth: .infinity, minHeight: 176)
                .summarySurface()
            } else {
                ScrollView {
                    layout {
                        ForEach(items) { item in editableCard(item) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !isEditing, layout.hasTrailingSpace {
                            shortcuts.frame(width: layout.columnWidth(for: popupWidth - 28), height: layout.rowHeight)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: items)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: layout.grid.cells)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: height)
            }
            Divider().padding(.top, 10)
            HStack(spacing: 18) {
                if isEditing {
                    Text("카드를 끌어 이동하고 1열 또는 2열을 선택하세요.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Button { open(.appSettings) } label: { Label("설정", systemImage: "gearshape") }
                    Spacer()
                    AppUpdateButton()
                }
            }.buttonStyle(.plain).padding(.horizontal, 6).frame(height: 36)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: popupWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
            else { Rectangle().fill(.ultraThinMaterial) }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { controller.fitTools($0) }
        .onChange(of: items, initial: true) { _, items in
            if controller.mode == .summary { model.presentedControls = Set(items.map(\.feature)) }
            if items.isEmpty || draggedItem.map({ !items.contains($0) }) == true { endEditing() }
        }
        .onDisappear { endEditing() }
        .onKeyPress(.escape) {
            if isEditing { endEditing() } else { controller.close() }
            return .handled
        }
    }

    // The shortcuts occupy unused space only. They never participate in persistence or dragging.
    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("바로가기").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.leading, 8).padding(.bottom, 2)
            shortcut("전체 개요", "square.grid.2x2") { open(.overview) }
            shortcut("앱 설정", "gearshape") { open(.appSettings) }
            shortcut("노치 카드 편집", "rectangle.3.group") { isEditing = true }
        }
        .padding(.horizontal, 10)
    }

    private func shortcut(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 16)
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            .font(.callout.weight(.medium)).padding(.horizontal, 10).frame(height: 34)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func toolbar(popupWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            if isEditing {
                Text("노치 카드 편집").font(.headline)
                if popupWidth > 500 {
                    Text("화살표를 끌어 카드 너비 조절").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    ForEach(available) { item in
                        let included = model.menuBarItems.contains(item)
                        Toggle(isOn: Binding(
                            get: { model.menuBarItems.contains(item) },
                            set: { show in
                                if show && !included { model.menuBarItems.append(item) }
                                if !show && visibleItems.count > 1 { model.menuBarItems.removeAll { $0 == item } }
                            }
                        )) { Label(item.title, systemImage: item.symbol) }
                        .disabled(included && visibleItems.count == 1)
                    }
                } label: { Label("표시 항목", systemImage: "list.bullet") }
                .fixedSize()
                Button("완료", action: endEditing)
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button { controller.show(.tools) } label: {
                    Image(systemName: "chevron.left").frame(width: 22, height: 26)
                }.help("빠른 제어로 돌아가기").accessibilityLabel("빠른 제어로 돌아가기")
                Button { open(.overview) } label: {
                    HStack(spacing: 9) {
                        if popupWidth > 440 { RobotEyes(expression: .awake, size: 6, tint: look.tint).frame(width: 28) }
                        Text("BetterMac").font(.system(size: 17, weight: .bold, design: .rounded))
                    }.contentShape(Rectangle())
                }
                .help("BetterMac 개요 열기").accessibilityLabel("BetterMac 개요 열기")
                Spacer(minLength: 2)
                Button { isEditing = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "pencil")
                        if popupWidth > 440 { Text("편집") }
                    }
                    .font(.callout.weight(.medium)).padding(.horizontal, 9).frame(height: 28)
                    .background(.primary.opacity(0.07), in: Capsule())
                }
                .disabled(visibleItems.isEmpty)
                .accessibilityLabel("노치 카드 편집")
                Button { controller.pinned.toggle() } label: {
                    Image(systemName: controller.pinned ? "pin.fill" : "pin").frame(width: 24, height: 26)
                }
                .accessibilityLabel(controller.pinned ? "고정 해제" : "노치 고정")
                .help(controller.pinned ? "고정 해제" : "노치 고정")
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power").frame(width: 24, height: 26).contentShape(Rectangle())
                }
                .disabled(model.helperBatchStage != nil)
                .help("BetterMac 종료").accessibilityLabel("BetterMac 종료")
                Button { controller.close() } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 26).contentShape(Rectangle())
                }.help("노치 접기").accessibilityLabel("노치 접기")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .frame(height: 58)
    }

    private func editableCard(_ item: MenuBarItem) -> some View {
        card(item)
            .disabled(isEditing)
            .allowsHitTesting(!isEditing)
            .accessibilityHidden(isEditing)
            .frame(maxWidth: .infinity)
            .overlay {
                if isEditing {
                    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                        .overlay { shape.strokeBorder(Color.accentColor.opacity(0.38)) }
                        .overlay {
                            VStack(spacing: 9) {
                                Capsule().fill(.tertiary).frame(width: 30, height: 4)
                                Image(systemName: item.symbol)
                                    .font(.system(size: 23, weight: .medium))
                                    .foregroundStyle(.tint).frame(height: 32)
                                Text(item.title).font(.headline)
                                Text("드래그하여 이동").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.bottom, 46)
                            .allowsHitTesting(false)
                        }
                        .contentShape(shape)
                        .onDrag {
                            draggedItem = item
                            lastDropTarget = nil
                            return NSItemProvider(object: item.rawValue as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: SummaryCardDropDelegate(active: draggedItem != nil, entered: {
                            guard let source = draggedItem, source != item, lastDropTarget != item,
                                  let from = model.menuBarItems.firstIndex(of: source),
                                  let to = model.menuBarItems.firstIndex(of: item) else { return }
                            lastDropTarget = item
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                model.menuBarItems.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                            }
                        }, ended: {
                            draggedItem = nil
                            lastDropTarget = nil
                        }))
                        .accessibilityLabel("\(item.title) 이동")
                        .accessibilityAction(named: "앞으로 이동") { model.moveMenuBarItem(item, by: -1) }
                        .accessibilityAction(named: "뒤로 이동") { model.moveMenuBarItem(item, by: 1) }
                }
            }
            .overlay(alignment: .bottom) {
                if isEditing { editControls(item).padding(.bottom, 14) }
            }
    }

    private func editControls(_ item: MenuBarItem) -> some View {
        HStack(spacing: 5) {
            Button { model.moveMenuBarItem(item, by: -1) } label: { Image(systemName: "chevron.left") }
                .disabled(item == visibleItems.first).accessibilityLabel("\(item.title) 앞으로 이동")
            Button { model.moveMenuBarItem(item, by: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(item == visibleItems.last).accessibilityLabel("\(item.title) 뒤로 이동")
            Picker("카드 너비", selection: Binding(get: { span(item) }, set: { model.menuBarWidths[item.rawValue] = $0 })) {
                Text("1열").tag(1)
                Text("2열").tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 80)
            .accessibilityLabel("\(item.title) 너비")
            Image(systemName: "arrow.left.and.right")
                .font(.caption.weight(.bold)).foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { value in
                        let delta = value.translation.width
                        previewWidths[item.rawValue] = abs(delta) > 24 ? (delta > 0 ? 2 : 1) : nil
                    }
                    .onEnded { _ in
                        if let width = previewWidths.removeValue(forKey: item.rawValue) {
                            model.menuBarWidths[item.rawValue] = width
                        }
                    })
                .accessibilityHidden(true)
                .help("오른쪽으로 당겨 2열, 왼쪽으로 당겨 1열")
        }
        .controlSize(.small)
    }


    @ViewBuilder private func card(_ item: MenuBarItem) -> some View {
        switch item {
        case .chargeLimit: SummaryBatteryCard(model: model, compact: span(item) == 1)
        case .brightness: SummaryBrightnessCard(model: model, compact: span(item) == 1)
        case .zolpidem: SummaryTimerCard(model: model, compact: span(item) == 1)
        case .turbine: TurbineQuickControl(model: model, compact: span(item) == 1)
        case .conversion: ConversionSummary(photos: model.photos, compact: span(item) == 1) { open(.conversion) }
        case .networkSpeed: SummaryNetworkCard(model: model, compact: span(item) == 1)
        }
    }

}

private struct SummaryCardDropDelegate: DropDelegate {
    let active: Bool
    let entered: () -> Void
    let ended: () -> Void
    func validateDrop(info: DropInfo) -> Bool { active }
    func dropEntered(info: DropInfo) { if active { entered() } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { guard active else { return false }; ended(); return true }
}

struct SummaryPackedLayout: Layout {
    let grid: SummaryGrid
    let rowHeight: CGFloat
    let spacing: CGFloat

    init(spans: [Int], rowHeight: CGFloat = 176, spacing: CGFloat = 12) {
        grid = SummaryGrid(spans: spans)
        self.rowHeight = rowHeight
        self.spacing = spacing
    }

    var panelWidth: CGFloat { max(340, CGFloat(grid.columns) * 224 + 24) }

    var hasTrailingSpace: Bool {
        grid.columns == 3 && !grid.cells.contains { $0.row == grid.rows - 1 && $0.column + $0.span == grid.columns }
    }

    func columnWidth(for width: CGFloat) -> CGFloat { (width + spacing) / CGFloat(grid.columns) - spacing }

    var height: CGFloat { max(0, CGFloat(grid.rows) * (rowHeight + spacing) - spacing) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 654, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let stride = (bounds.width + spacing) / CGFloat(grid.columns)
        for (view, cell) in zip(subviews, grid.cells) {
            let origin = CGPoint(x: bounds.minX + CGFloat(cell.column) * stride,
                                 y: bounds.minY + CGFloat(cell.row) * (rowHeight + spacing))
            view.place(at: origin, anchor: .topLeading,
                       proposal: ProposedViewSize(width: CGFloat(cell.span) * stride - spacing, height: rowHeight))
        }
    }
}

struct TurbineQuickControl: View {
    @ObservedObject var model: AppModel
    var compact = false
    @AppStorage("SelectedFanPresetID") private var selectedPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    @State private var showsPicker = false
    @State private var isApplying = false

    private var presets: [SavedFanPreset] {
        (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? []
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = false

    var body: some View {
        let currentMode = mode
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                SummaryHeading(item: .turbine, title: "팬 속도", color: .teal)
                Spacer(minLength: 2)
                Button { showsPicker.toggle() } label: {
                    HStack(spacing: 5) {
                        if !compact { Image(systemName: "slider.horizontal.3") }
                        Text(currentMode).lineLimit(1).truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).frame(height: 23)
                    .background(.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!model.fanFeatureRequested || !model.fans.contains(where: \.controllable) || model.fanControlsBusy || model.fanHelperUpdateAvailable)
                .help("터빈 프리셋 선택")
                .accessibilityLabel("터빈 프리셋 선택").accessibilityValue(currentMode)
                .popover(isPresented: $showsPicker, arrowEdge: .trailing) {
                    ScrollView { presetPicker }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: 320, height: min(480, 232 + CGFloat((presets.count + 1) / 2) * 56 + (presets.isEmpty ? 0 : 36)))
                }
            }
            if model.fanHelperUpdateAvailable || model.fans.isEmpty || !model.fanHelperResponsive {
                Text(connectionStatus)
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.fans.count > 2 {
                ScrollView {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
            } else if compact {
                VStack(spacing: 9) {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 16) {
                    ForEach(model.fans) { fan in
                        if fan.id != model.fans.first?.id { Divider().frame(height: 70) }
                        reading(fan, small: false)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .summarySurface()
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { reveal = true } }
        .onDisappear { reveal = false }
    }

    private func reading(_ fan: FanReading, small: Bool) -> some View {
        let ratio = min(1, max(0, Double(fan.currentRPM) / Double(max(1, fan.maximumRPM))))
        return HStack(spacing: small ? 9 : 13) {
            SummarySpinningFan(rpm: fan.currentRPM)
                .foregroundStyle(Color.teal)
                .frame(width: small ? 23 : 40, height: small ? 23 : 40)
                .padding(small ? 6 : 10)
                .background(Color.teal.opacity(0.09), in: Circle())
            VStack(alignment: .leading, spacing: small ? 2 : 5) {
                Text("팬 \(fan.id + 1)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(fan.currentRPM.formatted())
                        .font(.system(size: small ? 18 : 25, weight: .semibold, design: .rounded))
                    Text("RPM").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1).monospacedDigit()
                Capsule().fill(.primary.opacity(0.08)).frame(height: 4)
                    .overlay {
                        Capsule().fill(Color.teal)
                            .scaleEffect(x: reveal || reduceMotion ? ratio : 0, anchor: .leading)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: ratio)
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .help("팬 \(fan.id + 1) · 최대 \(fan.maximumRPM.formatted()) RPM")
    }

    private var connectionStatus: String {
        if !model.services.environment.hasTeam { return "팀 서명 빌드 필요" }
        if model.fanHelperState != .enabled { return "설정에서 팬 제어를 허용하세요" }
        if model.fanHelperUpdateAvailable { return "팬 제어 업데이트 필요" }
        return model.fanSnapshotFailureCount > 0 || model.fanHelperResponsive ? "팬 센서 응답 대기 중" : "팬 연결 확인 중"
    }

    private var mode: String {
        if model.fanControlsBusy { return "적용 중" }
        if !model.fanFeatureRequested { return "꺼짐" }
        if !model.fans.isEmpty && !model.fans.contains(where: \.controllable) { return "읽기 전용" }
        if model.fanCurveEnabled { return FanPreset.temperature.title }
        if !model.fanManualModes.values.contains(true) { return FanPreset.automatic.title }
        return presets.first(where: { $0.id == selectedPresetID })?.name
            ?? (selectedPresetID != FanPreset.automatic.rawValue ? FanPreset(rawValue: selectedPresetID)?.title : nil)
            ?? "수동"
    }

    private var presetPicker: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("터빈 프리셋").font(.headline)
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isApplying { ProgressView().controlSize(.small) }
                Image(systemName: "fan.fill").foregroundStyle(.tint)
            }
            Divider()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                presetButton(.automatic, ratio: nil)
                presetButton(.quiet, ratio: 0.25)
                presetButton(.balanced, ratio: 0.55)
                presetButton(.maximum, ratio: 1)
                presetButton(.temperature, ratio: nil)
            }
            if !presets.isEmpty {
                HStack {
                    Text("내 프리셋").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(presets) { preset in
                        pickerButton(preset.name, detail: presetDescription(preset), symbol: "slider.horizontal.3", active: selectedPresetID == preset.id) {
                            applySavedPreset(preset)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var summary: String {
        if model.fanControlsBusy { return "팬 제어 적용 중…" }
        guard model.fanFeatureRequested else { return "꺼짐" }
        guard !model.fans.isEmpty else { return "연결 중" }
        let rpm = model.fans.map { "\($0.id + 1)번 \($0.currentRPM.formatted())" }.joined(separator: " / ")
        return "\(mode) · RPM\n\(rpm)"
    }

    @ViewBuilder
    private func presetButton(_ preset: FanPreset, ratio: Double?) -> some View {
        pickerButton(preset.title, detail: nil, symbol: preset.symbol, active: selectedPresetID == preset.rawValue) {
            selectedPresetID = preset.rawValue
            model.fanCurveEnabled = preset == .temperature
            guard preset != .temperature else {
                model.refreshThermals()
                showsPicker = false
                return
            }
            isApplying = true
            model.applyFanPreset(ratio: ratio) { _ in
                isApplying = false
                showsPicker = false
            }
        }
    }

    private func applySavedPreset(_ preset: SavedFanPreset) {
        selectedPresetID = preset.id
        model.fanCurveEnabled = false
        isApplying = true
        model.applyFanTargets(preset.fanTargets) { _ in
            isApplying = false
            showsPicker = false
        }
    }

    private func presetDescription(_ preset: SavedFanPreset) -> String {
        let values = model.fans.compactMap { fan in preset.fanTargets[fan.id].map { "\($0.formatted())" } }
        return values.isEmpty ? "저장된 RPM 없음" : values.joined(separator: " · ") + " RPM"
    }

    private func pickerButton(_ title: String, detail: String?, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Label(title, systemImage: active ? "checkmark.circle.fill" : symbol)
                    .font(.caption.weight(.semibold))
                if let detail {
                    Text(detail).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(active ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: detail == nil ? 38 : 48)
            .background(active ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(active ? 0 : 0.7)) }
        }
        .buttonStyle(.plain)
        .disabled(isApplying)
    }
}
