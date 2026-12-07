import simd
import Foundation

public struct Camera {
    public var eye: V3
    public var target: V3
    /// Vertical field of view in radians at wide aspect ratios. Narrow windows widen it so the subject stays framed.
    public var fieldOfView: Float = .pi*32/180
    /// Moves the image centre across the screen, in normalised device units, without turning the camera.
    /// Keeps the subject centred in the part of a window that side panels leave uncovered.
    public var lensShift = SIMD2<Float>(0,0)
    public init(eye: V3, target: V3, fieldOfView: Float = .pi*32/180) { self.eye = eye; self.target = target; self.fieldOfView = fieldOfView }

    /// The original fixed view over the range, used for verification frames and as the orbit camera's home.
    public static let range = Camera(eye: V3(7.80,2.55,16.5), target: V3(0.72,2.53,-0.18))

    public func viewProjection(aspect: Float) -> M4 {
        let fov = 2*atan(tan(fieldOfView/2)*max(1,1.53/aspect))
        let vp = perspective(fov,aspect)*lookAt(eye,target)
        return lensShift == .zero ? vp : M4.translation(V3(lensShift.x,lensShift.y,0))*vp
    }
}

/// A turntable camera around a target point. Yaw 0 looks along −z; positive pitch looks down from above.
public struct OrbitCamera {
    public var target: V3
    public var yaw: Float
    public var pitch: Float
    public var distance: Float
    public static let pitchRange: ClosedRange<Float> = -0.15...1.45
    public static let distanceRange: ClosedRange<Float> = 2.5...90
    /// The eye never drops below this height, so the camera slides along the ground instead of through it.
    public static let minimumEyeHeight: Float = 0.3

    public init(target: V3, yaw: Float, pitch: Float, distance: Float) {
        self.target = target; self.yaw = yaw; self.pitch = pitch; self.distance = distance
    }
    public init(_ camera: Camera) {
        let offset = camera.eye-camera.target, d = simd_length(offset)
        self.init(target: camera.target, yaw: atan2(offset.x,offset.z), pitch: asin(offset.y/d), distance: d)
    }
    public var camera: Camera {
        let offset = V3(cos(pitch)*sin(yaw), sin(pitch), cos(pitch)*cos(yaw))*distance
        var eye = target+offset
        eye.y = max(eye.y, Self.minimumEyeHeight)
        return Camera(eye: eye, target: target)
    }
    public mutating func orbit(yaw dy: Float, pitch dp: Float) {
        yaw += dy
        pitch = min(max(pitch+dp, Self.pitchRange.lowerBound), Self.pitchRange.upperBound)
    }
    /// Positive amounts move closer. One unit changes the distance by a factor of e.
    public mutating func zoom(_ amount: Float) {
        distance = min(max(distance*exp(-amount), Self.distanceRange.lowerBound), Self.distanceRange.upperBound)
    }
    /// Moves the target across the view plane by fractions of the current distance.
    public mutating func pan(right dx: Float, up dy: Float) {
        let view = camera, forward = unit(view.target-view.eye)
        let right = unit(simd_cross(forward,up)), screenUp = simd_cross(right,forward)
        target += (right*dx+screenUp*dy)*distance
        target.y = max(target.y, Self.minimumEyeHeight)
    }
}
