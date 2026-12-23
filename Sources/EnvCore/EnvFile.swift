import Foundation

/// One `KEY=value` pair.
public struct EnvEntry: Equatable {
    public var key: String
    public var value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// Reads and writes `.env` text, whether pasted or dropped in as a file.
public enum EnvFile {
    /// Skips blank lines, comments and lines that aren't a pair.
    /// A repeated key keeps its first position and its last value, as dotenv does.
    public static func parse(_ text: String) -> [EnvEntry] {
        let text = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
        var lines = text.components(separatedBy: "\n")[...]
        var entries: [EnvEntry] = []

        while let line = lines.popFirst() {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("export ") {
                trimmed = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            }
            guard !trimmed.hasPrefix("#"), let equals = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
            guard isValidKey(key) else { continue }
            let raw = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            let value = readValue(raw, continuingIn: &lines)

            if let index = entries.firstIndex(where: { $0.key == key }) {
                entries[index].value = value
            } else {
                entries.append(EnvEntry(key: key, value: value))
            }
        }
        return entries
    }

    /// Text ready to save as a `.env` file. Values are quoted only when they need it.
    public static func export(_ entries: [EnvEntry]) -> String {
        entries.map { "\($0.key)=\(quoted($0.value))\n" }.joined()
    }

    public static func isValidKey(_ key: String) -> Bool {
        key.range(of: "^[A-Za-z_][A-Za-z0-9_.]*$", options: .regularExpression) != nil
    }

    private static func readValue(_ raw: String, continuingIn lines: inout ArraySlice<String>) -> String {
        guard let quote = raw.first, quote == "\"" || quote == "'" else {
            return withoutComment(raw)
        }
        var body = String(raw.dropFirst())
        var rest = lines
        // A quoted value may span lines, such as a private key.
        while true {
            if let end = closingQuote(quote, in: body) {
                lines = rest
                let value = String(body[..<end])
                return quote == "\"" ? unescaped(value) : value
            }
            guard let next = rest.popFirst() else { return withoutComment(raw) }
            body += "\n" + next
        }
    }

    private static func closingQuote(_ quote: Character, in text: String) -> String.Index? {
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "\\", quote == "\"" {
                index = text.index(after: index)
                if index == text.endIndex { return nil }
            } else if text[index] == quote {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// `#` starts a comment only at the start or after a space, so `a#b` is kept whole.
    private static func withoutComment(_ raw: String) -> String {
        guard let range = raw.range(of: "(^|\\s)#", options: .regularExpression) else { return raw }
        return raw[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
    }

    private static func unescaped(_ value: String) -> String {
        var result = ""
        var characters = value.makeIterator()
        while let character = characters.next() {
            guard character == "\\" else { result.append(character); continue }
            switch characters.next() {
            case "n": result.append("\n")
            case "r": result.append("\r")
            case "t": result.append("\t")
            case "\"": result.append("\"")
            case "\\": result.append("\\")
            case let other?: result.append("\\"); result.append(other)
            case nil: result.append("\\")
            }
        }
        return result
    }

    private static func quoted(_ value: String) -> String {
        guard value.range(of: "[\\s#\"'\\\\]", options: .regularExpression) != nil else { return value }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"\(escaped)\""
    }
}
