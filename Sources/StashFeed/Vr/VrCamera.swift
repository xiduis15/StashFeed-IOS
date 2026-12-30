import Foundation

/// How the 180° picture is laid out in the video frame.
enum VrSource {
    case mono180
    /// Both eyes side by side; only the left one is shown.
    case sideBySide180
}

/// Where the viewer looks. Video space: x right, y up, -z straight ahead. Mirrors VrCamera.kt.
final class VrCamera {
    static let fovRange: ClosedRange<Float> = 70...110
    private static let maxYaw: Float = 90
    private static let maxPitch: Float = 85

    private var yaw: Float = 0
    private var pitch: Float = 0
    /// Field of view along the longer side of the screen, in degrees.
    private(set) var fov: Float = 90

    func recenter() {
        yaw = 0
        pitch = 0
    }

    func drag(yawDegrees: Float, pitchDegrees: Float) {
        yaw = min(max(yaw + yawDegrees, -Self.maxYaw), Self.maxYaw)
        pitch = min(max(pitch + pitchDegrees, -Self.maxPitch), Self.maxPitch)
    }

    func zoom(toDegrees degrees: Float) {
        fov = min(max(degrees, Self.fovRange.lowerBound), Self.fovRange.upperBound)
    }

    /// 3x3, one array per row: turns the pitch first, then the yaw.
    func viewRows() -> [[Float]] {
        let y = yaw * .pi / 180
        let p = pitch * .pi / 180
        return [
            [cos(y), -sin(y) * sin(p), -sin(y) * cos(p)],
            [0, cos(p), -sin(p)],
            [sin(y), cos(y) * sin(p), cos(y) * cos(p)],
        ]
    }

    /// Half the size of the picture plane one unit ahead, for a screen of this shape.
    func halfSize(width: Float, height: Float) -> (x: Float, y: Float) {
        let half = tan(fov * .pi / 360)
        let longSide = max(width, height, 1)
        return (half * width / longSide, half * height / longSide)
    }
}
