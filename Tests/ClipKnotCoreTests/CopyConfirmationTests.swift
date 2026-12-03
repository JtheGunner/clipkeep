import Foundation
import Testing

@testable import ClipKnotCore

/// Records what would reach the Notification Center.
private final class RecordingDelivery: NotificationDelivery, @unchecked Sendable {
    struct Delivered: Equatable {
        let identifier: String
        let title: String
        let body: String
    }

    private let lock = NSLock()
    private var posted: [Delivered] = []
    private var withdrawn: [String] = []

    var delivered: [Delivered] { lock.withLock { posted } }
    var removed: [String] { lock.withLock { withdrawn } }

    func deliver(identifier: String, title: String, body: String) {
        lock.withLock { posted.append(Delivered(identifier: identifier, title: title, body: body)) }
    }

    func remove(identifier: String) {
        lock.withLock { withdrawn.append(identifier) }
    }
}

/// Keeps the scheduled work until the test runs it.
private final class ManualScheduler: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [(delay: TimeInterval, work: @Sendable () -> Void)] = []

    var delays: [TimeInterval] { lock.withLock { pending.map(\.delay) } }

    func schedule(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {
        lock.withLock { pending.append((delay: delay, work: work)) }
    }

    func run(_ index: Int) {
        let work = lock.withLock { pending[index].work }
        work()
    }
}

@Suite struct CopyConfirmationTests {
    private struct Fixture {
        let delivery = RecordingDelivery()
        let scheduler = ManualScheduler()
        let control: CopyNotificationControl
        let confirmation: CopyConfirmation

        init(isOn: Bool = true) {
            control = CopyNotificationControl(isOn: isOn)
            let scheduler = scheduler
            confirmation = CopyConfirmation(
                control: control, delivery: delivery,
                schedule: { scheduler.schedule($0, $1) })
        }
    }

    @Test func aCopyIsConfirmedWithTheKindOfTheEntry() {
        let fixture = Fixture()
        fixture.confirmation.copied(.entry(.url))
        #expect(fixture.delivery.delivered.map(\.title) == ["In die Zwischenablage kopiert"])
        #expect(fixture.delivery.delivered.map(\.body) == ["Link"])
    }

    @Test func snippetsNotesImagesAndUnknownKindsAreNamed() {
        #expect(CopiedItem.snippet.kindName == "Snippet")
        #expect(CopiedItem.note.kindName == "Notiz")
        #expect(CopiedItem.entry(.image).kindName == "Bild")
        #expect(CopiedItem.entry(nil).kindName == "Eintrag")
    }

    @Test func everyContentKindHasAName() {
        #expect(ContentKind.allCases.allSatisfy { !CopiedItem.entry($0).kindName.isEmpty })
    }

    @Test func copiesInQuickSuccessionReplaceEachOther() {
        let fixture = Fixture()
        fixture.confirmation.copied(.note)
        fixture.confirmation.copied(.snippet)
        #expect(
            fixture.delivery.delivered.map(\.identifier) == [
                CopyConfirmation.identifier, CopyConfirmation.identifier,
            ])
    }

    @Test func theConfirmationIsWithdrawnAfterAShortTime() {
        let fixture = Fixture()
        fixture.confirmation.copied(.note)
        #expect(fixture.scheduler.delays == [CopyConfirmation.lifetime])
        #expect(CopyConfirmation.lifetime <= 10)
        #expect(fixture.delivery.removed.isEmpty)
        fixture.scheduler.run(0)
        #expect(fixture.delivery.removed == [CopyConfirmation.identifier])
    }

    @Test func anEarlierCopyDoesNotWithdrawTheConfirmationOfALaterOne() {
        let fixture = Fixture()
        fixture.confirmation.copied(.note)
        fixture.confirmation.copied(.snippet)
        fixture.scheduler.run(0)
        #expect(fixture.delivery.removed.isEmpty)
        fixture.scheduler.run(1)
        #expect(fixture.delivery.removed == [CopyConfirmation.identifier])
    }

    @Test func nothingIsShownWhileSwitchedOff() throws {
        let fixture = Fixture(isOn: false)
        fixture.confirmation.copied(.note)
        #expect(fixture.delivery.delivered.isEmpty)
        try fixture.control.setOn(true)
        fixture.confirmation.copied(.note)
        #expect(fixture.delivery.delivered.count == 1)
    }

    @Test func theSwitchIsOnUntilTheUserTurnsItOff() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        #expect(CopyNotificationControl().isOn)
        let first = try CopyNotificationControl(settings: settings)
        #expect(first.isOn)
        try first.setOn(false)
        #expect(!first.isOn)
        #expect(!(try CopyNotificationControl(settings: settings).isOn))
        try first.setOn(true)
        #expect(try CopyNotificationControl(settings: settings).isOn)
    }

    @Test func aDamagedSwitchValueMeansOn() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("no", for: "copyNotification.enabled")
        #expect(try CopyNotificationControl(settings: settings).isOn)
    }
}
