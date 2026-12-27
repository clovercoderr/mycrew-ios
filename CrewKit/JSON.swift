import Foundation

/// Loose JSON. Unknown fields, missing fields and changed types never throw; each model decides what it cannot do without.
enum JSON: Sendable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

    init(data: Data) throws { self.init(any: try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) }

    /// JSON kept as text inside another field.
    init(text: String) { self = (try? JSON(data: Data(text.utf8))) ?? .null }

    init(any value: Any) {
        switch value {
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let string as String: self = .string(string)
        case let array as [Any]: self = .array(array.map(JSON.init(any:)))
        case let object as [String: Any]: self = .object(object.mapValues(JSON.init(any:)))
        default: self = .null
        }
    }

    subscript(_ key: String) -> JSON {
        if case .object(let object) = self { return object[key] ?? .null }
        return .null
    }

    subscript<Field: RawRepresentable>(_ field: Field) -> JSON where Field.RawValue == String { self[field.rawValue] }

    var string: String? { if case .string(let value) = self { return value }; return nil }
    /// A string that says something; the server sends "" for "none".
    var text: String? { string.flatMap { $0.isEmpty ? nil : $0 } }
    var double: Double? { if case .number(let value) = self { return value }; return nil }
    var int: Int? { double.flatMap { Int(exactly: $0) } }
    var array: [JSON]? { if case .array(let value) = self { return value }; return nil }
    /// The entries of an object that are text.
    var strings: [String: String] { if case .object(let value) = self { return value.compactMapValues(\.string) }; return [:] }
    var isNull: Bool { self == .null }

    /// The server spells some flags "1" and "".
    var flag: Bool {
        switch self {
        case .bool(let value): value
        case .number(let value): value != 0
        case .string(let value): !["", "0", "false"].contains(value)
        default: false
        }
    }

    /// ISO text or Unix seconds.
    var date: Date? {
        if let double { return double > 0 ? Date(timeIntervalSince1970: double) : nil }
        guard let text else { return nil }
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }

    private var any: Any {
        switch self {
        case .null: NSNull()
        case .bool(let value): value
        case .number(let value): value
        case .string(let value): value
        case .array(let value): value.map(\.any)
        case .object(let value): value.mapValues(\.any)
        }
    }

    var data: Data { (try? JSONSerialization.data(withJSONObject: any, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data() }

    /// Readable text for a value whose shape is not known.
    var readable: String {
        if let string { return string }
        guard !isNull, let data = try? JSONSerialization.data(
            withJSONObject: any, options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
