import Foundation

/// Order-preserving JSON value. Windows FOCUS (System.Text.Json) data is read and
/// written through this type so that fields the Mac app does not know about are
/// kept byte-for-byte in meaning when the file is saved again.
public enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return Int(clamping: i)
        case .double(let d) where d.isFinite && abs(d) < 9.0e18: return Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: JSONObject? {
        if case .object(let o) = self { return o }
        return nil
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

public struct JSONPair: Equatable {
    public var key: String
    public var value: JSONValue
}

/// JSON object that keeps key order and looks keys up case-insensitively,
/// matching the Windows loader (PropertyNameCaseInsensitive = true).
public struct JSONObject: Equatable {
    public private(set) var pairs: [JSONPair]

    public init(_ pairs: [JSONPair] = []) {
        self.pairs = pairs
    }

    private func index(of key: String) -> Int? {
        if let exact = pairs.firstIndex(where: { $0.key == key }) {
            return exact
        }
        let lower = key.lowercased()
        return pairs.firstIndex(where: { $0.key.lowercased() == lower })
    }

    public subscript(key: String) -> JSONValue? {
        get {
            guard let i = index(of: key) else { return nil }
            return pairs[i].value
        }
        set {
            if let i = index(of: key) {
                if let newValue {
                    pairs[i].value = newValue
                } else {
                    pairs.remove(at: i)
                }
            } else if let newValue {
                pairs.append(JSONPair(key: key, value: newValue))
            }
        }
    }

    public var keys: [String] {
        pairs.map(\.key)
    }
}

public enum JSONError: Error, LocalizedError {
    case syntax(String, Int)

    public var errorDescription: String? {
        switch self {
        case .syntax(let message, let offset):
            return "JSON 형식 오류 (\(offset)바이트): \(message)"
        }
    }
}

// MARK: - Parser

public struct JSONParser {
    private let bytes: [UInt8]
    private var i = 0

    public static func parse(_ data: Data) throws -> JSONValue {
        var parser = JSONParser(bytes: [UInt8](data))
        // Skip a UTF-8 byte order mark if present.
        if parser.bytes.count >= 3, parser.bytes[0] == 0xEF, parser.bytes[1] == 0xBB, parser.bytes[2] == 0xBF {
            parser.i = 3
        }
        parser.skipWhitespace()
        let value = try parser.parseValue()
        parser.skipWhitespace()
        if parser.i != parser.bytes.count {
            throw JSONError.syntax("값 뒤에 불필요한 문자", parser.i)
        }
        return value
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    private mutating func skipWhitespace() {
        while i < bytes.count {
            let c = bytes[i]
            if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 {
                i += 1
            } else {
                break
            }
        }
    }

    private mutating func parseValue() throws -> JSONValue {
        guard i < bytes.count else { throw JSONError.syntax("예상치 못한 끝", i) }
        switch bytes[i] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expect("true"); return .bool(true)
        case UInt8(ascii: "f"): try expect("false"); return .bool(false)
        case UInt8(ascii: "n"): try expect("null"); return .null
        default: return try parseNumber()
        }
    }

    private mutating func expect(_ word: String) throws {
        let w = Array(word.utf8)
        guard i + w.count <= bytes.count, Array(bytes[i..<(i + w.count)]) == w else {
            throw JSONError.syntax("'\(word)' 예상", i)
        }
        i += w.count
    }

    private mutating func parseObject() throws -> JSONValue {
        i += 1
        var pairs: [JSONPair] = []
        skipWhitespace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "}") {
            i += 1
            return .object(JSONObject(pairs))
        }
        while true {
            skipWhitespace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw JSONError.syntax("키 예상", i) }
            let key = try parseString()
            skipWhitespace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw JSONError.syntax("':' 예상", i) }
            i += 1
            skipWhitespace()
            let value = try parseValue()
            pairs.append(JSONPair(key: key, value: value))
            skipWhitespace()
            guard i < bytes.count else { throw JSONError.syntax("객체가 닫히지 않음", i) }
            if bytes[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if bytes[i] == UInt8(ascii: "}") {
                i += 1
                return .object(JSONObject(pairs))
            }
            throw JSONError.syntax("',' 또는 '}' 예상", i)
        }
    }

    private mutating func parseArray() throws -> JSONValue {
        i += 1
        var items: [JSONValue] = []
        skipWhitespace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "]") {
            i += 1
            return .array(items)
        }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            guard i < bytes.count else { throw JSONError.syntax("배열이 닫히지 않음", i) }
            if bytes[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if bytes[i] == UInt8(ascii: "]") {
                i += 1
                return .array(items)
            }
            throw JSONError.syntax("',' 또는 ']' 예상", i)
        }
    }

    private mutating func parseHex4() throws -> UInt32 {
        guard i + 4 <= bytes.count else { throw JSONError.syntax("유니코드 이스케이프 불완전", i) }
        var v: UInt32 = 0
        for _ in 0..<4 {
            let c = bytes[i]
            v <<= 4
            switch c {
            case 0x30...0x39: v += UInt32(c - 0x30)
            case 0x41...0x46: v += UInt32(c - 0x41 + 10)
            case 0x61...0x66: v += UInt32(c - 0x61 + 10)
            default: throw JSONError.syntax("잘못된 16진수", i)
            }
            i += 1
        }
        return v
    }

    private mutating func parseString() throws -> String {
        i += 1
        var out: [UInt8] = []
        while true {
            guard i < bytes.count else { throw JSONError.syntax("문자열이 닫히지 않음", i) }
            let c = bytes[i]
            if c == UInt8(ascii: "\"") {
                i += 1
                break
            }
            if c == UInt8(ascii: "\\") {
                i += 1
                guard i < bytes.count else { throw JSONError.syntax("이스케이프 불완전", i) }
                let e = bytes[i]
                i += 1
                switch e {
                case UInt8(ascii: "\""): out.append(0x22)
                case UInt8(ascii: "\\"): out.append(0x5C)
                case UInt8(ascii: "/"): out.append(0x2F)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"):
                    var scalar = try parseHex4()
                    if (0xD800...0xDBFF).contains(scalar) {
                        // Surrogate pair: .NET escapes non-BMP characters (emoji) this way.
                        if i + 6 <= bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                            i += 2
                            let low = try parseHex4()
                            if (0xDC00...0xDFFF).contains(low) {
                                scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                            } else {
                                scalar = 0xFFFD
                            }
                        } else {
                            scalar = 0xFFFD
                        }
                    } else if (0xDC00...0xDFFF).contains(scalar) {
                        scalar = 0xFFFD
                    }
                    let ch = Unicode.Scalar(scalar) ?? "\u{FFFD}"
                    out.append(contentsOf: Array(String(Character(ch)).utf8))
                default:
                    throw JSONError.syntax("알 수 없는 이스케이프", i)
                }
            } else {
                out.append(c)
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private mutating func parseNumber() throws -> JSONValue {
        let start = i
        var isDouble = false
        while i < bytes.count {
            let c = bytes[i]
            if (c >= 0x30 && c <= 0x39) || c == UInt8(ascii: "-") || c == UInt8(ascii: "+") {
                i += 1
            } else if c == UInt8(ascii: ".") || c == UInt8(ascii: "e") || c == UInt8(ascii: "E") {
                isDouble = true
                i += 1
            } else {
                break
            }
        }
        guard i > start else { throw JSONError.syntax("알 수 없는 값", i) }
        let text = String(decoding: bytes[start..<i], as: UTF8.self)
        if !isDouble, let v = Int64(text) {
            return .int(v)
        }
        guard let d = Double(text) else { throw JSONError.syntax("잘못된 숫자 \(text)", start) }
        return .double(d)
    }
}

// MARK: - Writer

public enum JSONWriter {
    /// Pretty prints with two-space indentation like WriteIndented = true.
    public static func data(_ value: JSONValue) -> Data {
        var out = ""
        write(value, indent: 0, into: &out)
        return Data(out.utf8)
    }

    private static func pad(_ n: Int) -> String {
        String(repeating: "  ", count: n)
    }

    private static func write(_ value: JSONValue, indent: Int, into out: inout String) {
        switch value {
        case .null:
            out += "null"
        case .bool(let b):
            out += b ? "true" : "false"
        case .int(let i):
            out += String(i)
        case .double(let d):
            if d.isFinite && d == d.rounded() && abs(d) < 1e15 {
                out += String(Int64(d))
            } else if d.isFinite {
                out += String(d)
            } else {
                out += "0"
            }
        case .string(let s):
            writeString(s, into: &out)
        case .array(let items):
            if items.isEmpty {
                out += "[]"
                return
            }
            out += "[\n"
            for (n, item) in items.enumerated() {
                out += pad(indent + 1)
                write(item, indent: indent + 1, into: &out)
                out += n == items.count - 1 ? "\n" : ",\n"
            }
            out += pad(indent) + "]"
        case .object(let obj):
            if obj.pairs.isEmpty {
                out += "{}"
                return
            }
            out += "{\n"
            for (n, pair) in obj.pairs.enumerated() {
                out += pad(indent + 1)
                writeString(pair.key, into: &out)
                out += ": "
                write(pair.value, indent: indent + 1, into: &out)
                out += n == obj.pairs.count - 1 ? "\n" : ",\n"
            }
            out += pad(indent) + "}"
        }
    }

    private static func writeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}
