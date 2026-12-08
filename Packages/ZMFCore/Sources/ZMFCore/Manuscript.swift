import Foundation

public struct Chapter: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var title: String
    public var body: String
    public var wordCount: Int { body.split { $0.isWhitespace }.count }
}

public enum ScriptSegmentKind: String, Codable, Sendable { case narration, dialogue }

public struct ScriptSegment: Codable, Sendable, Equatable {
    public var kind: ScriptSegmentKind
    /// Attributed speaker for dialogue, nil when unknown.
    public var speaker: String?
    public var text: String
}

public enum ManuscriptParser {
    static let chapterPattern = #"^\s*(?:#{1,2}\s+.+|(?:chapter|CHAPTER|Chapter)\s+(?:\d+|[IVXLCDM]+|[A-Za-z\-]+)\b.*|(?:PROLOGUE|EPILOGUE|Prologue|Epilogue)\b.*)\s*$"#

    /// Removes common Markdown syntax for narration while keeping headings as lines.
    public static func stripMarkdown(_ s: String) -> String {
        var out = s
        let rules: [(String, String)] = [
            (#"!\[[^\]]*\]\([^)]*\)"#, ""),
            (#"\[([^\]]+)\]\([^)]*\)"#, "$1"),
            (#"(\*\*|__)(.+?)\1"#, "$2"),
            (#"(\*|_)(.+?)\1"#, "$2"),
            (#"`{1,3}"#, ""),
            (#"(?m)^>\s?"#, ""),
            (#"(?m)^\s*[-*+]\s+"#, ""),
        ]
        for (p, t) in rules {
            if let re = try? NSRegularExpression(pattern: p) {
                out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: t)
            }
        }
        return out
    }

    public static func chapters(in text: String) -> [Chapter] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard let re = try? NSRegularExpression(pattern: chapterPattern) else {
            return [Chapter(index: 0, title: "Chapter 1", body: normalized)]
        }
        var chapters: [Chapter] = []
        var title: String?
        var buffer: [String] = []
        func flush() {
            let body = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty || title != nil {
                if !body.isEmpty {
                    chapters.append(Chapter(index: chapters.count, title: title ?? "Opening", body: body))
                }
            }
            buffer = []
        }
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            if line.count < 80, re.firstMatch(in: line, range: range) != nil {
                flush()
                title = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            } else {
                buffer.append(line)
            }
        }
        flush()
        if chapters.isEmpty {
            let body = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? [] : [Chapter(index: 0, title: "Chapter 1", body: body)]
        }
        return chapters
    }

    static let speechVerbs = "said|asked|replied|shouted|whispered|answered|called|cried|muttered|added|yelled|laughed|snapped|explained|continued|began|murmured|insisted|exclaimed"

    /// Splits prose into narration and quoted dialogue, attributing speakers from
    /// patterns like “…,” Anna said / said Anna / Anna said, “…”.
    public static func segments(_ text: String) -> [ScriptSegment] {
        let s = text.replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
        guard let quoteRe = try? NSRegularExpression(pattern: #""([^"]+)""#) else { return [] }
        let after = try? NSRegularExpression(pattern: #"^\s*,?\s*(?:([A-Z][a-zA-Z'\-]+(?:\s[A-Z][a-zA-Z'\-]+)?)\s+(?:\#(speechVerbs))|(?:\#(speechVerbs))\s+([A-Z][a-zA-Z'\-]+(?:\s[A-Z][a-zA-Z'\-]+)?))"#)
        let before = try? NSRegularExpression(pattern: #"([A-Z][a-zA-Z'\-]+(?:\s[A-Z][a-zA-Z'\-]+)?)\s+(?:\#(speechVerbs))\s*,?\s*:?\s*$"#)
        let ns = s as NSString
        var out: [ScriptSegment] = []
        var cursor = 0
        var lastSpeaker: String?
        let pronouns: Set<String> = ["He", "She", "They", "I", "We", "It", "You", "The", "Then", "But", "And"]
        for m in quoteRe.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let pre = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            let quote = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let restStart = m.range.location + m.range.length
            let rest = ns.substring(from: restStart)
            var speaker: String?
            if let a = after, let am = a.firstMatch(in: rest, range: NSRange(location: 0, length: min((rest as NSString).length, 80))) {
                for g in [1, 2] where am.range(at: g).location != NSNotFound {
                    speaker = (rest as NSString).substring(with: am.range(at: g))
                }
            }
            if speaker == nil, let b = before {
                let tail = String(pre.suffix(60))
                if let bm = b.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) {
                    speaker = (tail as NSString).substring(with: bm.range(at: 1))
                }
            }
            if let sp = speaker, pronouns.contains(String(sp.split(separator: " ").first ?? "")) { speaker = nil }
            let preTrim = pre.trimmingCharacters(in: .whitespacesAndNewlines)
            if !preTrim.isEmpty && preTrim.rangeOfCharacter(from: .letters) != nil {
                out.append(ScriptSegment(kind: .narration, speaker: nil, text: preTrim))
            }
            if !quote.isEmpty {
                out.append(ScriptSegment(kind: .dialogue, speaker: speaker, text: quote))
                if speaker != nil { lastSpeaker = speaker }
            }
            cursor = restStart
        }
        _ = lastSpeaker
        let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty && tail.rangeOfCharacter(from: .letters) != nil {
            out.append(ScriptSegment(kind: .narration, speaker: nil, text: tail))
        }
        return out
    }

    /// Characters ordered by number of attributed lines.
    public static func characters(in segments: [ScriptSegment]) -> [(name: String, lines: Int)] {
        var counts: [String: Int] = [:]
        for s in segments { if let sp = s.speaker { counts[sp, default: 0] += 1 } }
        return counts.map { (name: $0.key, lines: $0.value) }.sorted { $0.lines == $1.lines ? $0.name < $1.name : $0.lines > $1.lines }
    }

    /// Splits text into sentence-bounded chunks no longer than `maxCharacters`,
    /// the unit for resumable speech rendering.
    public static func chunks(_ text: String, maxCharacters: Int = 300) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .localized]) { sub, _, _, _ in
            if let t = sub?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { sentences.append(t) }
        }
        if sentences.isEmpty {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { sentences = [t] }
        }
        var out: [String] = []
        var cur = ""
        for s in sentences {
            if s.count > maxCharacters {
                if !cur.isEmpty { out.append(cur); cur = "" }
                var words = ""
                for w in s.split(separator: " ") {
                    if words.count + w.count + 1 > maxCharacters, !words.isEmpty { out.append(words); words = "" }
                    words += words.isEmpty ? String(w) : " " + w
                }
                if !words.isEmpty { out.append(words) }
            } else if cur.count + s.count + 1 > maxCharacters {
                out.append(cur)
                cur = s
            } else {
                cur += cur.isEmpty ? s : " " + s
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Strips HTML/XHTML to readable text (used for EPUB chapters).
    public static func htmlToText(_ html: String) -> String {
        var s = html
        let rules: [(String, String)] = [
            (#"(?is)<(script|style|head)[^>]*>.*?</\1>"#, ""),
            (#"(?i)<br\s*/?>"#, "\n"),
            (#"(?i)</(p|div|h[1-6]|li|blockquote)>"#, "\n\n"),
            (#"(?i)<h[1-6][^>]*>"#, "\n\n## "),
            (#"<[^>]+>"#, ""),
            (#"[ \t]+"#, " "),
            (#"\n{3,}"#, "\n\n"),
        ]
        for (p, t) in rules {
            if let re = try? NSRegularExpression(pattern: p) {
                s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
            }
        }
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
                        "&#8220;": "\u{201C}", "&#8221;": "\u{201D}", "&#8217;": "\u{2019}", "&#8212;": "\u{2014}", "&mdash;": "\u{2014}",
                        "&rsquo;": "\u{2019}", "&lsquo;": "\u{2018}", "&ldquo;": "\u{201C}", "&rdquo;": "\u{201D}", "&hellip;": "\u{2026}"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - ZIP / EPUB

/// Minimal ZIP reader (central directory, stored and deflated entries). The
/// raw-DEFLATE decoder is injected so the app can use Apple's Compression framework.
public struct ZipArchive: Sendable {
    public enum ZipError: Error { case notZip, unsupportedMethod(Int), corrupt, encrypted }
    public typealias Inflater = @Sendable (_ compressed: Data, _ uncompressedSize: Int) throws -> Data

    public struct Entry: Sendable { public var path: String; var method: Int; var flags: Int; var compressedSize: Int; var size: Int; var localOffset: Int }

    public let data: Data
    public let entries: [String: Entry]
    let inflater: Inflater?

    public init(data: Data, inflater: Inflater?) throws {
        self.data = data
        self.inflater = inflater
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard b.count >= 22 else { throw ZipError.notZip }
        var eocd = -1
        var i = b.count - 22
        while i >= max(0, b.count - 65_557) {
            if b[i] == 0x50 && b[i + 1] == 0x4B && b[i + 2] == 0x05 && b[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        var map: [String: Entry] = [:]
        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x02014B50 else { throw ZipError.corrupt }
            let flags = u16(p + 8), method = u16(p + 10)
            let csize = u32(p + 20), usize = u32(p + 24)
            let nlen = u16(p + 28), xlen = u16(p + 30), clen = u16(p + 32)
            let local = u32(p + 42)
            guard p + 46 + nlen <= b.count else { throw ZipError.corrupt }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            map[name] = Entry(path: name, method: method, flags: flags, compressedSize: csize, size: usize, localOffset: local)
            p += 46 + nlen + xlen + clen
        }
        self.entries = map
    }

    public func read(_ path: String) throws -> Data {
        guard let e = entries[path] else { throw ZipError.corrupt }
        if e.flags & 1 != 0 { throw ZipError.encrypted }
        let b = data
        let base = b.startIndex
        guard e.localOffset + 30 <= b.count else { throw ZipError.corrupt }
        func u16(_ o: Int) -> Int { Int(b[base + o]) | Int(b[base + o + 1]) << 8 }
        let start = e.localOffset + 30 + u16(e.localOffset + 26) + u16(e.localOffset + 28)
        guard start + e.compressedSize <= b.count else { throw ZipError.corrupt }
        let raw = b.subdata(in: (base + start)..<(base + start + e.compressedSize))
        switch e.method {
        case 0: return raw
        case 8:
            guard let inflate = inflater else { throw ZipError.unsupportedMethod(8) }
            return try inflate(raw, e.size)
        default: throw ZipError.unsupportedMethod(e.method)
        }
    }
}

public enum EPUBReader {
    public enum EPUBError: Error { case missingContainer, missingPackage, drmProtected }

    static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    static func attribute(_ name: String, in tag: String) -> String? {
        firstMatch(#"\b"# + name + #"\s*=\s*["']([^"']+)["']"#, in: tag)
    }

    /// Returns the book title and its spine documents converted to plain text.
    public static func read(_ zip: ZipArchive) throws -> (title: String?, text: String) {
        if zip.entries["META-INF/encryption.xml"] != nil || zip.entries["META-INF/rights.xml"] != nil {
            throw EPUBError.drmProtected
        }
        guard let containerData = try? zip.read("META-INF/container.xml") else { throw EPUBError.missingContainer }
        let container = String(decoding: containerData, as: UTF8.self)
        guard let opfPath = firstMatch(#"full-path\s*=\s*["']([^"']+)["']"#, in: container) else { throw EPUBError.missingPackage }
        let opf = String(decoding: try zip.read(opfPath), as: UTF8.self)
        let baseDir = opfPath.contains("/") ? String(opfPath[..<opfPath.lastIndex(of: "/")!]) + "/" : ""
        let title = firstMatch(#"<dc:title[^>]*>([^<]+)</dc:title>"#, in: opf)

        var manifest: [String: String] = [:]
        if let re = try? NSRegularExpression(pattern: #"<item\b[^>]*>"#, options: [.caseInsensitive]) {
            for m in re.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) {
                guard let r = Range(m.range, in: opf) else { continue }
                let tag = String(opf[r])
                if let id = attribute("id", in: tag), let href = attribute("href", in: tag) { manifest[id] = href }
            }
        }
        var parts: [String] = []
        if let re = try? NSRegularExpression(pattern: #"<itemref\b[^>]*>"#, options: [.caseInsensitive]) {
            for m in re.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) {
                guard let r = Range(m.range, in: opf) else { continue }
                let tag = String(opf[r])
                guard let idref = attribute("idref", in: tag), let href = manifest[idref] else { continue }
                let path = (baseDir + (href.removingPercentEncoding ?? href))
                if let d = try? zip.read(path) {
                    let t = ManuscriptParser.htmlToText(String(decoding: d, as: UTF8.self))
                    if !t.isEmpty { parts.append(t) }
                }
            }
        }
        return (title, parts.joined(separator: "\n\n"))
    }
}
