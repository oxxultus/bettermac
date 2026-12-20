import Foundation

// A disconnected or silent helper must complete each request exactly once.
final class HelperReply<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: ((Result<Value, Error>) -> Void)?

    init(timeout: TimeInterval = 8, completion: @escaping (Result<Value, Error>) -> Void) {
        self.completion = completion
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [self] in
            finish(.failure(NSError(domain: "BetterMacHelper", code: 408,
                userInfo: [NSLocalizedDescriptionKey: "Helper 응답 시간이 초과되었습니다. 연결 상태를 확인한 뒤 다시 시도해 주세요."])))
        }
    }

    func finish(_ result: Result<Value, Error>) {
        lock.lock()
        let callback = completion
        completion = nil
        lock.unlock()
        callback?(result)
    }
}
