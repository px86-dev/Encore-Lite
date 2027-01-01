# Third-party notices

| Part | From | License |
| --- | --- | --- |
| `third_party/acorn/parse.js` | [Acorn](https://github.com/acornjs/acorn) 8.19.2, bundled locally for the Grok script parser | MIT, `third_party/acorn/LICENSE` (also embedded) |
| `third_party/ipadecrypt-helper/` | [londek/ipadecrypt](https://github.com/londek/ipadecrypt) | MIT, `third_party/ipadecrypt-helper/LICENSE` |
| `shims/observation/` | [Swift](https://github.com/swiftlang/swift), modified | Apache 2.0 with Runtime Library Exception, `docs/licenses/swift.txt` |
| `scripts/modern/swiftrt/proto/` | Ports of parts of the Swift 6.4 runtime and standard library, modified | same |
| `shims/missing/runtime/Int128/` | `Int128` and `UInt128` of the Swift standard library, modified | same |
| `shims/modern/swift/Foundation/`, `shims/synchronization/` | API and parts of [swift-foundation](https://github.com/swiftlang/swift-foundation) and Swift, modified | same |
| `tweak/ios17/compat/Enumerated26.swift`, `tweak/ios17/compat/Observations26.swift` | `EnumeratedSequence` and `Observations` of the Swift standard library, modified | same |
| Opus, linked into the libraries when built | [Opus](https://opus-codec.org) | BSD, `docs/licenses/opus.txt` |
| libavif and dav1d, linked into the iOS 15 library when built | [libavif](https://github.com/AOMediaCodec/libavif), [dav1d](https://code.videolan.org/videolan/dav1d) | BSD, `docs/licenses/libavif.txt` and `docs/licenses/dav1d.txt` |

`scripts/modern/swiftrt/fetch_sources.sh` and `scripts/modern/foundation/upstream.py` download further Swift sources at build time.
