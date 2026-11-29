import Foundation

public enum CustomFilterError: Error, Equatable {
    case emptyName
    case nameTooLong
    case groupTooLong
    case noSteps
    case tooManySteps
    case emptyFindText
    case parameterTooLong
    /// The shortcut is not one word of letters, digits, `-` or `_`, or is too long.
    case invalidShortcut
    /// Another filter (`holder`) already uses the shortcut; built-in filters hold their key names.
    case shortcutTaken(shortcut: String, holder: String)
    case notFound
    /// Running the filter would produce more text than `CustomFilter.outputLimit` allows.
    case outputTooLarge
    /// The text is longer than `CustomFilter.maximumInputBytes`; a custom filter is not run on it.
    case inputTooLarge
}

public enum FilterImportError: Error, Equatable {
    case tooLarge
    case notJSON
    case wrongFormat
    case unsupportedVersion(Int)
    case tooManyFilters
    /// The filter at this 1-based position is not valid.
    case invalidFilter(position: Int, reason: CustomFilterError)
    /// Two filters of the file share a name.
    case duplicateName(String)
}

/// The JSON file used to share filters and the form they are stored in.
struct FilterDocument: Codable {
    static let format = "clipknot-filters"
    static let currentVersion = 1

    var format: String
    var version: Int
    var filters: [CustomFilter]
}

/// The user's custom filters with validation, shortcut conflicts and the JSON export and import.
/// A value type: a failed change leaves it untouched.
public struct CustomFilterLibrary: Equatable, Sendable {
    public static let maximumNameLength = 100
    public static let maximumShortcutLength = 32
    public static let maximumSteps = 20
    public static let maximumFilters = 500
    public static let maximumImportBytes = 1_000_000

    public private(set) var filters: [CustomFilter]

    public init(filters: [CustomFilter] = []) {
        self.filters = filters
    }

    // MARK: - Validation

    /// The normalised filter (trimmed names, lower-case shortcut) or the first problem.
    public func validated(_ filter: CustomFilter) throws -> CustomFilter {
        var result = filter
        result.name = filter.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.name.isEmpty else { throw CustomFilterError.emptyName }
        guard result.name.count <= Self.maximumNameLength else {
            throw CustomFilterError.nameTooLong
        }
        let group = filter.group.trimmingCharacters(in: .whitespacesAndNewlines)
        result.group = group.isEmpty ? CustomFilter.defaultGroup : group
        guard result.group.count <= Self.maximumNameLength else {
            throw CustomFilterError.groupTooLong
        }
        guard !result.steps.isEmpty else { throw CustomFilterError.noSteps }
        guard result.steps.count <= Self.maximumSteps else { throw CustomFilterError.tooManySteps }
        for step in result.steps { try Self.validate(step) }
        result.shortcut = try Self.normalizedShortcut(filter.shortcut)
        if let shortcut = result.shortcut, let holder = holder(of: shortcut, excluding: result.id) {
            throw CustomFilterError.shortcutTaken(shortcut: shortcut, holder: holder)
        }
        return result
    }

    private static func validate(_ step: FilterStep) throws {
        let limit = FilterStep.maximumParameterLength
        switch step {
        case .builtIn: break
        case .prefix(let value), .suffix(let value):
            guard value.count <= limit else { throw CustomFilterError.parameterTooLong }
        case .replace(let find, let replacement):
            guard !find.isEmpty else { throw CustomFilterError.emptyFindText }
            guard find.count <= limit, replacement.count <= limit else {
                throw CustomFilterError.parameterTooLong
            }
        }
    }

    /// Lower-cased shortcut; empty input counts as none.
    public static func normalizedShortcut(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard trimmed.count <= maximumShortcutLength,
            trimmed.unicodeScalars.allSatisfy(allowed.contains)
        else { throw CustomFilterError.invalidShortcut }
        return trimmed
    }

    /// The name of whatever already uses the shortcut, a built-in filter included.
    public func holder(of shortcut: String, excluding id: UUID? = nil) -> String? {
        let key = shortcut.lowercased()
        if let builtIn = TextFilter.allCases.first(where: { $0.rawValue.lowercased() == key }) {
            return builtIn.title
        }
        return filters.first { $0.id != id && $0.shortcut == key }?.name
    }

    // MARK: - Changes

    /// Adds the filter, or replaces the one with the same id.
    @discardableResult
    public mutating func save(_ filter: CustomFilter) throws -> CustomFilter {
        let valid = try validated(filter)
        if let index = filters.firstIndex(where: { $0.id == valid.id }) {
            filters[index] = valid
        } else {
            guard filters.count < Self.maximumFilters else {
                throw FilterImportError.tooManyFilters
            }
            filters.append(valid)
        }
        return valid
    }

    public mutating func delete(id: UUID) throws {
        guard filters.contains(where: { $0.id == id }) else { throw CustomFilterError.notFound }
        filters.removeAll { $0.id == id }
    }

    /// The filter a shortcut names, case-insensitively and ignoring surrounding whitespace.
    public func filter(forShortcut shortcut: String) -> CustomFilter? {
        let key = shortcut.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        return filters.first { $0.shortcut == key }
    }

    /// The filters by group; groups and the filters in them sorted by name, ignoring case.
    public var groups: [(name: String, filters: [CustomFilter])] {
        Dictionary(grouping: filters, by: \.group)
            .map { (name: $0.key, filters: $0.value.sorted(by: Self.byName)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func byName(_ lhs: CustomFilter, _ rhs: CustomFilter) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    // MARK: - Export and import

    /// The JSON file for the chosen filters, or for all of them.
    public func exportData(ids: Set<UUID>? = nil) throws -> Data {
        let chosen = filters.filter { ids?.contains($0.id) ?? true }
        let document = FilterDocument(
            format: FilterDocument.format, version: FilterDocument.currentVersion, filters: chosen)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }

    /// Reads a file written by `exportData` and adds its filters under new ids. The file is
    /// checked as a whole: one invalid filter, a shortcut that is already in use, or a name that
    /// appears twice in the file rejects it and nothing is added. A name that already exists in
    /// the library gets the suffix " (importiert)".
    @discardableResult
    public mutating func importData(_ data: Data) throws -> [CustomFilter] {
        guard data.count <= Self.maximumImportBytes else { throw FilterImportError.tooLarge }
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
            throw FilterImportError.notJSON
        }
        let document: FilterDocument
        do {
            document = try JSONDecoder().decode(FilterDocument.self, from: data)
        } catch {
            throw FilterImportError.wrongFormat
        }
        guard document.format == FilterDocument.format else { throw FilterImportError.wrongFormat }
        guard document.version == FilterDocument.currentVersion else {
            throw FilterImportError.unsupportedVersion(document.version)
        }
        guard filters.count + document.filters.count <= Self.maximumFilters else {
            throw FilterImportError.tooManyFilters
        }
        var candidate = self
        var seenNames = Set<String>()
        var added: [CustomFilter] = []
        for (offset, incoming) in document.filters.enumerated() {
            let name = incoming.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard seenNames.insert(name.lowercased()).inserted else {
                throw FilterImportError.duplicateName(incoming.name)
            }
            var fresh = incoming
            fresh.id = UUID()
            if candidate.filters.contains(where: { $0.name.lowercased() == name.lowercased() }) {
                // Keep the renamed filter within the name limit so a long name still imports.
                let suffix = " (importiert)"
                fresh.name = String(name.prefix(Self.maximumNameLength - suffix.count)) + suffix
            }
            do {
                added.append(try candidate.save(fresh))
            } catch let error as CustomFilterError {
                throw FilterImportError.invalidFilter(position: offset + 1, reason: error)
            }
        }
        self = candidate
        return added
    }
}

/// Keeps the custom filters in the settings of the encrypted database, so no schema change is
/// needed.
public struct CustomFilterStore: Sendable {
    static let settingsKey = "customFilters"
    private let settings: SettingsStore

    public init(settings: SettingsStore) {
        self.settings = settings
    }

    /// The stored library. Unreadable stored data throws instead of reading as empty, so the
    /// next save does not silently wipe it.
    public func load() throws -> CustomFilterLibrary {
        guard let json = try settings.string(Self.settingsKey) else { return CustomFilterLibrary() }
        let document = try JSONDecoder().decode(FilterDocument.self, from: Data(json.utf8))
        return CustomFilterLibrary(filters: document.filters)
    }

    public func save(_ library: CustomFilterLibrary) throws {
        let data = try library.exportData()
        try settings.set(String(decoding: data, as: UTF8.self), for: Self.settingsKey)
    }
}
