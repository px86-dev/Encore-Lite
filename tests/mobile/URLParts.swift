import Foundation

// The parts of a URL, there or not. iOS 16.0 ends the app for one that is not there; the answers here are those of iOS 16.7, which still
// does so for the path.
@available(macOS 13, iOS 16, *)
func parts(_ url: URL, _ encoded: Bool) -> [String?] {
#if SYSTEM_PARTS
    let path = CFURLCopyPath(url as CFURL) == nil ? "" : url.path(percentEncoded: encoded)
#else
    let path = url.path(percentEncoded: encoded)
#endif
    return [url.user(percentEncoded: encoded), url.password(percentEncoded: encoded), url.host(percentEncoded: encoded), path,
            url.query(percentEncoded: encoded), url.fragment(percentEncoded: encoded)]
}

// URL, then user, password, host, path, query and fragment: as written, and decoded where that differs.
let expected: [(String, [String?], [String?]?)] = [
    ("https://accounts.google.com/o/oauth2/v2/auth?client_id=1&scope=a%20b", [nil, nil, "accounts.google.com", "/o/oauth2/v2/auth", "client_id=1&scope=a%20b", nil],
     [nil, nil, "accounts.google.com", "/o/oauth2/v2/auth", "client_id=1&scope=a b", nil]),
    ("com.googleusercontent.apps.1-a:/oauth2redirect?code=4%2F0A&state=x", [nil, nil, nil, "/oauth2redirect", "code=4%2F0A&state=x", nil],
     [nil, nil, nil, "/oauth2redirect", "code=4/0A&state=x", nil]),
    ("https://us%40er:p%3Ass@example.com:8080/a%20b?q=%C3%A9#f%20g", ["us%40er", "p%3Ass", "example.com", "/a%20b", "q=%C3%A9", "f%20g"],
     ["us@er", "p:ss", "example.com", "/a b", "q=\u{e9}", "f g"]),
    ("https://user@example.com", ["user", nil, "example.com", "", nil, nil], nil),
    ("https://example.com/?#", [nil, nil, "example.com", "/", "", ""], nil),
    ("mailto:someone@example.com", [nil, nil, nil, "", nil, nil], nil),
    ("file:///var/mobile/a%20b", [nil, nil, nil, "/var/mobile/a%20b", nil, nil], [nil, nil, nil, "/var/mobile/a b", nil, nil]),
    ("relative/path", [nil, nil, nil, "relative/path", nil, nil], nil),
]

@main struct Main {
    static func main() {
        setbuf(stdout, nil)
        guard #available(macOS 13, iOS 16, *) else { return }
        var wrong = 0
        for (text, written, decoded) in expected {
            guard let url = URL(string: text) else { wrong += 1; print("no URL", text); continue }
            for (encoded, want) in [(true, written), (false, decoded ?? written)] {
                let got = parts(url, encoded)
                if got != want { wrong += 1; print(text, encoded ? "as written" : "decoded", got, "instead of", want) }
            }
        }
        print(wrong == 0 ? "URL parts passed" : "URL parts: \(wrong) wrong")
        exit(wrong == 0 ? 0 : 1)
    }
}
