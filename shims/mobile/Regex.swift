import _StringProcessing

extension _RegexFactory {
    // Keep the complete matching tree and select the whole match as the
    // typed output. What follows it matches nothing at all: an empty pattern, not an empty
    // literal, whose last character iOS 16.0 asks for and ends the app (Claude, issues 210 and 243).
    @_silgen_name("$s17_StringProcessing13_RegexFactoryV27ignoreCapturesInTypedOutputyAA0C0VySsGxAA0C9ComponentRzlF")
    public func encoreWholeMatch<C: RegexComponent>(_ child: C) -> Regex<Substring> {
        accumulate(child, try! Regex("", as: Substring.self))
    }
}
