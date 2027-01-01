// Single functions of iOS 26 in several frameworks.
import Foundation
import Darwin

extension Bundle {
    // What #bundle asks for: the bundle of the program or library this address is in.
    // Follows swift-foundation's back-deployment resolution for frameworks, versioned
    // bundles, and executables.
    @_silgen_name("$sSo8NSBundleC10FoundationE11__dsoHandleABSgSV_tcfC")
    public static func encoreBundle(dsoHandle: UnsafeRawPointer) -> Bundle? {
        var found = Dl_info()
        guard dladdr(dsoHandle, &found) != 0, let name = found.dli_fname else { return nil }

        var binaryURL = URL(fileURLWithPath: String(cString: name))
        binaryURL.resolveSymlinksInPath()
        let folderURL = binaryURL.deletingLastPathComponent()

        let couldBeBundle: (URL) -> Bool = { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey]) else { return false }
            return values.isDirectory == true && values.isReadable == true
        }

        // MyFramework.framework/MyFramework or MyFramework.framework/Versions/A/MyFramework
        let frameworkPathFromLibraryPath: (URL) -> URL? = { folder in
            if folder.pathExtension == "framework" {
                if couldBeBundle(folder) { return folder }
            } else {
                let versionPath = folder.deletingLastPathComponent()
                if versionPath.lastPathComponent == "Versions" {
                    let upper = versionPath.deletingLastPathComponent()
                    if (upper.pathExtension == "framework" || upper.pathExtension == "axbundle") && couldBeBundle(upper) { return upper }
                }
            }
            return nil
        }

        // MyApp.app/MyApp (or Contents/MacOS/MyApp and Support Files/Executables/MyApp on macOS).
        let bundlePathFromExecutablePath: (URL) -> URL = { folder in
            let executablesPath = folder.deletingLastPathComponent()
            let last = executablesPath.lastPathComponent
            if last == "Contents" {
                let wrapper = executablesPath.deletingLastPathComponent()
                if couldBeBundle(wrapper) { return wrapper }
            } else if last == "Executables" {
                let support = executablesPath.deletingLastPathComponent()
                if support.lastPathComponent == "Support Files" {
                    let wrapper = support.deletingLastPathComponent()
                    if couldBeBundle(wrapper) { return wrapper }
                }
            }
            return folder
        }

        let bundleURL = frameworkPathFromLibraryPath(folderURL) ?? bundlePathFromExecutablePath(folderURL)
        return Bundle(url: bundleURL)
    }
}
