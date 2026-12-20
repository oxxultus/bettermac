import SwiftUI

extension AppModel {
    func runSpeedTest() {
        guard isFeatureEnabled(.network), !isTestingSpeed else { return }
        isTestingSpeed = true
        speedTestResult = nil
        speedTestMbps = nil
        speedTestUploadMbps = nil
        speedTestLatencyMs = nil
        speedTestProgress = 0
        speedTestTask = Task {
            do {
                try Task.checkCancellation()
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = 20
                configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                let session = URLSession(configuration: configuration)
                defer { session.invalidateAndCancel() }

                speedTestPhase = "지연 시간"
                var latencies: [Double] = []
                for index in 0..<5 {
                    let start = Date()
                    var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__down?bytes=0&t=\(UUID().uuidString)")!)
                    request.httpMethod = "GET"
                    _ = try await validatedData(for: request, session: session)
                    latencies.append(Date().timeIntervalSince(start) * 1_000)
                    speedTestProgress = Double(index + 1) / 15
                }
                speedTestLatencyMs = median(latencies)

                speedTestPhase = "다운로드"
                var downloads: [Double] = []
                for index in 0..<3 {
                    let url = URL(string: "https://speed.cloudflare.com/__down?bytes=10000000&t=\(UUID().uuidString)")!
                    let start = Date()
                    let data = try await validatedData(for: URLRequest(url: url), session: session)
                    guard data.count >= 9_500_000 else { throw ServiceError("다운로드 측정 데이터가 충분하지 않습니다.") }
                    downloads.append(Double(data.count * 8) / Date().timeIntervalSince(start) / 1_000_000)
                    speedTestProgress = 1.0 / 3.0 + Double(index + 1) / 9.0
                }
                speedTestMbps = median(downloads)

                speedTestPhase = "업로드"
                var uploads: [Double] = []
                let payload = Data(repeating: 0x5A, count: 5_000_000)
                for index in 0..<3 {
                    var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up?t=\(UUID().uuidString)")!)
                    request.httpMethod = "POST"
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                    let start = Date()
                    let (_, response) = try await session.upload(for: request, from: payload)
                    try validateHTTPResponse(response)
                    try Task.checkCancellation()
                    uploads.append(Double(payload.count * 8) / Date().timeIntervalSince(start) / 1_000_000)
                    speedTestProgress = 2.0 / 3.0 + Double(index + 1) / 9.0
                }
                speedTestUploadMbps = median(uploads)
                speedTestResult = String(format: "다운로드 %.1f · 업로드 %.1f Mbps", speedTestMbps ?? 0, speedTestUploadMbps ?? 0)
                let sample = SpeedTestSample(
                    id: UUID(), date: .now,
                    downloadMbps: speedTestMbps ?? 0,
                    uploadMbps: speedTestUploadMbps ?? 0,
                    latencyMs: speedTestLatencyMs ?? 0
                )
                speedTestHistory.append(sample)
                if speedTestHistory.count > 30 { speedTestHistory.removeFirst(speedTestHistory.count - 30) }
                if let encoded = try? JSONEncoder().encode(speedTestHistory) {
                    UserDefaults.standard.set(encoded, forKey: "SpeedTestHistory")
                }
                speedTestPhase = "완료"
                speedTestProgress = 1
            } catch is CancellationError {
                speedTestResult = "측정 취소됨"
                speedTestPhase = "취소"
                speedTestProgress = 0
            } catch let error as URLError where error.code == .cancelled {
                speedTestResult = "측정 취소됨"
                speedTestPhase = "취소"
                speedTestProgress = 0
            } catch {
                speedTestResult = "측정 실패"
                speedTestPhase = "오류"
                systemMessage = error.localizedDescription
            }
            isTestingSpeed = false
            speedTestTask = nil
        }
    }

    func cancelSpeedTest() {
        speedTestTask?.cancel()
    }

    func clearSpeedTestHistory() {
        guard !isTestingSpeed else { return }
        UserDefaults.standard.removeObject(forKey: "SpeedTestHistory")
        speedTestHistory.removeAll()
        speedTestResult = nil
        speedTestMbps = nil
        speedTestUploadMbps = nil
        speedTestLatencyMs = nil
        speedTestPhase = "준비"
        speedTestProgress = 0
    }

    private func validatedData(for request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        try validateHTTPResponse(response)
        return data
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode.description ?? "응답 없음"
            throw ServiceError("측정 서버 응답 오류 (\(code))")
        }
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }
}
