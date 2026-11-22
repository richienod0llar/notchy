/*
 * Notchy (DynamicIsland)
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

import Foundation

/// Adds or removes Notchy's notification hook in cmux's config (`~/.config/cmux/cmux.json`).
///
/// That file is JSONC and mostly commented-out settings, so re-serialising it would wipe
/// the user's comments. Instead it is edited as text: only the value of the top-level
/// `"notifications"` key is replaced (or the key is inserted), everything else is kept
/// byte-for-byte. Foundation-only so it can be checked outside the app.
enum CmuxConfigEditor {
    static let hookID = "notchy-notifications"
    /// Hooks installed by earlier Atoll builds; ours replaces them.
    static let legacyHookIDs: Set<String> = ["atoll-notifications"]

    enum EditError: LocalizedError {
        case unparseable
        case unsafeResult

        var errorDescription: String? {
            switch self {
            case .unparseable: return "cmux.json could not be read as JSON, so it was left unchanged."
            case .unsafeResult: return "cmux.json could not be updated safely, so it was left unchanged."
            }
        }
    }

    /// `text` with our hook added (`hookCommand != nil`) or removed (`nil`). Legacy Atoll hooks
    /// are always removed. Other hooks and notification settings are preserved.
    static func updatedConfig(_ text: String, hookCommand: String?) throws -> String {
        let root = try parse(text)
        var notifications = root["notifications"] as? [String: Any] ?? [:]
        let existingHooks = notifications["hooks"] as? [[String: Any]] ?? []
        var hooks = existingHooks.filter { hook in
            guard let id = hook["id"] as? String else { return true }
            return id != hookID && !legacyHookIDs.contains(id)
        }
        if let hookCommand {
            hooks.append(["id": hookID, "command": hookCommand, "enabled": true, "timeoutSeconds": 5])
        }
        if hookCommand == nil && hooks.count == existingHooks.count { return text } // nothing of ours there
        notifications["hooks"] = hooks

        let valueData = try JSONSerialization.data(withJSONObject: notifications, options: [.sortedKeys, .withoutEscapingSlashes])
        let value = String(decoding: valueData, as: UTF8.self)
        let units = Array(text.utf16)
        let ns = text as NSString

        let result: String
        if let range = topLevelValueRange(of: "notifications", in: units) {
            result = ns.replacingCharacters(in: range, with: value)
        } else {
            // Insert as the first key, right after the root brace: always valid, no comma hunting.
            let brace = skipTrivia(units, 0)
            guard brace < units.count, units[brace] == ascii("{") else { throw EditError.unparseable }
            let entry = "\n  \"notifications\": \(value)" + (root.isEmpty ? "\n" : ",")
            result = ns.replacingCharacters(in: NSRange(location: brace + 1, length: 0), with: entry)
        }

        // Never hand back something cmux can't read, or that lost other settings.
        guard let reparsed = try? parse(result),
              Set(reparsed.keys).subtracting(["notifications"]) == Set(root.keys).subtracting(["notifications"])
        else { throw EditError.unsafeResult }
        return result
    }

    static func parse(_ text: String) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.json5Allowed]),
              let root = object as? [String: Any] else { throw EditError.unparseable }
        return root
    }

    // MARK: - JSONC scanning (UTF-16 offsets, so results map straight onto NSString ranges)

    private static func ascii(_ c: Unicode.Scalar) -> UInt16 { UInt16(c.value) }

    private static let quote = ascii("\""), backslash = ascii("\\"), slash = ascii("/")
    private static let star = ascii("*"), newline = ascii("\n"), colon = ascii(":")
    private static let openers: Set<UInt16> = [ascii("{"), ascii("[")]
    private static let closers: Set<UInt16> = [ascii("}"), ascii("]")]
    private static let whitespace: Set<UInt16> = [ascii(" "), ascii("\t"), ascii("\r"), ascii("\n")]
    private static let literalEnd = whitespace.union([ascii(","), ascii("}"), ascii("]")])

    /// Range of the value of a key in the root object, ignoring keys in strings, comments and nested objects.
    static func topLevelValueRange(of key: String, in u: [UInt16]) -> NSRange? {
        var i = 0, depth = 0
        var lastString: String?
        while i < u.count {
            if let end = commentEnd(u, i) { i = end; continue }
            let c = u[i]
            if c == quote {
                let end = stringEnd(u, i)
                if depth == 1 { lastString = String(utf16CodeUnits: Array(u[(i + 1)..<max(i + 1, end - 1)]), count: max(0, end - i - 2)) }
                i = end
                continue
            }
            if c == colon && depth == 1 {
                if lastString == key {
                    let start = skipTrivia(u, i + 1)
                    return NSRange(location: start, length: valueEnd(u, start) - start)
                }
                lastString = nil
            } else if openers.contains(c) {
                depth += 1
            } else if closers.contains(c) {
                depth -= 1
            }
            i += 1
        }
        return nil
    }

    /// Index just past a `//` or `/* */` comment starting at `i`, or nil if none starts there.
    private static func commentEnd(_ u: [UInt16], _ i: Int) -> Int? {
        guard i + 1 < u.count, u[i] == slash else { return nil }
        if u[i + 1] == slash {
            var j = i + 2
            while j < u.count && u[j] != newline { j += 1 }
            return j
        }
        if u[i + 1] == star {
            var j = i + 2
            while j + 1 < u.count && !(u[j] == star && u[j + 1] == slash) { j += 1 }
            return min(j + 2, u.count)
        }
        return nil
    }

    /// Index just past the closing quote of the string starting at `i`.
    private static func stringEnd(_ u: [UInt16], _ i: Int) -> Int {
        var j = i + 1
        while j < u.count {
            if u[j] == backslash { j += 2; continue }
            if u[j] == quote { return j + 1 }
            j += 1
        }
        return u.count
    }

    static func skipTrivia(_ u: [UInt16], _ i: Int) -> Int {
        var j = i
        while j < u.count {
            if let end = commentEnd(u, j) { j = end; continue }
            guard whitespace.contains(u[j]) else { break }
            j += 1
        }
        return j
    }

    /// Index just past the JSON value starting at `i`.
    private static func valueEnd(_ u: [UInt16], _ i: Int) -> Int {
        guard i < u.count else { return i }
        if u[i] == quote { return stringEnd(u, i) }
        if openers.contains(u[i]) {
            var j = i, depth = 0
            while j < u.count {
                if let end = commentEnd(u, j) { j = end; continue }
                if u[j] == quote { j = stringEnd(u, j); continue }
                if openers.contains(u[j]) { depth += 1 }
                if closers.contains(u[j]) { depth -= 1; if depth == 0 { return j + 1 } }
                j += 1
            }
            return u.count
        }
        var j = i
        while j < u.count && !literalEnd.contains(u[j]) && commentEnd(u, j) == nil { j += 1 }
        return j
    }
}
