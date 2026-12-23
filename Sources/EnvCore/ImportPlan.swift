import Foundation

/// What saving a pasted or dropped `.env` into one environment would do, for the user to
/// review first.
public struct ImportPlan: Equatable {
    public enum Change: Equatable {
        /// The key is new, or had no value here.
        case add
        /// The key is new but came without a value.
        case addEmpty
        case replace(old: String)
        case same
        /// The text has the key without a value, so the saved one stays.
        case keepExisting
    }

    public struct Row: Equatable, Identifiable {
        public let entry: EnvEntry
        public let change: Change
        public var id: String { entry.key }
    }

    public let rows: [Row]

    public init(entries: [EnvEntry], existing: [String: String], keys: [String]) {
        rows = entries.map { entry in
            let old = existing[entry.key] ?? ""
            let change: Change
            if entry.value == old {
                change = old.isEmpty && !keys.contains(entry.key) ? .addEmpty : .same
            } else if entry.value.isEmpty {
                change = .keepExisting
            } else {
                change = old.isEmpty ? .add : .replace(old: old)
            }
            return Row(entry: entry, change: change)
        }
    }

    public var replacedCount: Int {
        rows.filter { if case .replace = $0.change { return true } else { return false } }.count
    }

    /// False when saving would leave everything as it is.
    public var changesAnything: Bool {
        rows.contains { $0.change != .same && $0.change != .keepExisting }
    }
}
