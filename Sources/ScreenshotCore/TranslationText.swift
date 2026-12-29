//
//  TranslationText.swift
//  Preparing recognised text for translation: which way, which lines belong
//  together, and what stays as it is. No translation service in here.
//

import CoreGraphics
import Foundation

struct TextParagraph: Equatable {
    var text: String
    /// An empty line came before it.
    var gapBefore = false
}

enum TranslationDirection: Equatable {
    /// Chinese to English, or English to Simplified Chinese.
    case toEnglish, toChinese
}

// MARK: Direction and what to leave alone

enum TranslationText {
    static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0x20000...0x3FFFF).contains(v)
    }

    /// Links and email addresses.
    static func linkRanges(_ text: String) -> [Range<String.Index>] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
    }

    private static func matches(_ pattern: String, in text: String) -> [Range<String.Index>] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
    }

    /// Parts inside a paragraph that should come through unchanged: links,
    /// `code` and numbers.
    static func protectedRanges(_ text: String) -> [Range<String.Index>] {
        var result = linkRanges(text)
        for range in matches("`[^`]+`", in: text) + matches("\\d+(?:[.,:/\\-]\\d+)*%?", in: text)
        where !result.contains(where: { $0.overlaps(range) }) {
            result.append(range)
        }
        return result.sorted { $0.lowerBound < $1.lowerBound }
    }

    private static func withoutLinks(_ text: String) -> String {
        var result = text
        for range in linkRanges(text).reversed() { result.replaceSubrange(range, with: " ") }
        return result
    }

    /// Chinese characters and Latin words.
    static func counts(_ text: String) -> (han: Int, words: Int) {
        var han = 0, words = 0, inWord = false
        for scalar in withoutLinks(text).unicodeScalars {
            if isHan(scalar) {
                han += 1
                inWord = false
            } else if scalar.properties.isAlphabetic && scalar.value < 0x250 {
                if !inWord { words += 1 }
                inWord = true
            } else if scalar != "'" && scalar != "’" {
                inWord = false
            }
        }
        return (han, words)
    }

    /// At least as many Chinese characters as Latin words.
    static func isMainlyChinese(_ text: String) -> Bool {
        let (han, words) = counts(text)
        return han > 0 && han >= words
    }

    static func direction(of text: String) -> TranslationDirection {
        isMainlyChinese(text) ? .toEnglish : .toChinese
    }

    static func isTraditional(_ text: String) -> Bool {
        let han = counts(text).han
        guard han > 0, let simple = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false)
        else { return false }
        let changed = zip(text, simple).filter { $0 != $1 }.count
        return changed >= max(1, han / 20)
    }

    static func looksLikeCode(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard counts(text).han == 0 else { return false }
        let pattern = "[;{}]$|=>|->|==|!=|&&|\\|\\||\\(\\);?$|^\\$ |^(let|var|const)\\s+\\w+\\s*[:=]"
            + "|^(func|def)\\s+\\w+\\s*\\(|^(class|struct|enum)\\s+\\w+\\s*[:{(]|^import\\s+[\\w.]+$"
            + "|^(git (add|checkout|clone|commit|diff|fetch|log|merge|pull|push|rebase|status|switch)"
            + "|npm (ci|install|run|test)|brew (install|update|upgrade)|swift (build|run|test)"
            + "|sudo \\S+|curl -\\S+)( \\S+)*$|^cd \\S+$"
        return !matches(pattern, in: text).isEmpty
    }

    /// Whether a paragraph is shown as it is: already in the target language,
    /// or nothing but links, numbers or code.
    static func keeps(_ text: String, _ direction: TranslationDirection) -> Bool {
        if looksLikeCode(text) { return true }
        if !withoutLinks(text).contains(where: { $0.isLetter }) { return true }
        switch direction {
        case .toEnglish: return counts(text).han == 0
        case .toChinese: return counts(text).words == 0 || isMainlyChinese(text)
        }
    }

    /// Whether the letters and digits are all but the same.
    static func nearlySame(_ a: String, _ b: String) -> Bool {
        func bare(_ text: String) -> [Character] {
            Array(text.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(4000))
        }
        let x = bare(a), y = bare(b)
        let changes = y.difference(from: x)
        let most = max(changes.insertions.count, changes.removals.count)
        return Double(most) <= 0.15 * Double(max(x.count, y.count))
    }

    /// Splits at sentence ends, then spaces, so no request is over `limit`
    /// characters. The pieces put together give the text back.
    static func pieces(_ text: String, limit: Int) -> [String] {
        var rest = Substring(text), result: [String] = []
        while rest.count > limit {
            let head = rest.prefix(limit)
            var cut = head.indices.last { "。！？；".contains(head[$0]) }
            if cut == nil {
                cut = head.indices.last {
                    ".!?;".contains(head[$0]) && rest.index(after: $0) < rest.endIndex
                        && rest[rest.index(after: $0)] == " "
                }
            }
            if cut == nil { cut = head.lastIndex(of: " ") }
            let end = cut.map { rest.index(after: $0) } ?? head.endIndex
            result.append(String(rest[..<end]))
            rest = rest[end...]
        }
        if !rest.isEmpty { result.append(String(rest)) }
        return result
    }
}

// MARK: Paragraphs

enum ParagraphJoiner {
    static func isListItem(_ text: String) -> Bool {
        let pattern = "^\\s*([•·‣◦▪■●○□☐☑✓✔]|[-*–—+]\\s|\\d{1,3}[.)、]\\s*(?!\\d)|[（(]\\d{1,3}[)）]"
            + "|[a-zA-Z][.)]\\s|[一二三四五六七八九十]{1,3}、|[①-⑳])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.last.map { ".!?。！？…:：".contains($0) } ?? false
    }

    static func joined(_ a: String, _ b: String) -> String {
        guard let last = a.last, let first = b.first else { return a + b }
        if TextLayout.isCJK(last) && TextLayout.isCJK(first) { return a + b }
        // A hyphenated word broken at its hyphen.
        if last == "-", a.dropLast().last?.isLetter == true, first.isLowercase { return a + b }
        return a + " " + b
    }

    /// `result[i]`: line `i + 1` carries on the sentence or paragraph of line `i`.
    static func joins(_ lines: [TextLine]) -> [Bool] {
        guard lines.count > 1 else { return [] }
        var result: [Bool] = []
        // Of the paragraph so far: how far right it goes, and its first line.
        var right = lines[0].box.maxX, first = lines[0]
        for (a, b) in zip(lines, lines.dropFirst()) {
            let join = continues(a, b, right: max(right, b.box.maxX), first: first)
            result.append(join)
            if join {
                right = max(right, b.box.maxX)
            } else {
                right = b.box.maxX
                first = b
            }
        }
        return result
    }

    private static func continues(_ a: TextLine, _ b: TextLine, right: CGFloat, first: TextLine) -> Bool {
        let h = (a.box.height + b.box.height) / 2
        guard !b.gapBefore, h > 0,
              // A heading is bigger.
              min(a.box.height, b.box.height) >= 0.72 * max(a.box.height, b.box.height) else { return false }
        // Boxes are bottom left based. Chat bubbles leave more room than lines.
        let gap = a.box.minY - b.box.maxY
        guard gap >= -0.5 * h, gap <= 0.9 * h else { return false }
        guard !isListItem(b.text), !TranslationText.looksLikeCode(a.text),
              !TranslationText.looksLikeCode(b.text) else { return false }
        // Same left edge; a first line may be indented, and a list item's later
        // lines hang further in than its marker.
        let shift = b.box.minX - a.box.minX
        guard shift >= -2.5 * h, shift <= (isListItem(first.text) ? 2.5 * h : h) else { return false }
        // Wrapped onto a small letter: the sentence is plainly unfinished.
        if b.text.first?.isLowercase == true, !endsSentence(a.text), a.box.width >= 5 * h { return true }
        // Only a line that reaches the right of its block has wrapped.
        guard a.box.width >= 7 * h,
              a.box.maxX >= right - max(2.5 * h, 0.12 * (right - a.box.minX)) else { return false }
        return !(endsSentence(a.text) && a.box.maxX < right - 1.2 * h)
    }

    /// Paragraphs of `text`, which is what recognition gave (`layout`), perhaps
    /// edited. Where two neighbouring lines are still as recognised, their
    /// places on screen decide; elsewhere the words do.
    static func paragraphs(of text: String, layout: [TextLine]) -> [TextParagraph] {
        var known: [String: Bool] = [:]
        for (i, join) in joins(layout).enumerated() {
            let key = layout[i].text + "\n" + layout[i + 1].text
            if known[key] == nil { known[key] = join }
        }
        var result: [TextParagraph] = [], previous: String?, gap = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                gap = !result.isEmpty
                previous = nil
                continue
            }
            let join = previous.map { p in
                known[p + "\n" + line] ?? (!endsSentence(p) && !isListItem(line)
                    && !TranslationText.looksLikeCode(p) && !TranslationText.looksLikeCode(line)
                    && p.count >= (TranslationText.isMainlyChinese(p) ? 16 : 40))
            } ?? false
            if join, !result.isEmpty {
                result[result.count - 1].text = joined(result[result.count - 1].text, line)
            } else {
                result.append(TextParagraph(text: line, gapBefore: gap))
            }
            previous = line
            gap = false
        }
        return result
    }
}
