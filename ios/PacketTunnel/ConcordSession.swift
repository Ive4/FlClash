import ConcordIos
import Foundation

final class ConcordSession {
    enum SessionError: LocalizedError {
        case openFailed
        case sendFailed
        case timeout(String)
        case rpcError(String)
        case closed

        var errorDescription: String? {
            switch self {
            case .openFailed:
                return "Failed to open Concord session"
            case .sendFailed:
                return "Failed to send message to Concord session"
            case .timeout(let method):
                return "Concord RPC timed out: \(method)"
            case .rpcError(let message):
                return message
            case .closed:
                return "Concord session is closed"
            }
        }
    }

    private final class CallbackBox {
        weak var owner: ConcordSession?
        init(_ owner: ConcordSession) {
            self.owner = owner
        }
    }

    private let lock = NSLock()
    private var sessionId: UInt64 = 0
    private var nextRequestId: Int64 = 1
    private var pending: [Int64: (Result<[String: Any], Error>) -> Void] = [:]
    private var closed = false

    func open() throws {
        let box = CallbackBox(self)
        let context = Unmanaged.passRetained(box).toOpaque()
        let deliver: ConcordDeliverCallback = { ctx, data, len in
            guard let ctx = ctx else { return false }
            let box = Unmanaged<CallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            guard let owner = box.owner else { return false }
            guard let data = data, len > 0 else { return true }
            let payload = Data(bytes: data, count: len)
            owner.handleMessage(payload)
            return true
        }
        let release: ConcordReleaseCallback = { ctx in
            guard let ctx = ctx else { return }
            Unmanaged<CallbackBox>.fromOpaque(ctx).release()
        }
        let id = concord_open_callback(deliver, context, release)
        if id == 0 {
            throw SessionError.openFailed
        }
        lock.lock()
        sessionId = id
        lock.unlock()
    }

    func call(
        _ method: String,
        params: [String: Any] = [:],
        timeout: TimeInterval = 15
    ) throws -> [String: Any] {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<[String: Any], Error>?

        let requestId = try sendRequest(method: method, params: params) { result in
            outcome = result
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            lock.lock()
            pending.removeValue(forKey: requestId)
            lock.unlock()
            throw SessionError.timeout(method)
        }

        switch outcome {
        case .success(let value):
            return value
        case .failure(let error):
            throw error
        case .none:
            throw SessionError.closed
        }
    }

    private func sendRequest(
        method: String,
        params: [String: Any],
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) throws -> Int64 {
        lock.lock()
        if closed || sessionId == 0 {
            lock.unlock()
            throw SessionError.closed
        }
        let id = nextRequestId
        nextRequestId += 1
        let activeSession = sessionId
        pending[id] = completion
        lock.unlock()

        let request: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params,
        ]
        let data = try JSONSerialization.data(withJSONObject: request)
        let sent = data.withUnsafeBytes { rawBuffer -> Int32 in
            let ptr = rawBuffer.bindMemory(to: UInt8.self).baseAddress
            return concord_send(activeSession, ptr, data.count)
        }
        if sent == 0 {
            lock.lock()
            pending.removeValue(forKey: id)
            lock.unlock()
            throw SessionError.sendFailed
        }
        return id
    }

    private func handleMessage(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        guard let idValue = object["id"] as? NSNumber else {
            return
        }
        let id = idValue.int64Value

        lock.lock()
        let callback = pending.removeValue(forKey: id)
        lock.unlock()

        guard let completion = callback else {
            return
        }

        if let error = object["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "Unknown Concord RPC error"
            let code = (error["code"] as? Int) ?? -1
            completion(.failure(SessionError.rpcError("\(code): \(message)")))
            return
        }
        completion(.success(object))
    }

    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        let activeSession = sessionId
        sessionId = 0
        let callbacks = pending
        pending.removeAll()
        lock.unlock()

        if activeSession != 0 {
            concord_close(activeSession)
        }
        for (_, completion) in callbacks {
            completion(.failure(SessionError.closed))
        }
    }

    deinit {
        close()
    }
}
