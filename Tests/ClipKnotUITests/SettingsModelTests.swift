import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct SettingsModelTests {
    @MainActor private struct Fixture {
        let capture = CaptureControl()
        let limits = CaptureLimits()
        let retention = ClipboardRetention()
        let paste = PasteControl()
        let snippetCapture = SnippetCaptureControl(enabled: false)
        let queue = PasteQueue()
        let defaults = UserDefaults(suiteName: "SettingsModelTests-\(UUID().uuidString)")!
        let model: SettingsModel
        let appliedAppearance = Box<[AppearanceSettings]>([])
        let imageTextEnabled = Box(false)
        let backfillStarted = Box(0)
        let scriptInterfaceOn = Box(false)
        let scriptInterfaceFails = Box(false)
        let copyNotification = CopyNotificationControl()
        let permission = Box<NotificationPermission?>(.notAsked)
        let permissionRequests = Box(0)

        init() {
            let permission = permission
            let requests = permissionRequests
            let applied = appliedAppearance
            let imageText = imageTextEnabled
            let started = backfillStarted
            let scriptOn = scriptInterfaceOn
            let scriptFails = scriptInterfaceFails
            model = SettingsModel(
                services: SettingsServices(
                    capture: capture, limits: limits, retention: retention, paste: paste,
                    snippetCapture: snippetCapture, queue: queue,
                    imageText: .init(
                        isEnabled: { imageText.value }, setEnabled: { imageText.value = $0 }),
                    scriptInterface: .init(
                        isOn: { scriptOn.value },
                        setOn: {
                            if scriptFails.value { throw FixtureError.saveFailed }
                            scriptOn.value = $0
                        }),
                    copyNotification: copyNotification,
                    notificationPermission: .init(
                        current: { permission.value },
                        request: {
                            requests.value += 1
                            permission.value = .allowed
                        }),
                    appearance: .init(
                        current: { applied.value.last ?? .standard },
                        update: { applied.value.append($0) }),
                    defaults: defaults,
                    onImageTextEnabled: { started.value += 1 }))
        }
    }

    private enum FixtureError: Error { case saveFailed }

    final class Box<Value>: @unchecked Sendable {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    @Test func theModelMirrorsTheControls() throws {
        let fixture = Fixture()
        try fixture.capture.setPaused(true)
        try fixture.limits.setMinimumLength(5)
        fixture.queue.setSequenceMode(true)
        _ = fixture.queue.append("eins")
        fixture.model.refresh()
        #expect(fixture.model.isPaused)
        #expect(fixture.model.minimumLength == 5)
        #expect(fixture.model.isSequenceMode)
        #expect(fixture.model.queueCount == 1)
    }

    @Test func changesGoThroughTheControls() {
        let fixture = Fixture()
        fixture.model.setPaused(true)
        fixture.model.setTrimsWhitespace(false)
        fixture.model.setMaximumLength(10_000)
        fixture.model.setMaximumImageBytes(5_000_000)
        fixture.model.setRestoresClipboard(true)
        fixture.model.setSuggestsNextPaste(false)
        fixture.model.setCapturesSnippets(true)
        #expect(fixture.capture.isPaused)
        #expect(!fixture.limits.trimsWhitespace)
        #expect(fixture.limits.maximumLength == 10_000)
        #expect(fixture.limits.maximumImageBytes == 5_000_000)
        #expect(fixture.paste.restoresClipboard)
        #expect(!fixture.paste.suggestsNextPaste)
        #expect(fixture.snippetCapture.isEnabled)
        #expect(fixture.model.message == nil)
    }

    @Test func scriptInterfaceStartsOff() {
        let fixture = Fixture()
        #expect(!fixture.model.isScriptInterfaceOn)
        #expect(fixture.model.scriptInterfaceProblem == nil)
    }

    @Test func switchingOnPersistsAndNotifies() {
        let fixture = Fixture()
        fixture.model.setScriptInterface(true)
        #expect(fixture.scriptInterfaceOn.value)
        #expect(fixture.model.isScriptInterfaceOn)
        #expect(fixture.model.message == nil)
        fixture.model.setScriptInterface(false)
        #expect(!fixture.scriptInterfaceOn.value)
        #expect(!fixture.model.isScriptInterfaceOn)
    }

    @Test func saveFailureKeepsTheSwitchOff() {
        let fixture = Fixture()
        fixture.scriptInterfaceFails.value = true
        fixture.model.setScriptInterface(true)
        #expect(!fixture.model.isScriptInterfaceOn)
        #expect(fixture.model.message != nil)
    }

    @Test func theCopyNotificationIsOnByDefaultAndCanBeSwitchedOff() {
        let fixture = Fixture()
        #expect(fixture.model.notifiesOnCopy)
        fixture.model.setNotifiesOnCopy(false)
        #expect(!fixture.model.notifiesOnCopy)
        #expect(!fixture.copyNotification.isOn)
        #expect(fixture.model.message == nil)
    }

    @Test func aMissingNotificationPermissionIsShown() async {
        let fixture = Fixture()
        fixture.permission.value = .denied
        fixture.model.refreshPermissions()
        await fixture.model.notificationPermissionTask?.value
        #expect(fixture.model.notificationPermission == .denied)
        #expect(
            SettingsModel.notificationTitle(.denied)
                == "Nicht erlaubt: Systemeinstellungen öffnen …")
        #expect(
            SettingsModel.notificationTitle(.notAsked)
                == "Noch nicht erlaubt: Mitteilungen erlauben …")
        #expect(SettingsModel.notificationTitle(.allowed) == "Erlaubt")
    }

    @Test func askingForNotificationsRequestsThePermission() async {
        let fixture = Fixture()
        fixture.model.refreshPermissions()
        await fixture.model.notificationPermissionTask?.value
        #expect(fixture.model.notificationPermission == .notAsked)
        fixture.model.askForNotifications()
        await fixture.model.notificationPermissionTask?.value
        #expect(fixture.permissionRequests.value == 1)
        #expect(fixture.model.notificationPermission == .allowed)
    }

    @Test func switchingImageTextOnStartsTheBackfillButOffDoesNot() {
        let fixture = Fixture()
        fixture.model.setRecognisesImageText(true)
        #expect(fixture.model.recognisesImageText)
        #expect(fixture.backfillStarted.value == 1)
        fixture.model.setRecognisesImageText(false)
        #expect(!fixture.model.recognisesImageText)
        #expect(fixture.backfillStarted.value == 1)
    }

    @Test func aSavedValueOutsideThePresetsStaysSelectable() {
        #expect(SettingsModel.choices([1, 2, 5, 10], including: 5) == [1, 2, 5, 10])
        #expect(SettingsModel.choices([1, 2, 5, 10], including: 3) == [1, 2, 3, 5, 10])
    }

    @Test func aRetentionThatDeletesNothingIsAppliedAtOnce() {
        let fixture = Fixture()
        fixture.model.chooseRetention(.days30)
        #expect(fixture.model.retention == .days30)
        #expect(fixture.model.retentionPrompt == nil)
    }

    @Test func ignoringAnAppAndRemovingItAgain() {
        let fixture = Fixture()
        fixture.model.ignoreApp("com.example.secret")
        #expect(fixture.model.ignoredApps.map(\.id) == ["com.example.secret"])
        fixture.model.stopIgnoringApp("com.example.secret")
        #expect(fixture.model.ignoredApps.isEmpty)
    }

    @Test func aBundleIdentifierThatIsNoneIsRefused() {
        let fixture = Fixture()
        fixture.model.ignoreApp("   ")
        #expect(fixture.model.ignoredApps.isEmpty)
        #expect(fixture.model.message != nil)
    }

    @Test func aValidRuleIsTakenAndAnInvalidOneExplained() {
        let fixture = Fixture()
        #expect(fixture.model.addRule("^intern-"))
        #expect(fixture.model.patterns == ["^intern-"])
        #expect(fixture.model.ruleMessage == nil)
        #expect(!fixture.model.addRule("("))
        #expect(fixture.model.ruleMessage == "Der reguläre Ausdruck ist ungültig.")
        #expect(fixture.model.patterns == ["^intern-"])
        fixture.model.removeRule("^intern-")
        #expect(fixture.model.patterns.isEmpty)
    }

    @Test func theQueueCanBeSwitchedAndCleared() {
        let fixture = Fixture()
        fixture.model.setSequenceMode(true)
        _ = fixture.queue.append("eins")
        _ = fixture.queue.append("zwei")
        fixture.model.refresh()
        #expect(fixture.model.queueCount == 2)
        fixture.model.clearQueue()
        #expect(fixture.model.queueCount == 0)
        #expect(fixture.model.isSequenceMode)
    }

    @Test func safariReadingIsStoredUnderItsOldKey() {
        let fixture = Fixture()
        #expect(fixture.model.readsSafari)
        fixture.model.setReadsSafari(false)
        #expect(fixture.defaults.object(forKey: "readsSafariContext") as? Bool == false)
        #expect(!fixture.model.readsSafari)
    }

    @Test func theAppearanceIsChangedAsAWholeAndReset() {
        let fixture = Fixture()
        var changed = AppearanceSettings.standard
        changed.mode = .dark
        fixture.model.setAppearance(changed)
        #expect(fixture.model.appearance.mode == .dark)
        fixture.model.resetAppearance()
        #expect(fixture.model.appearance == .standard)
        #expect(fixture.appliedAppearance.value.count == 2)
    }

    @Test func backfillNeedsAPromoter() {
        let fixture = Fixture()
        #expect(!fixture.model.canBackfillSnippets)
        fixture.model.startBackfill()
        #expect(fixture.model.backfill == .idle)
    }

    @Test func automationStatesAreNamed() {
        #expect(SettingsModel.automationTitle([:]).hasPrefix("Nicht erlaubt"))
        #expect(SettingsModel.automationTitle(["a": .allowed]) == "Erlaubt")
        #expect(SettingsModel.automationTitle(["a": .allowed, "b": .denied]).hasPrefix("Nicht"))
        #expect(SettingsModel.automationTitle(["a": .notAsked]).hasPrefix("Noch nicht"))
    }

    @Test func aTransferReportIsPutIntoWords() {
        let done = TransferReport(transferred: 2, remaining: 0, failure: nil)
        #expect(BitwardenSettingsModel.describe(done) == "2 Secret(s) übertragen")
        let none = TransferReport(transferred: 0, remaining: 0, failure: nil)
        #expect(BitwardenSettingsModel.describe(none) == "Keine Secrets zu übertragen")
        let partial = TransferReport(transferred: 1, remaining: 3, failure: .offline)
        #expect(BitwardenSettingsModel.describe(partial).contains("3 warten noch"))
    }
}
