// Use extended grapheme clusters. An index saved before a programmatic
// replacement may no longer be a character boundary in the current text.
func encoreInsertionEnd17(_ old: String, _ new: String, _ selection: Range<String.Index>?) -> String.Index {
    if let range = selection,
       range.lowerBound >= old.startIndex, range.upperBound <= old.endIndex,
       let start = range.lowerBound.samePosition(in: old),
       let end = range.upperBound.samePosition(in: old) {
        let head = old[..<start], tail = old[end...]
        if new.hasPrefix(String(head)), new.hasSuffix(String(tail)),
           let point = new.index(new.endIndex, offsetBy: -tail.count, limitedBy: new.startIndex),
           new.distance(from: new.startIndex, to: point) >= head.count {
            return point
        }
        // Backspace or forward delete within equal characters. A longest
        // common prefix alone would move the caret to the end of the run.
        // Prefer backspace when both explanations are possible.
        if start == end, new.count < old.count {
            if new.hasSuffix(String(tail)),
               let point = new.index(new.endIndex, offsetBy: -tail.count, limitedBy: new.startIndex),
               head.starts(with: new[..<point]) {
                return point
            }
            if new.hasPrefix(String(head)),
               let point = new.index(new.startIndex, offsetBy: head.count, limitedBy: new.endIndex),
               tail.reversed().starts(with: new[point...].reversed()) {
                return point
            }
        }
    }
    var first = old.startIndex, next = new.startIndex
    while first < old.endIndex && next < new.endIndex && old[first] == new[next] {
        old.formIndex(after: &first)
        new.formIndex(after: &next)
    }
    var last = old.endIndex, point = new.endIndex
    while last > first && point > next {
        let left = old.index(before: last), right = new.index(before: point)
        guard old[left] == new[right] else { break }
        last = left
        point = right
    }
    return point
}

// A formatter can normalize, truncate or reject an edit before returning.
// Compute the position in the accepted string, never reusing an index
// created for a different UTF-8 representation of the same characters.
func encoreAcceptedInsertion17(_ old: String, _ accepted: String, _ selection: Range<String.Index>?) -> String.Index? {
    guard !old.utf8.elementsEqual(accepted.utf8) else { return nil }
    if old == accepted {
        guard let selection, selection.isEmpty, selection.lowerBound <= old.endIndex,
              let cursor = selection.lowerBound.samePosition(in: old) else { return nil }
        return accepted.index(accepted.startIndex, offsetBy: old.distance(from: old.startIndex, to: cursor))
    }
    return encoreInsertionEnd17(old, accepted, selection)
}
