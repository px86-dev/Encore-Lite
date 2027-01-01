// Key frames use additive deltas, never a replacement for the host's
// model transform. One cycle always begins and ends at the resting pose.
import Foundation

enum EncoreMotion17: Hashable, Sendable {
    enum Direction: Hashable, Sendable {
        case clockwise, counterClockwise, left, right, up, down, forward, backward, angle(Double)
    }
    case rotate(clockwise: Bool)
    case wiggle(Direction)
    case breathe(pulse: Bool)

    struct Channel: Equatable {
        let key: String
        let values: [Double]
    }
    var name: String {
        switch self {
        case .rotate: return "encore.rotate"
        case .wiggle: return "encore.wiggle"
        case .breathe: return "encore.breathe"
        }
    }
    var seconds: Double {
        switch self {
        case .rotate: return 1
        case .wiggle: return 0.64
        case .breathe: return 1.84
        }
    }
    func channels(side: Double, rtl: Bool) -> [Channel] {
        switch self {
        case .rotate(let clockwise):
            return [Channel(key: "transform.rotation.z", values: [0, (clockwise ? 2 : -2) * .pi])]
        case .breathe(let pulse):
            var result = [Channel(key: "transform.scale", values: [0, 0.12, 0])]
            if pulse { result.append(Channel(key: "opacity", values: [0, -0.34, 0])) }
            return result
        case .wiggle(let direction):
            let wave = [0.0, 1.0, -0.96, 0.76, -0.54, 0.32, -0.10, 0.0]
            let distance = (side.isFinite && side > 0 ? side : 20) * 0.105
            var x = 0.0, y = 0.0
            switch direction {
            case .clockwise, .counterClockwise:
                let radians = (direction == .clockwise ? 1.0 : -1.0) * Double.pi / 14
                return [Channel(key: "transform.rotation.z", values: wave.map { $0 * radians })]
            case .left: x = -distance
            case .right: x = distance
            case .up: y = -distance
            case .down: y = distance
            case .forward: x = rtl ? -distance : distance
            case .backward: x = rtl ? distance : -distance
            case .angle(let value):
                let radians = (value.isFinite ? value.truncatingRemainder(dividingBy: 360) : 0) * .pi / 180
                x = distance * cos(radians)
                y = distance * sin(radians)
            }
            return [Channel(key: "transform.translation.x", values: wave.map { $0 * x }),
                    Channel(key: "transform.translation.y", values: wave.map { $0 * y })]
        }
    }
}
