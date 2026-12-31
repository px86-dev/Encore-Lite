import Foundation

private struct WeightKey: AttributedStringKey {
    typealias Value = Int
    static let name = "encore.weight"
}

private struct TagKey: AttributedStringKey {
    typealias Value = String
    static let name = "encore.tag"
}

private struct FlagKey: AttributedStringKey {
    typealias Value = Bool
    static let name = "encore.flag"
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError("CHECK FAILED: \(message)")
    }
}

@main
struct AttributedChecks {
    static func main() {
        // Basic storage, default attributes, typed lookup, and value semantics.
        let empty = AttributedString()
        check(empty.startIndex == empty.endIndex, "default init is empty")
        check(String(empty.characters) == "", "empty characters view is empty")
        check(empty[WeightKey.self] == nil, "missing attribute is nil")

        let plain = AttributedString("Plain")
        check(String(plain.characters) == "Plain", "unattributed init keeps text")
        check(plain[WeightKey.self] == nil, "unattributed string has no weight")

        var baseAttributes = AttributeContainer()
        baseAttributes[WeightKey.self] = 7
        baseAttributes[TagKey.self] = "alpha"
        let text = AttributedString("Hello", attributes: baseAttributes)
        check(String(text.characters) == "Hello", "attributed init keeps text")
        check(text[WeightKey.self] == 7, "typed Int attribute reads back")
        check(text[TagKey.self] == "alpha", "typed String attribute reads back")
        check(text[FlagKey.self] == nil, "absent key reads nil")
        check(text.runs.count == 1, "uniform attributes produce one run")

        var copy = text
        copy[WeightKey.self] = 9
        copy[TagKey.self] = nil
        check(text[WeightKey.self] == 7 && text[TagKey.self] == "alpha", "original keeps attributes after copy mutation")
        check(copy[WeightKey.self] == 9 && copy[TagKey.self] == nil, "copy receives attribute mutation")

        // Character and Unicode scalar views are bidirectional and preserve attributes on edits.
        let combining = AttributedString("e\u{301}x", attributes: baseAttributes)
        check(combining.characters.count == 2, "character view counts grapheme clusters")
        check(combining.unicodeScalars.count == 3, "scalar view counts unicode scalars")
        check(Array(combining.characters.reversed()).map { String($0) }.joined() == "xe\u{301}", "character view iterates backward")
        check(combining.unicodeScalars.reversed().count == 3, "scalar view iterates backward")

        var viewEdit = AttributedString("abc", attributes: baseAttributes)
        let viewStart = viewEdit.startIndex
        let viewTwo = viewEdit.characters.index(viewStart, offsetBy: 2)
        viewEdit.characters.replaceSubrange(viewStart..<viewTwo, with: "XY")
        check(String(viewEdit.characters) == "XYc", "character replaceSubrange updates text")
        check(viewEdit[WeightKey.self] == 7 && viewEdit[TagKey.self] == "alpha", "character replacement inherits replaced attributes")
        let scalarOne = viewEdit.unicodeScalars.index(viewEdit.startIndex, offsetBy: 1)
        viewEdit.unicodeScalars[scalarOne] = "z"
        check(String(viewEdit.characters) == "Xzc", "unicode scalar subscript updates text")
        check(viewEdit[WeightKey.self] == 7, "scalar replacement preserves attributes")
        let replaceStart = viewEdit.unicodeScalars.index(viewEdit.startIndex, offsetBy: 2)
        let replaceEnd = viewEdit.unicodeScalars.index(after: replaceStart)
        let emojiScalar = "😀".unicodeScalars.first!
        viewEdit.unicodeScalars.replaceSubrange(replaceStart..<replaceEnd, with: [emojiScalar])
        check(String(viewEdit.characters) == "Xz😀", "unicode scalar replaceSubrange accepts scalars")
        check(viewEdit[TagKey.self] == "alpha", "scalar replaceSubrange preserves attributes")

        // Slices preserve base indices, base text, and attribute mutations write back.
        var sliced = AttributedString("Hello World", attributes: baseAttributes)
        let sliceLower = sliced.characters.index(sliced.startIndex, offsetBy: 6)
        let sliceUpper = sliced.endIndex
        check(sliceLower > sliced.startIndex, "slice lower index is nontrivial")
        let world = sliced[sliceLower..<sliceUpper]
        check(String(world.characters) == "World", "slice exposes substring text")
        check(world.startIndex == sliceLower && world.endIndex == sliceUpper, "slice preserves base indices")
        check(world.base == sliced, "slice base is full original string")
        check(world[WeightKey.self] == 7, "slice reads base attributes")
        sliced[sliceLower..<sliceUpper][WeightKey.self] = 42
        check(sliced[sliceLower..<sliceUpper][WeightKey.self] == 42, "slice attribute setter writes back")
        check(sliced[WeightKey.self] == nil, "whole string with differing weights reads nil")
        check(sliced[..<sliceLower][WeightKey.self] == 7, "range outside slice keeps its attribute")
        let nestedLower = sliced.characters.index(sliceLower, offsetBy: 1)
        let nested = sliced[sliceLower..<sliceUpper][nestedLower..<sliceUpper]
        check(String(nested.characters) == "orld", "nested slice text is correct")
        check(nested.startIndex == nestedLower && nested.endIndex == sliceUpper, "nested slice keeps base indices")
        check(nested.base == sliced, "nested slice keeps root base")

        // Slice assignment writes real content and attributes back into the base.
        var assigned = AttributedString("Hello World", attributes: baseAttributes)
        let assignedLower = assigned.characters.index(assigned.startIndex, offsetBy: 6)
        var replacementAttributes = AttributeContainer()
        replacementAttributes[WeightKey.self] = 3
        replacementAttributes[TagKey.self] = "swift"
        let replacement = AttributedString("Swift", attributes: replacementAttributes)
        assigned[assignedLower..<assigned.endIndex] = replacement[replacement.startIndex..<replacement.endIndex]
        check(String(assigned.characters) == "Hello Swift", "slice setter replaces text")
        check(assigned[assignedLower..<assigned.endIndex][TagKey.self] == "swift", "slice setter replaces attributes")
        check(assigned[..<assignedLower][WeightKey.self] == 7, "slice setter preserves prefix attributes")

        // AttributedSubstring mutations and nested writeback.
        var substringBase = AttributedString("abcdef", attributes: baseAttributes)
        let two = substringBase.characters.index(substringBase.startIndex, offsetBy: 2)
        let four = substringBase.characters.index(substringBase.startIndex, offsetBy: 4)
        var substring = substringBase[two..<four]
        var subAttributes = AttributeContainer()
        subAttributes[TagKey.self] = "sub"
        substring.setAttributes(subAttributes)
        check(String(substring.characters) == "cd", "substring setAttributes keeps text")
        check(substring[TagKey.self] == "sub" && substring[WeightKey.self] == nil, "substring setAttributes replaces slice attributes")
        let subSecond = substring.characters.index(substring.startIndex, offsetBy: 1)
        substring[subSecond..<substring.endIndex][WeightKey.self] = 6
        check(substring[subSecond..<substring.endIndex][WeightKey.self] == 6, "nested substring slice writes back")
        check(substring[substring.startIndex..<subSecond][TagKey.self] == "sub", "nested substring writeback leaves prefix intact")
        substringBase[two..<four] = substring
        check(String(substringBase.characters) == "abcdef", "substring assignment keeps base text")
        check(substringBase[two..<four][TagKey.self] == "sub", "substring assignment writes slice attributes")
        check(substringBase[two..<four][WeightKey.self] == nil, "substring assignment replaces old slice attributes")

        // Runs merge contiguous equal attributes and preserve base ranges.
        var runsText = AttributedString("ABCDE")
        let runTwo = runsText.characters.index(runsText.startIndex, offsetBy: 2)
        let runFour = runsText.characters.index(runsText.startIndex, offsetBy: 4)
        runsText[..<runTwo][TagKey.self] = "x"
        runsText[runTwo..<runFour][TagKey.self] = "y"
        runsText[runFour...][TagKey.self] = "x"
        let runs = Array(runsText.runs)
        check(runs.count == 3, "runs merge contiguous equal attributes")
        check(runs[0].range == runsText.startIndex..<runTwo, "first run range")
        check(runs[1].range == runTwo..<runFour, "middle run range")
        check(runs[2].range == runFour..<runsText.endIndex, "last run range")
        check(runs[0][TagKey.self] == "x" && runs[1][TagKey.self] == "y" && runs[2][TagKey.self] == "x", "run typed lookups")
        check(runs[0].attributes[TagKey.self] == "x", "run attributes container lookup")
        check(runsText.runs[runsText.startIndex].range == runs[0].range, "runs lookup by string index")

        // Append, insert, replace, and remove preserve unrelated attributes.
        var edited = AttributedString("Hello", attributes: baseAttributes)
        var suffixAttributes = AttributeContainer()
        suffixAttributes[FlagKey.self] = true
        let suffix = AttributedString("!", attributes: suffixAttributes)
        edited.append(suffix)
        check(String(edited.characters) == "Hello!", "append adds text")
        check(edited[edited.startIndex..<edited.characters.index(edited.startIndex, offsetBy: 5)][WeightKey.self] == 7, "append keeps existing attributes")
        check(edited[edited.characters.index(edited.startIndex, offsetBy: 5)..<edited.endIndex][FlagKey.self] == true, "append keeps inserted attributes")
        var insertAttributes = AttributeContainer()
        insertAttributes[TagKey.self] = "mid"
        let inserted = AttributedString("XY", attributes: insertAttributes)
        let insertPoint = edited.characters.index(edited.startIndex, offsetBy: 2)
        edited.insert(inserted, at: insertPoint)
        check(String(edited.characters) == "HeXYllo!", "insert adds text at index")
        check(edited[edited.startIndex..<edited.characters.index(edited.startIndex, offsetBy: 2)][WeightKey.self] == 7, "insert keeps prefix attributes")
        check(edited[edited.characters.index(edited.startIndex, offsetBy: 2)..<edited.characters.index(edited.startIndex, offsetBy: 4)][TagKey.self] == "mid", "insert carries inserted attributes")
        let removeLower = edited.characters.index(edited.startIndex, offsetBy: 4)
        let removeUpper = edited.characters.index(edited.startIndex, offsetBy: 7)
        edited.removeSubrange(removeLower..<removeUpper)
        check(String(edited.characters) == "HeXY!", "removeSubrange removes text")
        check(edited[edited.startIndex..<edited.characters.index(edited.startIndex, offsetBy: 2)][WeightKey.self] == 7, "removeSubrange preserves prefix attributes")
        let replaceLower = edited.characters.index(edited.startIndex, offsetBy: 2)
        let replaceUpper = edited.characters.index(edited.startIndex, offsetBy: 4)
        var replacedAttributes = AttributeContainer()
        replacedAttributes[WeightKey.self] = 99
        let replacementPiece = AttributedString("zz", attributes: replacedAttributes)
        edited.replaceSubrange(replaceLower..<replaceUpper, with: replacementPiece)
        check(String(edited.characters) == "Hezz!", "replaceSubrange replaces text")
        check(edited[replaceLower..<edited.characters.index(edited.startIndex, offsetBy: 4)][WeightKey.self] == 99, "replaceSubrange uses replacement attributes")
        check(edited[edited.characters.index(edited.startIndex, offsetBy: 4)..<edited.endIndex][FlagKey.self] == true, "replaceSubrange keeps suffix attributes")
        let plus = AttributedString("A", attributes: baseAttributes) + AttributedString("B", attributes: suffixAttributes)
        check(String(plus.characters) == "AB", "plus operator concatenates text")
        check(plus[plus.startIndex..<plus.characters.index(plus.startIndex, offsetBy: 1)][WeightKey.self] == 7, "plus keeps left attributes")
        check(plus[plus.characters.index(plus.startIndex, offsetBy: 1)..<plus.endIndex][FlagKey.self] == true, "plus keeps right attributes")

        // Container merging, set/merge/replace, and immutable helpers.
        var first = AttributeContainer()
        first[WeightKey.self] = 1
        first[TagKey.self] = "a"
        var second = AttributeContainer()
        second[WeightKey.self] = 2
        second[FlagKey.self] = true
        var mergedNew = first
        mergedNew.merge(second)
        check(mergedNew[WeightKey.self] == 2 && mergedNew[TagKey.self] == "a" && mergedNew[FlagKey.self] == true, "merge keepNew overwrites conflicts and keeps other keys")
        var mergedCurrent = first
        mergedCurrent.merge(second, mergePolicy: .keepCurrent)
        check(mergedCurrent[WeightKey.self] == 1 && mergedCurrent[TagKey.self] == "a" && mergedCurrent[FlagKey.self] == true, "merge keepCurrent keeps conflicts and adds new keys")
        let mergedCopy = first.merging(second)
        check(mergedCopy[WeightKey.self] == 2 && first[WeightKey.self] == 1, "merging returns a new container")

        var scopedContainer = AttributeContainer()
        scopedContainer.foundation.dateField = .year
        check(scopedContainer.foundation.dateField == .year, "scoped attribute container reads and writes foundation keys")
        var scopedText = AttributedString("2026")
        scopedText.foundation.dateField = .month
        check(scopedText.foundation.dateField == .month, "scoped attributed string writes back foundation keys")

        var containers = AttributedString("abc")
        var setA = AttributeContainer()
        setA[WeightKey.self] = 3
        containers.setAttributes(setA)
        check(containers[WeightKey.self] == 3, "setAttributes sets values")
        var mergedAttrs = AttributeContainer()
        mergedAttrs[TagKey.self] = "t"
        mergedAttrs[WeightKey.self] = 8
        containers.mergeAttributes(mergedAttrs)
        check(containers[TagKey.self] == "t" && containers[WeightKey.self] == 8, "mergeAttributes merges keys")
        var oldAttrs = AttributeContainer()
        oldAttrs[TagKey.self] = "t"
        oldAttrs[WeightKey.self] = 8
        var newAttrs = AttributeContainer()
        newAttrs[TagKey.self] = "u"
        newAttrs[WeightKey.self] = 9
        containers.replaceAttributes(oldAttrs, with: newAttrs)
        check(containers[TagKey.self] == "u" && containers[WeightKey.self] == 9, "replaceAttributes swaps matching containers")
        let immutable = AttributedString("xyz", attributes: first)
        let setCopy = immutable.settingAttributes(setA)
        let mergeCopy = immutable.mergingAttributes(second)
        let replaceCopy = immutable.replacingAttributes(first, with: newAttrs)
        check(immutable[WeightKey.self] == 1, "immutable helpers leave original unchanged")
        check(setCopy[WeightKey.self] == 3 && setCopy[TagKey.self] == nil, "settingAttributes replaces")
        check(mergeCopy[WeightKey.self] == 2 && mergeCopy[TagKey.self] == "a", "mergingAttributes merges")
        check(replaceCopy[WeightKey.self] == 9 && replaceCopy[TagKey.self] == "u", "replacingAttributes replaces matching")

        // String, index, range, NSRange, and NSAttributedString bridges.
        let bridged = AttributedString("Hello World", attributes: baseAttributes)
        let bridgeLower = bridged.characters.index(bridged.startIndex, offsetBy: 6)
        let plainText = String(bridged.characters)
        check(plainText == "Hello World", "String(CharacterView) bridge")
        let plainPrefix = String(bridged.characters[..<bridgeLower])
        check(plainPrefix == "Hello ", "String(Slice<CharacterView>) bridge")
        let convertedStringIndex = String.Index(bridged.startIndex, within: plainText)
        check(convertedStringIndex != nil && convertedStringIndex! == plainText.startIndex, "String.Index from attributed start")
        let convertedStringLower = String.Index(bridgeLower, within: plainText)
        check(convertedStringLower != nil && convertedStringLower! == plainText.index(plainText.startIndex, offsetBy: 6), "String.Index from attributed offset")
        let convertedStringRange = Range<String.Index>(bridgeLower..<bridged.endIndex, in: plainText)
        check(convertedStringRange != nil && plainText[convertedStringRange!] == "World", "Range<String.Index> from attributed range")
        let plainStart = plainText.startIndex
        let plainFive = plainText.index(plainStart, offsetBy: 5)
        let attributedFromPlain = AttributedString.Index(plainFive, within: bridged)
        check(attributedFromPlain != nil && attributedFromPlain! == bridged.characters.index(bridged.startIndex, offsetBy: 5), "attributed index from String.Index")
        let attributedRangeFromPlain = Range<AttributedString.Index>(plainStart..<plainFive, in: bridged)
        check(attributedRangeFromPlain != nil && attributedRangeFromPlain! == bridged.startIndex..<bridged.characters.index(bridged.startIndex, offsetBy: 5), "attributed range from String range")
        let nsRange = NSRange(bridged.startIndex..<bridgeLower, in: bridged)
        check(nsRange.location == 0 && nsRange.length == 6, "NSRange from attributed range uses UTF-16")
        let attributedFromNS = Range<AttributedString.Index>(nsRange, in: bridged)
        check(attributedFromNS != nil && attributedFromNS! == bridged.startIndex..<bridgeLower, "attributed range from NSRange")
        let found = bridged.range(of: "World")
        check(found != nil && String(bridged[found!].characters) == "World", "range(of:) returns attributed range")

        let attributeDictionary = Dictionary<NSAttributedString.Key, Any>(baseAttributes)
        check(attributeDictionary[NSAttributedString.Key(rawValue: WeightKey.name)] as? Int == 7, "AttributeContainer to dictionary")
        let dictionaryContainer = AttributeContainer(attributeDictionary)
        check(dictionaryContainer[WeightKey.self] == 7 && dictionaryContainer[TagKey.self] == "alpha", "dictionary to AttributeContainer")
        let nsAttributed = NSAttributedString(bridged)
        check(nsAttributed.string == "Hello World", "NSAttributedString bridge keeps text")
        let nsBack = AttributedString(nsAttributed)
        check(String(nsBack.characters) == "Hello World", "NSAttributedString reverse bridge keeps text")
        check(nsBack[WeightKey.self] == 7 && nsBack[TagKey.self] == "alpha", "NSAttributedString reverse bridge keeps attributes")

        // Equality and hashing agree on content and attributes.
        let equalA = AttributedString("x", attributes: baseAttributes)
        let equalB = AttributedString("x", attributes: baseAttributes)
        let other = AttributedString("x", attributes: setA)
        check(equalA == equalB, "equal attributed strings compare equal")
        check(equalA != other, "different attributes compare unequal")
        check(Set([equalA, equalB]).count == 1, "equal attributed strings hash together")
        let equalSliceA = equalA[equalA.startIndex..<equalA.endIndex]
        let equalSliceB = equalB[equalB.startIndex..<equalB.endIndex]
        check(equalSliceA == equalSliceB, "equal substrings compare equal")
        check(Set([equalSliceA, equalSliceB]).count == 1, "equal substrings hash together")

        print("AttributedChecks passed")
    }
}
