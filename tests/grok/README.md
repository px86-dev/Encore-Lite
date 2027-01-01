# Grok WebKit compatibility checks

Run from the repository root on an Apple silicon Mac with Node.js, Python 3 and Xcode installed. These tests use synthetic inputs and local pages. They require neither the Grok app nor an account.

```sh
node tests/grok/adaptive.cjs
python3 -B tests/grok/offline.py build/test-grok
(cd build/test-grok && ./GrokHost)
```

The native code checks the main app bundle and actual OS version. The page code limits itself to HTTPS main frames on grok.com and x.ai or their subdomains. Only supported public JavaScript chunks on cdn.grok.com are considered for adaptation. Matching pinned filenames can be prefetched. Unrecognized filenames require a trusted error before fetching. Fetches omit credentials and referrers and reject redirects. Unsupported syntax, unexpected script attributes and a failed integrity check leave the original page in control.

The host covers method installation, alternate app identities and versions, duplicate prevention, native API restoration and content security policy. The Node harness covers chunk renames and shape changes, cache validation, cancellation and malformed inputs. Neither fixture establishes compatibility with a future live Grok release.

The normal build uses the checked-in Acorn parser and embeds its MIT notice. To regenerate the parser, make Acorn 8.19.2 and esbuild 0.25.12 available to Node and run `node third_party/acorn/bundle.cjs`. No Node dependency is required to assemble the iOS library.
