@main struct CheckTextDirection17 {
    static func main() {
        func check(_ text: String, _ expected: Bool?) {
            for fallback in [false, true] {
                precondition(EncoreParagraph17.isRTL(text, fallback: fallback) == (expected ?? fallback))
            }
        }
        check("", nil)
        check("123 😎 ?!", nil)
        check("123\nשלום", nil)
        check("٣٢١ العربية", true)
        check("👩🏽‍💻… 中文 שלום", false)
        check("234 שלום English", true)
        check("\u{2066}English\u{2069}שלום", true)
        check("\u{2067}שלום\u{2066}English\u{2069}ع\u{2069}123", nil)
        check("\u{2069}English", false)
        check("\u{200F}English", true)
        print("Verified first strong paragraph direction, fallbacks and isolates")
    }
}
