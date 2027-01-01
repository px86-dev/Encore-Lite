// Draws an app's shader over the view it was applied to. The view itself stays where it is, laid out and answering touches, but
// is not seen; a picture of it goes through the function on the GPU and the result is shown in its place. The picture is taken
// again only when the view changes, so an effect that merely moves with the time costs one pass of the GPU for a frame.
//
// The app's function is compiled for being called by SwiftUI's own shaders. A small one is written around it here, with the
// parameters the app passes, and linked with it by Metal. If that fails the view is shown as it is, without the effect.
import SwiftUI
import UIKit
import Metal
import Combine

enum EncoreShaderKind: String { case color, distortion, layer, fill }

// MARK: - Functions

final class EncoreShaders: @unchecked Sendable {
    static let shared = EncoreShaders()
    let device = MTLCreateSystemDefaultDevice()
    lazy var queue = device?.makeCommandQueue()
    private enum Entry { case building([() -> Void]), ready(MTLComputePipelineState), failed }
    private let lock = NSLock(), work = DispatchQueue(label: "encore.shaders", qos: .userInitiated)
    private var entries: [String: Entry] = [:], libraries: [String: MTLLibrary] = [:]

    /// The program for a shader if it is there; otherwise it is made and `ready` is called on the main thread when it can be used.
    @available(iOS 17.0, *)
    func program(_ shader: EncoreSwiftUIMissing::Shader, _ kind: EncoreShaderKind, wait: Bool = false, ready: @escaping () -> Void = {}) -> MTLComputePipelineState? {
        let library = shader.function.library
        let place = library.url?.path ?? (library.bundle ?? .main).bundlePath
        let key = [place, shader.function.name, kind.rawValue, shader.arguments.map(\.kind).joined()].joined(separator: "\n")
        lock.lock()
        switch entries[key] {
        case .ready(let state)?: lock.unlock(); return state
        case .failed?: lock.unlock(); return nil
        case .building(let others)?: entries[key] = .building(others + [ready]); lock.unlock(); return nil
        case nil: break
        }
        entries[key] = .building([ready])
        lock.unlock()
        let kinds = shader.arguments.map(\.kind), name = shader.function.name
        let make = { [self] in
            let state = build(library, place, name, kind, kinds)
            lock.lock()
            var waiting: [() -> Void] = []
            if case .building(let list)? = entries[key] { waiting = list }
            entries[key] = state.map { .ready($0) } ?? .failed
            lock.unlock()
            if state != nil { DispatchQueue.main.async { waiting.forEach { $0() } } }
            return state
        }
        if wait { return work.sync { make() } }
        work.async { _ = make() }
        return nil
    }

    @available(iOS 17.0, *)
    private func build(_ from: EncoreSwiftUIMissing::ShaderLibrary, _ place: String, _ name: String, _ kind: EncoreShaderKind, _ kinds: [String]) -> MTLComputePipelineState? {
        guard let device, name.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else { return nil }
        do {
            let library: MTLLibrary
            if let known = libraries[place] { library = known } else if let url = from.url {
                library = url.pathExtension == "metal" ? try device.makeLibrary(source: String(contentsOf: url), options: nil) : try device.makeLibrary(URL: url)
            } else {
                library = try device.makeDefaultLibrary(bundle: from.bundle ?? .main)
            }
            libraries[place] = library
            guard let function = library.makeFunction(name: name) else { throw CocoaError(.fileNoSuchFile) }
            // Linking does not compare the parameters, and a function called with others than its own draws noise.
            if let real = Self.parameters(function) {
                // What stands for a layer differs, so only the end is compared then.
                let first = kind == .distortion || kind == .fill ? "2" : kind == .color ? "2c" : "", given = first + kinds.map { "ACD".range(of: $0) != nil ? "Pi" : $0 }.joined()
                guard Self.fits(kind == .layer ? String(real.suffix(given.count)) : real, given) else { throw CocoaError(.featureUnsupported, userInfo: ["wants": real, "given": given]) }
            }
            var problem: any Error = CocoaError(.featureUnsupported)
            // An app may take its pointers in either of the two places Metal has for data that is only read.
            for space in kinds.contains(where: { "ACD".range(of: $0) != nil }) ? ["device", "constant"] : ["device"] {
                do {
                    let around = try device.makeLibrary(source: Self.source(name, kind, kinds, space), options: nil)
                    let linked = MTLLinkedFunctions(), wanted = MTLComputePipelineDescriptor()
                    linked.privateFunctions = [function]
                    wanted.computeFunction = around.makeFunction(name: "encore_effect")
                    wanted.linkedFunctions = linked
                    return try device.makeComputePipelineState(descriptor: wanted, options: [], reflection: nil)
                } catch { problem = error }
            }
            throw problem
        } catch {
            NSLog("Encore: the shader %@ cannot be used: %@", name, String(describing: error))
            return nil
        }
    }

    /// The parameters of a function as Metal knows them, one letter each; nil if it does not say.
    private static func parameters(_ function: MTLFunction) -> String? {
        let ask = NSSelectorFromString("arguments")
        guard let object = function as? NSObject, object.responds(to: ask), let list = object.perform(ask)?.takeUnretainedValue() as? [NSObject], !list.isEmpty else { return nil }
        let letters = ["Float": "1", "Float2": "2", "Float3": "3", "Float4": "4", "Half4": "c", "Int": "i", "UInt": "i", "Pointer": "P", "Texture": "I"]
        return list.map { item in
            let text = item.description
            guard let info = text.range(of: "TypeInfo = "), let type = text.range(of: "MTLDataType[A-Za-z0-9]+", options: .regularExpression, range: info.upperBound..<text.endIndex) else { return "?" }
            return letters[String(text[type].dropFirst(11))] ?? "x"
        }.joined()
    }
    private static func fits(_ real: String, _ given: String) -> Bool {
        let given = given.replacingOccurrences(of: "b", with: "4")
        return real.count == given.count && zip(real, given).allSatisfy { $0 == $1 || $0 == "?" }
    }

    /// What the app's function is given, in order, is also how it has to be declared.
    private static func source(_ name: String, _ kind: EncoreShaderKind, _ kinds: [String], _ space: String) -> String {
        var types: [String] = [], values: [String] = [], more = "", at = 0, buffer = 2, texture = 2
        for kind in kinds {
            switch kind {
            case "1": types.append("float"); values.append("u[\(at)]"); at += 1
            case "2", "3", "4":
                let n = Int(kind)!
                types.append("float\(n)")
                values.append("float\(n)(" + (at..<at + n).map { "u[\($0)]" }.joined(separator: ", ") + ")")
                at += n
            case "c": types.append("half4"); values.append("half4(u[\(at)], u[\(at + 1)], u[\(at + 2)], u[\(at + 3)])"); at += 4
            case "b": types.append("float4"); values.append("i.bounds")
            case "A", "C", "D":
                let element = ["A": "float", "C": "half4", "D": "void"][kind]!, stored = kind == "D" ? "uchar" : element
                types += ["\(space) const \(element) *", "int"]
                values += ["(\(space) const \(element) *)b\(buffer)", "int(u[\(at)])"]
                more += ", \(space) const \(stored) *b\(buffer) [[buffer(\(buffer))]]"
                (at, buffer) = (at + 1, buffer + 1)
            default:
                types.append("metal::texture2d<half>")
                values.append("t\(texture)")
                more += ", metal::texture2d<half> t\(texture) [[texture(\(texture))]]"
                texture += 1
            }
        }
        let first = ["float2", kind == .color ? "half4" : kind == .layer ? "SwiftUI::Layer" : nil].compactMap { $0 }
        let given = ["p", kind == .color ? "from.read(at + 1)" : kind == .layer ? "layer" : nil].compactMap { $0 }
        let call = "\(name)(" + (given + values).joined(separator: ", ") + ")"
        return """
        #include <metal_stdlib>
        namespace SwiftUI {
        struct Layer {
          metal::texture2d<half> tex;
          float2 info[5];
          half4 sample(float2 p) const {
            p = metal::fma(p.x, info[0], metal::fma(p.y, info[1], info[2]));
            p = metal::clamp(p, info[3], info[4]);
            return tex.sample(metal::sampler(metal::filter::linear), p);
          }
        };
        }
        struct EncoreInfo { float4 bounds; float2 origin; float2 step; float2 layer[5]; };
        [[visible]] \(kind == .distortion ? "float2" : "half4") \(name)(\((first + types).joined(separator: ", ")));
        kernel void encore_effect(metal::texture2d<half, metal::access::write> to [[texture(0)]], metal::texture2d<half> from [[texture(1)]],
                                  constant EncoreInfo &i [[buffer(0)]], constant float *u [[buffer(1)]]\(more), uint2 at [[thread_position_in_grid]]) {
          if (at.x >= to.get_width() || at.y >= to.get_height()) return;
          float2 p = (float2(at) + 0.5) * i.step + i.origin;
          \(kind == .color ? "" : "SwiftUI::Layer layer; layer.tex = from; for (int k = 0; k < 5; k++) layer.info[k] = i.layer[k];")
          to.write(\(kind == .distortion ? "layer.sample(\(call))" : call), at);
        }
        """
    }
}

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Shader.Argument {
    fileprivate var kind: String {
        switch storage {
        case .floats(let list): return String(max(1, min(4, list.count)))
        case .boundingRect: return "b"
        case .color: return "c"
        case .floatArray: return "A"
        case .colorArray: return "C"
        case .data: return "D"
        case .image: return "I"
        }
    }
}

// MARK: - One pass

/// Pixels both the processor and the GPU can reach, blue first, as a picture and as a texture.
struct EncorePixels {
    let buffer: MTLBuffer, texture: MTLTexture, width: Int, height: Int, row: Int
    init?(_ width: Int, _ height: Int, writable: Bool = false) {
        guard width > 0, height > 0, width <= 8192, height <= 8192, let device = EncoreShaders.shared.device else { return nil }
        let step = max(64, device.minimumLinearTextureAlignment(for: .bgra8Unorm)), row = (width * 4 + step - 1) / step * step
        let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        what.usage = writable ? [.shaderRead, .shaderWrite] : .shaderRead
        what.storageMode = .shared
        guard let buffer = device.makeBuffer(length: row * height, options: .storageModeShared), let texture = buffer.makeTexture(descriptor: what, offset: 0, bytesPerRow: row) else { return nil }
        (self.buffer, self.texture, self.width, self.height, self.row) = (buffer, texture, width, height, row)
    }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    var context: CGContext? {
        CGContext(data: buffer.contents(), width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: Self.space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
    /// Whether anything was drawn (issue 92). All of it is looked at: a line of text can miss every point of a grid. That ends at the first
    /// pixel that is not clear, so only an empty picture is read to its end.
    var isEmpty: Bool {
        let base = buffer.contents()
        for y in 0..<height {
            let line = base + y * row
            if line.load(as: UInt32.self) != 0 || memcmp(line, line + 4, (width - 1) * 4) != 0 { return false }
        }
        return true
    }
}

/// A picture of a view, or of as much of the space around it as the view draws in. It has a clear pixel on every side, so that
/// reading beyond the edge finds nothing.
struct EncoreShot { let pixels: EncorePixels, region: CGRect }

private struct EncoreInfo {
    var bounds: SIMD4<Float>, origin: SIMD2<Float>, step: SIMD2<Float>
    var layer: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)
}

@available(iOS 17.0, *)
@MainActor
struct EncoreShaderPass {
    let shader: EncoreSwiftUIMissing::Shader, bounds: CGRect, scale: CGFloat, reach: CGSize, traits: UITraitCollection
    let shot: EncoreShot

    /// The part of the view's space the effect can show in.
    var region: CGRect { shot.region.insetBy(dx: -reach.width, dy: -reach.height) }
    var pixels: (Int, Int) { (Int((region.width * scale).rounded(.up)), Int((region.height * scale).rounded(.up))) }

    private func rgba(_ color: Color) -> [Float] {
        let components = UIColor(color).resolvedColor(with: traits).cgColor.converted(to: EncorePixels.space, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 0]
        guard components.count == 4 else { return [0, 0, 0, 0] }
        return components.enumerated().map { Float($1) * ($0 < 3 ? Float(components[3]) : 1) }
    }

    func encode(_ program: MTLComputePipelineState, to target: MTLTexture, _ commands: MTLCommandBuffer) {
        guard let encoder = commands.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(program)
        encoder.setTexture(target, index: 0)
        encoder.setTexture(shot.pixels.texture, index: 1)
        let (w, h, s) = (Float(shot.pixels.width), Float(shot.pixels.height), Float(scale)), (x, y) = (Float(shot.region.minX), Float(shot.region.minY))
        var info = EncoreInfo(bounds: SIMD4(Float(bounds.minX), Float(bounds.minY), Float(bounds.width), Float(bounds.height)), origin: SIMD2(Float(region.minX), Float(region.minY)), step: SIMD2(1 / s, 1 / s),
                              layer: (SIMD2(s / w, 0), SIMD2(0, s / h), SIMD2((1 - x * s) / w, (1 - y * s) / h), SIMD2(0.5 / w, 0.5 / h), SIMD2(1 - 0.5 / w, 1 - 0.5 / h)))
        encoder.setBytes(&info, length: MemoryLayout<EncoreInfo>.stride, index: 0)
        var numbers: [Float] = [], buffer = 2, texture = 2
        func add(_ bytes: UnsafeRawBufferPointer, count: Int) {
            numbers.append(Float(count))
            // Metal wants something there even for an empty list.
            let made = bytes.isEmpty ? EncoreShaders.shared.device?.makeBuffer(length: 16) : EncoreShaders.shared.device?.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count)
            encoder.setBuffer(made, offset: 0, index: buffer)
            buffer += 1
        }
        for argument in shader.arguments {
            switch argument.storage {
            case .floats(let list): numbers += list
            case .boundingRect: break
            case .color(let color): numbers += rgba(color)
            case .floatArray(let list): list.withUnsafeBytes { add($0, count: list.count) }
            case .colorArray(let list): list.flatMap { rgba($0).map(Float16.init) }.withUnsafeBytes { add($0, count: list.count) }
            case .data(let data): Array(data).withUnsafeBytes { add($0, count: data.count) }
            case .image(let image): encoder.setTexture(EncoreShaderPictures.texture(image, scale), index: texture); texture += 1
            }
        }
        if numbers.isEmpty { numbers = [0] }
        numbers.withUnsafeBytes { bytes in
            if bytes.count <= 4096 { encoder.setBytes(bytes.baseAddress!, length: bytes.count, index: 1) } else {
                encoder.setBuffer(EncoreShaders.shared.device?.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count), offset: 0, index: 1)
            }
        }
        // Whole groups, the last ones partly outside the picture: older chips cannot cut them.
        let across = program.threadExecutionWidth, down = max(1, program.maxTotalThreadsPerThreadgroup / across)
        encoder.dispatchThreadgroups(MTLSize(width: (target.width + across - 1) / across, height: (target.height + down - 1) / down, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: across, height: down, depth: 1))
        encoder.endEncoding()
    }

    /// The finished picture at once, for where a view cannot be put on the screen by itself.
    func still(_ kind: EncoreShaderKind) -> CGImage? {
        let (w, h) = pixels
        guard let program = EncoreShaders.shared.program(shader, kind, wait: true), let out = EncorePixels(w, h, writable: true),
              let commands = EncoreShaders.shared.queue?.makeCommandBuffer() else { return nil }
        encode(program, to: out.texture, commands)
        commands.commit()
        commands.waitUntilCompleted()
        return out.context?.makeImage()
    }
}

/// Pictures passed to a shader as such.
#if ENCORE_IOS15
@available(iOS 17.0, *)
@MainActor
enum EncoreShaderPictures {
    static func texture(_ image: Image, _ scale: CGFloat) -> MTLTexture? { nil }
}
#else
@available(iOS 17.0, *)
@MainActor
enum EncoreShaderPictures {
    private static var known: [(Image, EncorePixels)] = []
    static func texture(_ image: Image, _ scale: CGFloat) -> MTLTexture? {
        if let found = known.first(where: { $0.0 == image }) { return found.1.texture }
        let renderer = ImageRenderer(content: image)
        renderer.scale = scale
        guard let picture = renderer.cgImage, let pixels = EncorePixels(picture.width, picture.height), let context = pixels.context else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        if known.count > 7 { known.removeFirst() }
        known.append((image, pixels))
        return pixels.texture
    }
}
#endif

// MARK: - The view's picture

private struct EncoreStillKey: EnvironmentKey { static var defaultValue: Bool { false } }
extension EnvironmentValues {
    /// Set while a picture of a view is taken: effects inside it are then painted at once, as a picture themselves.
    fileprivate var encoreStill: Bool { get { self[EncoreStillKey.self] } set { self[EncoreStillKey.self] = newValue } }
}
// A drawing group is painted without the screen, and iOS 16 puts a yellow sign in place of every UIView inside. The effects are a UIView, so in a group
// they are painted as pictures as well (MediaStormCamera, issue 217). forced.txt and aliases.txt send apps here.
private struct EncoreDrawingGroup: ViewModifier {
    let opaque: Bool, colorMode: ColorRenderingMode
    func body(content: Content) -> some View { content.environment(\.encoreStill, true).drawingGroup(opaque: opaque, colorMode: colorMode) }
}
extension View {
    public func encoreDrawingGroup(opaque: Bool, colorMode: ColorRenderingMode) -> some View { modifier(EncoreDrawingGroup(opaque: opaque, colorMode: colorMode)) }
}
private struct EncoreStillView<Content: View>: View {
    let content: Content, environment: EnvironmentValues, size: CGSize
    var body: some View { content.frame(width: size.width, height: size.height).environment(\.encoreStill, true).environment(\.self, environment) }
}

/// The view as it is on the screen: its layers, which are those between a clear view put behind it and the effect in front of it.
/// They have what the view has loaded and remembered since it appeared, which a second copy of it would not.
@MainActor
private struct EncoreLayers {
    let space: UIView, views: [UIView]
    private(set) var look = 0, drawn = CGRect.null
    private var count = 0, hash = Hasher(), hasFilters = false, hasViews = false, isOurs = false

    /// Nil if a picture of the layers would lack something a copy of the view could show.
    init?(_ marker: UIView, _ effect: UIView) {
        var above: [UIView] = [], view = marker.superview
        while let found = view, above.count < 24 { above.append(found); view = found.superview }
        view = effect.superview
        while let found = view, !above.contains(where: { $0 === found }) { view = found.superview }
        guard let space = view, let from = space.subviews.firstIndex(where: marker.isDescendant(of:)), let to = space.subviews.firstIndex(where: effect.isDescendant(of:)), from < to else { return nil }
        (self.space, views) = (space, Array(space.subviews[(from + 1)..<to]))
        for view in views { add(view.layer, .infinite, true) }
        // Filters are the render server's; but a switch or a blurred background is not in a copy either.
        guard !isOurs, count < 400, !hasFilters || hasViews else { return nil }
        look = hash.finalize()
    }
    func render(in context: CGContext) {
        for view in views where !view.layer.isHidden {
            let layer = view.layer, size = layer.bounds
            context.saveGState()
            context.translateBy(x: layer.position.x, y: layer.position.y)
            context.concatenate(CATransform3DGetAffineTransform(layer.transform))
            context.translateBy(x: -layer.anchorPoint.x * size.width - size.minX, y: -layer.anchorPoint.y * size.height - size.minY)
            layer.render(in: context)
            context.restoreGState()
        }
    }

    private mutating func add(_ layer: CALayer, _ clip: CGRect, _ isFirst: Bool = false) {
        count += 1
        guard count < 400, !isOurs else { return }
        if layer.isHidden { return hash.combine(0) }
        let name = NSStringFromClass(type(of: layer)), root = space.layer
        if name.hasPrefix("CABackdrop") { hasViews = true } else {
            // One of them is what hides the view.
            let filters = (layer.filters ?? []).filter { !isFirst || "\($0)" != "multiplyColor" }
            if !filters.isEmpty || layer.compositingFilter != nil || layer is CAMetalLayer || name.hasPrefix("RB") || name.range(of: "RBLayer") != nil { hasFilters = true }
        }
        hash.combine(ObjectIdentifier(layer))
        var inside = clip, place = layer.convert(layer.bounds, to: root)
        if layer.masksToBounds || layer.mask != nil { inside = inside.intersection(place) }
        if layer.shadowOpacity > 0 { place = place.union(place.offsetBy(dx: layer.shadowOffset.width, dy: layer.shadowOffset.height).insetBy(dx: -3 * layer.shadowRadius, dy: -3 * layer.shadowRadius)) }
        if layer.backgroundColor != nil || layer.contents != nil || layer is CAShapeLayer || layer is CAGradientLayer || layer.shadowOpacity > 0 || name.range(of: "SwiftUI") != nil { drawn = drawn.union(place.intersection(clip)) }
        withUnsafeBytes(of: (layer.position, layer.transform)) { hash.combine(bytes: $0) }
        withUnsafeBytes(of: (layer.bounds, layer.cornerRadius, layer.borderWidth)) { hash.combine(bytes: $0) }
        hash.combine(layer.opacity)
        for color in [layer.backgroundColor, layer.borderWidth > 0 ? layer.borderColor : nil, layer.shadowOpacity > 0 ? layer.shadowColor : nil] { hash.combine(color?.components) }
        if let contents = layer.contents { hash.combine(ObjectIdentifier(contents as AnyObject)) }
        if let shape = layer as? CAShapeLayer { hash.combine(shape.path); hash.combine(shape.fillColor?.components); hash.combine(shape.strokeColor?.components); hash.combine(shape.strokeEnd) }
        if let gradient = layer as? CAGradientLayer { (gradient.colors as? [CGColor])?.forEach { hash.combine($0.components) }; hash.combine(gradient.locations) }
        // What SwiftUI draws with code it keeps in fields of its own classes.
        Self.own(layer, CALayer.self, &hash)
        if let view = layer.delegate as? UIView {
            if view is EncoreShaderDrawing { isOurs = true }
            if NSStringFromClass(type(of: view)).range(of: "PlatformViewHost") != nil { hasViews = true }
            Self.own(view, UIView.self, &hash)
        }
        if let mask = layer.mask {
            let before = drawn
            add(mask, .infinite)
            drawn = before
        }
        for child in layer.sublayers ?? [] { add(child, inside) }
    }
    private static func own(_ object: NSObject, _ base: AnyClass, _ hash: inout Hasher) {
        guard NSStringFromClass(type(of: object)).range(of: "SwiftUI") != nil else { return }
        let from = class_getInstanceSize(base), to = class_getInstanceSize(type(of: object))
        if to > from { hash.combine(bytes: UnsafeRawBufferPointer(start: UnsafeRawPointer(Unmanaged.passUnretained(object).toOpaque()) + from, count: to - from)) }
    }
}

#if ENCORE_IOS15
@MainActor
private final class EncoreSnapshot<Content: View> {
    var changed: () -> Void = {}
    func isStale(_ marker: UIView?, _ effect: UIView) -> Bool { false }
    func take(_ content: Content, _ environment: EnvironmentValues, _ size: CGSize, _ scale: CGFloat,
              _ marker: UIView? = nil, _ effect: UIView? = nil) -> EncoreShot? { nil }
}
#else
@MainActor
private final class EncoreSnapshot<Content: View> {
    private var renderer: ImageRenderer<EncoreStillView<Content>>?, watch: AnyCancellable?
    private var last: EncoreStillView<Content>?, look: Int?, size = CGSize.zero, scale: CGFloat = 0, isOld = true
    private var shot: EncoreShot?
    var changed: () -> Void = {}

    private static func same<T>(_ a: T, _ b: T) -> Bool {
        withUnsafeBytes(of: a) { a in withUnsafeBytes(of: b) { b in memcmp(a.baseAddress!, b.baseAddress!, a.count) == 0 } }
    }
    /// Whether the view has changed by itself since its picture was taken.
    func isStale(_ marker: UIView?, _ effect: UIView) -> Bool {
        guard let look, let marker else { return false }
        return EncoreLayers(marker, effect)?.look != look
    }
    func take(_ content: Content, _ environment: EnvironmentValues, _ size: CGSize, _ scale: CGFloat, _ marker: UIView? = nil, _ effect: UIView? = nil) -> EncoreShot? {
        let bounds = CGRect(origin: .zero, size: size)
        if let marker, let effect, let layers = EncoreLayers(marker, effect) {
            if layers.look == look, let shot, size == self.size, scale == self.scale { return shot }
            let place = marker.convert(marker.bounds.origin, to: layers.space)
            // Shadows, or a color that runs under the bars; but no more than the screen has room for.
            var region = layers.drawn.offsetBy(dx: -place.x, dy: -place.y)
            if let window = marker.window { region = region.intersection(window.convert(window.bounds, to: marker).insetBy(dx: -40, dy: -40)) }
            region = region.isNull || bounds.insetBy(dx: -0.5, dy: -0.5).contains(region) ? bounds : region.union(bounds).integral
            guard let (shot, context) = blank(region, scale) else { return nil }
            context.translateBy(x: 1, y: CGFloat(shot.pixels.height) - 1)
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -place.x - region.minX, y: -place.y - region.minY)
            UIGraphicsPushContext(context)
            layers.render(in: context)
            UIGraphicsPopContext()
            (self.look, self.size, self.scale, self.shot, watch, isOld) = (layers.look, size, scale, shot, nil, true)
            return shot
        }
        look = nil
        var region = bounds
        if let marker, let window = marker.window, encoreRunsUnderBars(Content.self) {
            let place = marker.convert(marker.bounds, to: window), room = window.safeAreaInsets, all = window.bounds
            let top = place.minY <= room.top + 0.5 ? place.minY : 0, bottom = place.maxY >= all.maxY - room.bottom - 0.5 ? all.maxY - place.maxY : 0
            let left = place.minX <= room.left + 0.5 ? place.minX : 0, right = place.maxX >= all.maxX - room.right - 0.5 ? all.maxX - place.maxX : 0
            region = bounds.inset(by: UIEdgeInsets(top: -max(0, top), left: -max(0, left), bottom: -max(0, bottom), right: -max(0, right)))
        }
        let view = EncoreStillView(content: content, environment: environment, size: region.size)
        if !isOld, let shot, shot.region == region, scale == self.scale, let last, last.size == region.size, MemoryLayout<Content>.size == 0 || Self.same(last.content, content), Self.same(last.environment, environment) { return shot }
        (last, self.size, self.scale, isOld) = (view, size, scale, false)
        let renderer = self.renderer ?? {
            let made = ImageRenderer(content: view)
            self.renderer = made
            return made
        }()
        watch = nil
        renderer.content = view
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(region.size)
        guard let (shot, context) = blank(region, scale) else { return nil }
        renderer.render(rasterizationScale: scale) { size, draw in
            context.translateBy(x: 1, y: CGFloat(shot.pixels.height) - 1 - size.height * scale)
            context.scaleBy(x: scale, y: scale)
            draw(context)
        }
        watch = renderer.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                self?.isOld = true
                self?.changed()
            }
        }
        self.shot = shot
        return shot
    }
    /// A new one each time: the GPU may still be reading the last.
    private func blank(_ region: CGRect, _ scale: CGFloat) -> (EncoreShot, CGContext)? {
        guard let pixels = EncorePixels(Int((region.width * scale).rounded(.up)) + 2, Int((region.height * scale).rounded(.up)) + 2), let context = pixels.context else { return nil }
        return (EncoreShot(pixels: pixels, region: region), context)
    }
}
#endif
@MainActor private var encoreUnderBars: [ObjectIdentifier: Bool] = [:]
@MainActor private func encoreRunsUnderBars(_ type: Any.Type) -> Bool {
    if let known = encoreUnderBars[ObjectIdentifier(type)] { return known }
    let found = String(reflecting: type).range(of: "SafeArea") != nil
    encoreUnderBars[ObjectIdentifier(type)] = found
    return found
}

// MARK: - The effect on the screen

@MainActor private protocol EncoreShaderDrawing: UIView {}

@MainActor
private final class EncoreShaderSeen: ObservableObject {
    @Published var isSeen = false
    weak var marker: UIView?
}
private struct EncoreShaderMarker: UIViewRepresentable {
    let seen: EncoreShaderSeen
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        seen.marker = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}

@available(iOS 17.0, *)
struct EncoreShaded<Content: View>: View {
    let content: Content, shader: EncoreSwiftUIMissing::Shader, kind: EncoreShaderKind, reach: CGSize, isEnabled: Bool
    @StateObject private var seen = EncoreShaderSeen()
    @Environment(\.encoreStill) private var isStill
    @Environment(\.displayScale) private var scale

    var body: some View {
#if ENCORE_IOS15
        content
#else
        if isStill, isEnabled { still } else {
            content
                .background { if isEnabled { EncoreShaderMarker(seen: seen).accessibilityHidden(true) } }
                // Not by its opacity: what is nearly clear is not touched any more.
                .colorMultiply(isEnabled && seen.isSeen ? .clear : .white)
                .overlay {
                    if isEnabled, EncoreShaders.shared.device != nil {
                        EncoreShaderSurface(content: content, shader: shader, kind: kind, reach: reach, seen: seen).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
#endif
    }
    private var still: some View {
        content.hidden().overlay {
            GeometryReader { space in EncoreStillEffect(content: content, shader: shader, kind: kind, reach: reach, size: space.size, scale: scale) }
        }
    }
}
@available(iOS 17.0, *)
private struct EncoreStillEffect<Content: View>: View {
    let content: Content, shader: EncoreSwiftUIMissing::Shader, kind: EncoreShaderKind, reach: CGSize, size: CGSize, scale: CGFloat
    @Environment(\.self) private var environment
    var body: some View {
        if let shot = EncoreSnapshot<Content>().take(content, environment, size, scale),
           !shot.pixels.isEmpty,
           let made = EncoreShaderPass(shader: shader, bounds: CGRect(origin: .zero, size: size), scale: scale, reach: reach, traits: .init(userInterfaceStyle: environment.colorScheme == .dark ? .dark : .light), shot: shot).still(kind) {
            Image(decorative: made, scale: scale).frame(width: size.width, height: size.height)
        } else { content }
    }
}

@available(iOS 17.0, *)
private struct EncoreShaderSurface<Content: View>: UIViewRepresentable {
    let content: Content, shader: EncoreSwiftUIMissing::Shader, kind: EncoreShaderKind, reach: CGSize, seen: EncoreShaderSeen
    @Environment(\.self) private var environment

    func makeCoordinator() -> EncoreSnapshot<Content> { EncoreSnapshot() }
    func makeUIView(context: Context) -> EncoreShaderView {
        let view = EncoreShaderView()
        context.coordinator.changed = { [weak view] in view?.setNeedsLayout() }
        return view
    }
    func updateUIView(_ view: EncoreShaderView, context: Context) {
        let snapshot = context.coordinator, seen = seen
        view.paint = { [content, shader, kind, reach, environment] view, size, scale in
            guard let program = EncoreShaders.shared.program(shader, kind, ready: { [weak view] in view?.setNeedsLayout() }),
                  let shot = snapshot.take(content, environment, size, scale, seen.marker, view) else { return nil }
            let isEmpty = shot.pixels.isEmpty               // SwiftUI could not draw the view into a picture: show the view itself
            view.alpha = isEmpty ? 0 : 1                    // and not what was painted before
            guard !isEmpty else {
                if seen.isSeen { DispatchQueue.main.async { seen.isSeen = false } }
                return nil
            }
            let bounds = CGRect(origin: .zero, size: size)
            return (program, EncoreShaderPass(shader: shader, bounds: encoreRunsUnderBars(Content.self) ? shot.region : bounds, scale: scale, reach: reach, traits: view.traitCollection, shot: shot))
        }
        view.isStale = { [weak view] in view.map { snapshot.isStale(seen.marker, $0) } ?? false }
        view.shown = { if !seen.isSeen { seen.isSeen = true } }
        view.setNeedsLayout()
    }
    static func dismantleUIView(_ view: EncoreShaderView, coordinator: EncoreSnapshot<Content>) {
        coordinator.changed = {}
        view.paint = nil
        view.isStale = nil
    }
}

@available(iOS 17.0, *)
private final class EncoreShaderView: UIView, EncoreShaderDrawing {
    var paint: ((EncoreShaderView, CGSize, CGFloat) -> (MTLComputePipelineState, EncoreShaderPass)?)?, shown: () -> Void = {}
    var isStale: (() -> Bool)?
    private var look: CADisplayLink?
    /// Its place is where the effect shows, which can be more than the view.
    private let metal = CAMetalLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        metal.isOpaque = false
        metal.device = EncoreShaders.shared.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = EncorePixels.space
        metal.framebufferOnly = false
        metal.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "contentsScale": NSNull(), "onOrderIn": NSNull()]
        layer.addSublayer(metal)
    }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        look?.invalidate()
        look = nil
        guard window != nil else { return }
        setNeedsLayout()
        // Nothing tells when a layer of the view changes, so it is looked at now and then.
        let link = CADisplayLink(target: EncoreShaderLook(self), selector: #selector(EncoreShaderLook.look))
        link.preferredFramesPerSecond = 15
        link.add(to: .main, forMode: .common)
        look = link
    }
    fileprivate func checkLook() { if isStale?() == true { setNeedsLayout() } }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window, bounds.width > 0, bounds.height > 0, UIApplication.shared.applicationState != .background else { return }
        let scale = window.screen.scale
        guard let (program, pass) = paint?(self, bounds.size, scale), let commands = EncoreShaders.shared.queue?.makeCommandBuffer() else { return }
        let (w, h) = pass.pixels, wanted = CGSize(width: w, height: h)
        guard w > 0, h > 0, w <= 8192, h <= 8192 else { return }
        // While the size changes, the new picture has to arrive with the new frame.
        let frame = CGRect(origin: pass.region.origin, size: CGSize(width: CGFloat(w) / scale, height: CGFloat(h) / scale)), resized = metal.drawableSize != wanted || metal.frame != frame
        if resized { (metal.drawableSize, metal.frame) = (wanted, frame) }
        metal.contentsScale = scale
        metal.presentsWithTransaction = resized
        guard let drawable = metal.nextDrawable() else { return }
        pass.encode(program, to: drawable.texture, commands)
        if resized {
            commands.commit()
            commands.waitUntilScheduled()
            drawable.present()
        } else {
            commands.present(drawable)
            commands.commit()
        }
        DispatchQueue.main.async { [shown] in shown() }
    }
}
/// The display link keeps its target; the view must not be kept by that.
@available(iOS 17.0, *)
private final class EncoreShaderLook: NSObject {
    weak var view: EncoreShaderView?
    init(_ view: EncoreShaderView) { self.view = view }
    @objc func look(_ link: CADisplayLink) { if let view { view.checkLook() } else { link.invalidate() } }
}

// MARK: - A shader as what a shape is filled with

@available(iOS 17.0, *)
extension EncoreSwiftUIMissing::Shader: ShapeStyle {
    /// iOS 16 can fill a shape with a picture that begins at its corner, and a function that knows only where a point is gives the
    /// same picture for every shape. It is as large as the screen, in points: such fills are soft as a rule.
    private var paint: AnyShapeStyle {
        guard Thread.isMainThread else { return AnyShapeStyle(.clear) }
        return withoutActuallyEscaping({ @MainActor () -> AnyShapeStyle in
            let area = CGRect(origin: .zero, size: UIScreen.main.bounds.size)
            guard let blank = EncorePixels(1, 1),
                  let picture = EncoreShaderPass(shader: self, bounds: area, scale: 1, reach: .zero, traits: .current, shot: EncoreShot(pixels: blank, region: area)).still(.fill) else { return AnyShapeStyle(.foreground) }
            return AnyShapeStyle(ImagePaint(image: Image(decorative: picture, scale: 1)))
        }) { work in withoutIsolation(work)() }
    }
    private func withoutIsolation(_ work: @escaping @MainActor () -> AnyShapeStyle) -> () -> AnyShapeStyle { unsafeBitCast(work, to: (() -> AnyShapeStyle).self) }
    public func _apply(to shape: inout _ShapeStyle_Shape) { paint._apply(to: &shape) }
    public static func _apply(to type: inout _ShapeStyle_ShapeType) { AnyShapeStyle._apply(to: &type) }
}
