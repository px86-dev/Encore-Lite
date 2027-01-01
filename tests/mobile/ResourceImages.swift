// UIImage(resource:) and UIColor(resource:) as an app calls them: the icon stays a template and the color keeps its dark version.
// scripts/test_resource_images.sh runs it; arguments: a bundle with an asset catalog, a template's name, a color's name
import UIKit
import DeveloperToolsSupport

@main struct ResourceImages {
    @MainActor static func main() {
        let bundle = Bundle(path: CommandLine.arguments[1])!
        for _ in 0..<200 {        // ownership: too many releases would end the program here
            autoreleasepool { _ = UIImage(resource: ImageResource(name: CommandLine.arguments[2], bundle: bundle)); _ = UIColor(resource: ColorResource(name: CommandLine.arguments[3], bundle: bundle)) }
        }
        let icon = UIImage(resource: ImageResource(name: CommandLine.arguments[2], bundle: bundle))
        guard icon.size.width > 0, icon.cgImage != nil else { print("No icon"); exit(1) }
        let changed = icon.withConfiguration(UIImage.SymbolConfiguration(pointSize: 20)).imageFlippedForRightToLeftLayoutDirection()
        print("icon", icon.size, "mode", icon.renderingMode.rawValue, "after changes", changed.renderingMode.rawValue)
        guard icon.renderingMode == .alwaysTemplate, changed.renderingMode == .alwaysTemplate else { print("The icon is no template"); exit(1) }
        let color = UIColor(resource: ColorResource(name: CommandLine.arguments[3], bundle: bundle))
        func part(_ style: UIUserInterfaceStyle) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b, a]
        }
        print("color light", part(.light), "dark", part(.dark))
        guard part(.light) != part(.dark) else { print("The color has no dark version"); exit(1) }
        let none = UIImage(resource: ImageResource(name: "no such picture", bundle: bundle)), empty = UIColor(resource: ColorResource(name: "no such color", bundle: bundle))
        guard none.size == .zero, empty == .clear else { print("A missing resource gives something"); exit(1) }
        print("Resource images passed")
    }
}
