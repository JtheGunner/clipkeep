import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the templates area: the stored templates and the one being written or edited.
@MainActor @Observable
public final class TemplatesModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "templates")

    public private(set) var templates: [Template] = []
    /// The template being edited; nil while a new one is being written.
    public private(set) var editingID: Int64?
    public var name = ""
    public var body = ""
    /// The last problem, in words for the user; nil when there is none.
    public private(set) var message: String?

    private let store: TemplateStore

    public init(store: TemplateStore) {
        self.store = store
    }

    /// Reads the templates again. The template being edited stays selected while it exists.
    public func reload() {
        do {
            templates = try store.list()
        } catch {
            Self.logger.error(
                "Loading templates failed: \(String(describing: error), privacy: .public)")
            templates = []
            message = "Die Templates konnten nicht geladen werden."
        }
        if let editingID, !templates.contains(where: { $0.id == editingID }) {
            startNew()
        }
    }

    public func startNew() {
        editingID = nil
        name = ""
        body = ""
        message = nil
    }

    /// Selects a template for editing; nil starts a new one.
    public func select(_ id: Int64?) {
        guard let id, let template = templates.first(where: { $0.id == id }) else {
            startNew()
            return
        }
        editingID = template.id
        name = template.name
        body = template.body
        message = nil
    }

    public func save() {
        do {
            let saved: Template
            if let editingID {
                saved = try store.update(id: editingID, name: name, body: body)
            } else {
                saved = try store.add(name: name, body: body)
            }
            editingID = saved.id
            message = nil
            reload()
        } catch let error as TemplateError {
            message = Self.message(for: error)
        } catch {
            Self.logger.error(
                "Saving a template failed: \(String(describing: error), privacy: .public)")
            message = "Das Template konnte nicht gespeichert werden."
        }
    }

    /// Deletes a template by id without selecting it first: selecting overwrites the unsaved
    /// name and text of the editor, so deleting another row must not go through it. Deleting the
    /// template being edited resets the editor to a new draft.
    public func delete(id: Int64) {
        do {
            try store.delete(id: id)
        } catch {
            Self.logger.error(
                "Deleting a template failed: \(String(describing: error), privacy: .public)")
            message = "Das Template konnte nicht gelöscht werden."
            return
        }
        if editingID == id { startNew() }
        reload()
    }

    private static func message(for error: TemplateError) -> String {
        switch error {
        case .emptyName: "Der Name ist leer."
        case .nameTooLong: "Der Name ist zu lang."
        case .emptyBody: "Der Text ist leer."
        case .bodyTooLong: "Der Text ist zu lang."
        case .notFound: "Das Template existiert nicht mehr."
        }
    }
}
