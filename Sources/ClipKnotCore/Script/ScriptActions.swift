import ClipKnotWire
import Foundation

/// The actions ClipKnot offers to the Shortcuts app. They are answered by the same handler as the
/// socket interface, so its rules for secrets and refusals apply, and only while the scriptable
/// interface is switched on.
///
/// The system may start the app just to run an action, so each action waits a bounded time for
/// the database to open. Actions run one at a time on a background queue.
public final class ScriptActions: @unchecked Sendable {
    /// The instance the app connects and the App Intents call.
    public static let shared = ScriptActions()

    private struct Backend {
        let handler: ScriptCommandHandler
        let interfaceSwitch: ScriptInterfaceSwitch
    }

    private let readinessTimeout: TimeInterval
    private let queue = DispatchQueue(label: "clipknot.script-actions", qos: .userInitiated)
    /// Left once, when it is known whether there is a backend.
    private let settling = DispatchGroup()
    private let lock = NSLock()
    private var backend: Backend?
    private var isSettled = false

    public init(readinessTimeout: TimeInterval = 15) {
        self.readinessTimeout = readinessTimeout
        settling.enter()
    }

    /// The database is open: actions can be answered from now on.
    public func connect(handler: ScriptCommandHandler, interfaceSwitch: ScriptInterfaceSwitch) {
        settle(Backend(handler: handler, interfaceSwitch: interfaceSwitch))
    }

    /// The database cannot be opened: waiting and later actions fail at once.
    public func markUnavailable() {
        settle(nil)
    }

    public func search(_ query: String, limit: Int) async throws -> [ScriptEntry] {
        let reply = try await reply(to: .search(query: query, kind: nil, limit: limit))
        guard case .entries(let entries) = reply else { throw Self.error(for: reply) }
        return entries
    }

    public func text(id: Int64, filter: String?) async throws -> String {
        let reply = try await reply(to: .get(id: id, filter: filter))
        guard case .text(let text) = reply else { throw Self.error(for: reply) }
        return text
    }

    /// The ID of the new entry, or of the existing one when the text is already stored.
    public func add(_ text: String) async throws -> Int64 {
        let reply = try await reply(to: .add(text: text))
        guard case .added(let id, _) = reply else { throw Self.error(for: reply) }
        return id
    }

    public func copy(id: Int64, filter: String?) async throws {
        let reply = try await reply(to: .copy(id: id, filter: filter))
        guard case .copied = reply else { throw Self.error(for: reply) }
    }

    private func settle(_ value: Backend?) {
        let wasSettled = lock.withLock {
            let previous = isSettled
            backend = value
            isSettled = true
            return previous
        }
        if !wasSettled { settling.leave() }
    }

    private func reply(to request: ScriptRequest) async throws -> ScriptReply {
        // Counted from the call, so queued actions do not add up their waiting times.
        let deadline = DispatchTime.now() + readinessTimeout
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try answer(request, deadline: deadline) })
            }
        }
    }

    private func answer(_ request: ScriptRequest, deadline: DispatchTime) throws -> ScriptReply {
        guard settling.wait(timeout: deadline) == .success,
            let backend = lock.withLock({ backend })
        else { throw ScriptActionError.unavailable }
        guard backend.interfaceSwitch.isOn else {
            throw ScriptActionError.refused(.interfaceOff)
        }
        return backend.handler.handle(request)
    }

    /// The error for a reply that is not the success of its request.
    private static func error(for reply: ScriptReply) -> ScriptActionError {
        switch reply {
        case .failure(let code): .refused(code)
        case .notStored(let reason): .notStored(reason: reason)
        case .entries, .text, .added, .copied, .filters: .refused(.invalidArgument)
        }
    }
}
