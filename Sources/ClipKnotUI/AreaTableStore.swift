import Foundation

/// Remembers, per area, how the user set up a table: the sort order and the column widths, order
/// and visibility. The values are stored as JSON under one key per area and table setting, so a
/// stored value that no longer decodes (after a column was renamed or removed) is dropped and the
/// default applies again.
struct AreaTableStore {
    let area: String
    var defaults: UserDefaults = .standard

    enum Setting: String {
        case sort
        /// The raw value is not "columns": the layouts stored under that name carry the widths of
        /// the old column presets and would keep the first column from filling the table.
        case columns = "columnLayout"
    }

    private func key(_ setting: Setting) -> String { "areaTable.\(area).\(setting.rawValue)" }

    func load<Value: Decodable>(_ setting: Setting, as type: Value.Type = Value.self) -> Value? {
        guard let data = defaults.data(forKey: key(setting)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func save<Value: Encodable>(_ value: Value, as setting: Setting) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key(setting))
    }
}
