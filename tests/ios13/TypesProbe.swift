import Foundation
import EncoreTypes13

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError("CHECK FAILED: \(message)")
    }
}

@main
struct TypesProbe {
    static func main() throws {
        check(UTType("public.data") == .data, "declared identifier resolves")
        check(UTType("not a uniform type") == nil, "invalid identifier is rejected")
        check(UTType("com.encore.typesprobe.undeclared") == nil, "undeclared identifier is rejected")
        check(UTType.data.identifier == "public.data", "data identifier")
        check(UTType.json.conforms(to: .text), "json conforms to text")
        check(UTType.text.conforms(to: .data), "text conforms to data")
        check(UTType.rawImage.conforms(to: .image), "raw image conforms to image")
        check(!UTType.image.conforms(to: .archive), "image does not conform to archive")

        let byExtension = UTType(filenameExtension: "json")
        check(byExtension?.identifier == "public.json", "json extension conversion")
        let byMIME = UTType(mimeType: "application/json")
        check(byMIME == .json, "json MIME conversion")
        check(UTType.json.preferredFilenameExtension == "json", "preferred filename extension")
        check(UTType.json.preferredMIMEType == "application/json", "preferred MIME type")

        let dynamic = UTType(filenameExtension: "encoreprobe", conformingTo: .text)
        check(dynamic?.preferredFilenameExtension == "encoreprobe", "dynamic extension round trip")
        check(dynamic?.conforms(to: .text) == true, "dynamic type keeps requested parent")
        let dynamicMIME = UTType(mimeType: "application/x-encoreprobe", conformingTo: .data)
        check(dynamicMIME?.preferredMIMEType == "application/x-encoreprobe", "dynamic MIME round trip")
        check(dynamicMIME?.conforms(to: .data) == true, "dynamic MIME type keeps requested parent")

        let custom = UTType(exportedAs: "com.encore.typesprobe.custom", conformingTo: .text)
        check(custom.identifier == "com.encore.typesprobe.custom", "custom identifier")
        check(custom.conforms(to: .text), "custom type conforms to declared parent")
        check(custom.conforms(to: .data), "custom type inherits parent ancestry")
        check(!custom.conforms(to: .image), "custom type does not conform to unrelated type")
        let child = UTType(importedAs: "com.encore.typesprobe.child", conformingTo: custom)
        check(child.conforms(to: custom), "nested custom type conforms to direct parent")
        check(child.conforms(to: .text), "nested custom type conforms to grandparent")

        let appleData = Data(#"{"identifier":"public.json","constantIndex":48}"#.utf8)
        let appleValue = try JSONDecoder().decode(UTType.self, from: appleData)
        check(appleValue == .json, "Apple keyed constant")
        let encoded = try JSONEncoder().encode(UTType.json)
        let decoded = try JSONDecoder().decode(UTType.self, from: encoded)
        check(decoded == .json, "declared type coding round trip")
        check(decoded.conforms(to: .text), "decoded type keeps hierarchy")
        let encodedCustom = try JSONEncoder().encode(custom)
        let decodedCustom = try JSONDecoder().decode(UTType.self, from: encodedCustom)
        check(decodedCustom.identifier == custom.identifier, "custom type coding round trip")

        print("TypesProbe passed")
    }
}
