import Foundation
import os

/// Keeps the socket server in step with the Settings switch: listening while it is on, closed
/// while it is off. Starting and stopping run on one serial background queue, so a stop that
/// waits for a request in progress never blocks the main thread and the order of changes holds.
public final class ScriptInterfaceRunner: @unchecked Sendable {
    private let interfaceSwitch: ScriptInterfaceSwitch
    private let server: ScriptSocketServer
    private let queue = DispatchQueue(label: "clipknot.script-interface-runner")
    private let lock = NSLock()
    private var failure: String?
    private let logger: Logger

    public init(interfaceSwitch: ScriptInterfaceSwitch, server: ScriptSocketServer, logger: Logger)
    {
        self.interfaceSwitch = interfaceSwitch
        self.server = server
        self.logger = logger
        interfaceSwitch.observe { [weak self] in self?.apply() }
    }

    public var isOn: Bool { interfaceSwitch.isOn }

    /// Saves the choice; the observer then starts or stops the server in the background.
    public func setOn(_ value: Bool) throws {
        try interfaceSwitch.setOn(value)
    }

    /// The user-facing reason the switch is on but the server is not listening, if any.
    public var problem: String? { lock.withLock { failure } }

    /// Brings the server in line with the switch, off the calling thread.
    public func apply() {
        queue.async { [self] in reconcile() }
    }

    /// Returns once every change requested so far has been carried out.
    func waitUntilSettled() {
        queue.sync {}
    }

    /// Stops the server and waits for it; used when the app quits.
    public func shutdown() {
        queue.sync { server.stop() }
    }

    private func reconcile() {
        guard interfaceSwitch.isOn else {
            server.stop()
            setFailure(nil)
            return
        }
        do {
            try server.start()
            setFailure(nil)
        } catch {
            // The case only: never a description that could carry a path.
            let reason =
                (error as? ScriptSocketServer.StartError).map { String(describing: $0) }
                ?? String(describing: type(of: error))
            logger.error("Scriptable interface did not start: \(reason, privacy: .public)")
            setFailure(
                "Die Skript-Schnittstelle konnte nicht gestartet werden. Schalte sie aus und wieder ein, um es erneut zu versuchen."
            )
        }
    }

    private func setFailure(_ value: String?) {
        lock.withLock { failure = value }
    }
}
