import SwiftUI

struct ConversionOptions: View {
    @ObservedObject var conversion: FileConversion
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch conversion.target {
            case .ocr:
                note("이 Mac에서 파일별로 글자를 인식합니다. 흐린 글자나 표의 읽기 순서는 결과를 확인하세요.")
            case .rename:
                if let name = conversion.previewName(0) { note("첫 사본 · " + name) }
                note("원본을 유지합니다. 같은 이름의 파일은 덮어쓰지 않습니다.")
            case .zip: note("일반 파일을 최대 2GB까지 압축합니다. 폴더는 선택할 수 없습니다.")
            case .unzip: note("ZIP당 최대 2GB · 10,000개 항목. 암호화된 파일과 심볼릭 링크는 지원하지 않습니다.")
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
                        Picker("압축 방식", selection: $conversion.useLimit) {
                            Text("품질").tag(false)
                            Text("목표 용량").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 145)
                        Spacer()
                        if conversion.capped {
                            TextField("500", text: $conversion.limitKB)
                                .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder)
                                .frame(width: 78).accessibilityLabel("사진당 최대 KB")
                            Text("KB 이하").foregroundStyle(.secondary)
                        } else {
                            Slider(value: $conversion.quality, in: 10...100, step: 1)
                                .accessibilityLabel("압축 품질").frame(maxWidth: 190)
                            Text("\(Int(conversion.quality))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                        }
                    }
                }
                let hint = format == .png ? "PNG는 무손실로 저장합니다." : "품질을 낮추면 보통 용량이 줄어듭니다."
                note(conversion.capped ? "사진마다 목표 용량에 맞게 품질을 조정하고 필요하면 해상도를 낮춥니다." : "원본 비율을 유지하고 확대하지 않습니다. " + hint)
            case .pdf:
                let input = conversion.selection
                if input.requiresMerge && input.usesPaper {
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
                let renderers = input.nativeDocuments
                if renderers.contains(.hangul) {
                    note("한글은 내장 엔진으로 렌더링합니다. 대체 글꼴, 차트, 쪽 나눔은 원본과 비교해 주세요.")
                }
                let office = renderers.subtracting([.hangul])
                if !office.isEmpty {
                    let apps = office.filter(\.installed)
                    if !apps.isEmpty && input.legacyApps.isEmpty {
                        Picker("내보내기", selection: $conversion.engine) {
                            ForEach(OfficeEngine.allCases, id: \.self) { Text($0.rawValue) }
                        }.pickerStyle(.segmented)
                    }
                    let native = conversion.engine == .automatic ? apps : input.legacyApps
                    if !native.isEmpty {
                        note(native.map(\.rawValue).sorted().joined(separator: " · ") + "에서 임시 사본을 엽니다. 자동화나 파일 접근을 요청할 수 있습니다.")
                    }
                    if !office.subtracting(native).isEmpty {
                        note("내장 엔진으로 PDF를 만듭니다. 차트 수치나 색상, 글꼴, 페이지 배치가 달라질 수 있습니다.")
                    }
                }
                if input.files.contains(where: { FileKind.documentExtensions.contains($0.pathExtension.lowercased()) }) {
                    note("ODT·RTF는 기본 서식을 사용하며 MD·CSV·TSV는 텍스트로 저장합니다.")
                }
                if compact && conversion.combining { note("앱의 파일 변환 화면에서 합치는 순서를 바꿀 수 있습니다.") }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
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
