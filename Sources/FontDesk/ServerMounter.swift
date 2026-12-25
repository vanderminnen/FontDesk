import Foundation
import NetFS

enum ServerMountError: LocalizedError {
    case badAddress
    case failed(code: Int32)
    case timedOut
    case notMounted

    var errorDescription: String? {
        switch self {
        case .badAddress:
            return "The server address is not valid."
        case .timedOut:
            return "The server did not answer in time. Check the server address and the network, then try again."
        case .failed(let code):
            switch code {
            case -128:
                return "The connection was cancelled."
            case -5998, -6003:
                return "The server has no shared folders for this account."
            default:
                return "The server could not be connected (error \(code)). Check the server address, the network, the user name and the password."
            }
        case .notMounted:
            return "macOS did not report a mounted folder. Check the server address and try again."
        }
    }
}

/// Mounts a file server with a saved user name and password. The password goes
/// to macOS directly, not in a web address.
enum ServerMounter {
    static let defaultTimeout: TimeInterval = 30

    /// Mounts the server share and returns the folder where macOS mounted it.
    /// If macOS does not answer within `timeout` seconds, the request is
    /// cancelled and `.timedOut` is returned so the dashboard does not stay in
    /// "Connecting…".
    static func mount(
        address: String,
        username: String,
        password: String,
        timeout: TimeInterval = defaultTimeout
    ) async -> Result<URL, ServerMountError> {
        guard ServerAddress.parse(address) != nil, let url = URL(string: address) else {
            return .failure(.badAddress)
        }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce()
            let requestBox = RequestBox()
            let queue = DispatchQueue(label: "FontDesk.ServerMount")
            var requestID: AsyncRequestID?
            let startStatus = NetFSMountURLAsync(
                url as CFURL,
                nil,
                username as CFString,
                password as CFString,
                nil,
                nil,
                &requestID,
                queue
            ) { status, _, mountpoints in
                once.run {
                    if status == 0 {
                        let paths = (mountpoints as? [String]) ?? []
                        if let first = paths.first {
                            continuation.resume(returning: .success(URL(fileURLWithPath: first, isDirectory: true)))
                        } else {
                            continuation.resume(returning: .failure(.notMounted))
                        }
                    } else {
                        continuation.resume(returning: .failure(.failed(code: status)))
                    }
                }
            }
            requestBox.id = requestID
            if startStatus != 0 {
                once.run {
                    continuation.resume(returning: .failure(.failed(code: startStatus)))
                }
                return
            }
            queue.asyncAfter(deadline: .now() + max(0.1, timeout)) {
                once.run {
                    if let id = requestBox.id {
                        NetFSMountURLCancel(id)
                    }
                    continuation.resume(returning: .failure(.timedOut))
                }
            }
        }
    }
}

/// Holds the request id so the timeout can cancel the pending mount.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: AsyncRequestID?

    var id: AsyncRequestID? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

/// Makes sure a continuation is resumed one time only.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func run(_ block: () -> Void) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        block()
    }
}
