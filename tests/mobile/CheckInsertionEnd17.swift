@main struct CheckInsertionEnd17 {
    static func main() {
        func check(_ old: String, _ new: String, _ expected: String, _ selection: Range<Int>? = nil) {
            let range = selection.map { old.index(old.startIndex, offsetBy: $0.lowerBound)..<old.index(old.startIndex, offsetBy: $0.upperBound) }
            let point = encoreInsertionEnd17(old, new, range)
            precondition(String(new[..<point]) == expected)
        }
        check("", "文", "文")
        check("abc", "ac", "a")
        check("abc", "", "")
        check("ab", "a👩🏽‍💻b", "a👩🏽‍💻")
        check("aa", "aaa", "a", 0..<0)
        check("aabb", "a瓜b", "a瓜", 1..<3)
        check("abcdef", "abcde!", "abcde!", 0..<1)
        check("aaaa", "aaa", "a", 2..<2)
        check("文文文", "文文", "文", 2..<2)
        check("aaaab", "aaab", "", 0..<0)
        check("a👨‍👩‍👧👨‍👩‍👧b", "a👨‍👩‍👧b", "a", 2..<2)
        check("aab", "ab", "a", 2..<2)
        check("aabc", "aac", "aa", 2..<2)
        let original = "e\u{301}xy", normalized = "éxy"
        let pos = original.index(after: original.startIndex)
        precondition(encoreAcceptedInsertion17(original, original, pos..<pos) == nil)
        precondition(encoreAcceptedInsertion17(original, normalized, pos..<pos) == normalized.index(after: normalized.startIndex))
        let formatted = "aXb"
        precondition(encoreAcceptedInsertion17("ab", formatted, nil) == formatted.index(before: formatted.endIndex))
        print("Verified edit positions for replacements, repeated characters and emoji")
    }
}
