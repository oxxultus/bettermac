import SwiftUI

struct ConversionOptions: View {
    @ObservedObject var conversion: FileConversion
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch conversion.target {
            case .image(let format):
                HStack {
                    Text("크기")
                    Spacer()
                    Picker("크기 조절", selection: $conversion.resize) {
                        ForEach(FileConversion.Resize.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 194)
                    if conversion.resize != .original {
                        let edge = conversion.resize == .edge
                        TextField(edge ? "긴 변" : "비율", text: edge ? $conversion.longEdge : $conversion.percent)
                            .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(width: 62)
                        Text(edge ? "px" : "%").foregroundStyle(.secondary)
                    }
                }
                if let dimensions = conversion.dimensions {
                    note(dimensions).monospacedDigit()
                }
                if format != .png {
                    HStack {
                        Text("압축 품질")
                        Spacer()
                        Slider(value: $conversion.quality, in: 10...100, step: 1)
                            .accessibilityLabel("압축 품질").frame(maxWidth: 226)
                        Text("\(Int(conversion.quality))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                    }
                }
                let hint = format == .png ? "PNG는 무손실로 저장합니다." : "품질을 낮추면 보통 용량이 줄어듭니다."
                note("원본 비율을 유지하고 확대하지 않습니다. " + hint)
            case .pdf:
                let input = conversion.selection
                if input.onlyPhotos || (input.requiresMerge && input.kinds.count > 1) {
                    HStack {
                        Text("용지")
                        Spacer()
                        Self.paperPicker($conversion.paper)
                    }
                }
                if input.files.count > 1 && !input.requiresMerge {
                    Picker("저장 방식", selection: $conversion.merge) {
                        Text("파일별 PDF").tag(false)
                        Text("하나로 합치기").tag(true)
                    }.pickerStyle(.segmented)
                }
                if input.kinds.contains(.pdf) {
                    note("기존 PDF의 페이지 크기를 유지합니다. 주석, 링크, 양식과 전자 서명은 옮겨지지 않습니다.")
                }
                if input.kinds.contains(.document) {
                    note("문서는 본문 중심으로 변환합니다. 복잡한 서식과 표는 달라질 수 있으며 MD·CSV·TSV는 텍스트로 저장합니다.")
                }
                if compact && conversion.combining { note("앱의 파일 변환 화면에서 합치는 순서를 바꿀 수 있습니다.") }
            }
        }
    }

    static func paperPicker(_ paper: Binding<PaperSize>) -> some View {
        Picker("용지 크기", selection: paper) {
            ForEach(PaperSize.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 145)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
