import Foundation

/// How Music compares and searches text: accents, case, width, apostrophes and punctuation do not matter, "&" reads as "and", and every script keeps
/// its letters. Matching, importing and the local library all use this one function, so the same title always folds to the same words.
enum MusicText {
    static func normalize(_ s: String) -> String {
        // Most titles and names are plain ASCII: the same rules on bytes, without decomposition, a character-set lookup or a string per letter.
        if s.utf8.allSatisfy({ $0 < 0x80 }) { return asciiNormalize(s) }
        return unicodeNormalize(s)
    }

    /// `unicodeNormalize` for ASCII-only text, byte for byte the same result (checked against it in the tests).
    static func asciiNormalize(_ s: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count + 8)
        var pendingSpace = false
        func emit(_ b: UInt8) {
            if pendingSpace, !out.isEmpty { out.append(0x20) }
            pendingSpace = false
            out.append(b)
        }
        for b in s.utf8 {
            switch b {
            case 0x41...0x5A: emit(b + 0x20)
            case 0x61...0x7A, 0x30...0x39: emit(b)
            case 0x27, 0x60: continue                                  // ' and ` join the word
            case 0x26: pendingSpace = true; emit(0x61); emit(0x6E); emit(0x64); pendingSpace = true   // & reads as "and"
            default: pendingSpace = true
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func unicodeNormalize(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for u in s.decomposedStringWithCompatibilityMapping.unicodeScalars {
            switch u.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: if !marksAreLetters(u) { continue }
            default: break
            }
            if u == "'" || u == "\u{2019}" || u == "\u{2018}" || u == "`" { continue }
            if u == "&" { out += " and "; continue }
            if CharacterSet.alphanumerics.contains(u) { out += String(u).lowercased() } else { out += " " }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    /// A mark that is part of a letter, not an accent: the vowel signs, the virama and the nasal marks of the Indic scripts (Devanagari, Bengali, Gurmukhi, Gujarati, Odia, Tamil, Telugu, Kannada, Malayalam, Sinhala),
    /// the vowel and tone marks of Thai and Lao, Tibetan, Myanmar and Khmer, and the voiced-sound marks of Japanese kana (か and が are different letters). Dropping these would make "కల" and "కాల", or "か" and "が",
    /// one word. The marks of Latin, Greek, Cyrillic, Arabic and Hebrew are accents or optional vowel points, and are still dropped, so "é" is "e".
    private static func marksAreLetters(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x0900...0x0DFF, 0x0E00...0x0EFF, 0x0F00...0x0FFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3099...0x309A: return true
        default: return false
        }
    }
}

