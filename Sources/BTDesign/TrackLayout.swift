import Foundation
import simd
import BTCore

/// Display fit shared by the parts inspector and track meshes. Coordinates are measured
/// from the ground, with the drive end at positive x. The mesh mirrors this for rear drive.
public struct TrackLayout {
    public let wheelCount, rollerCount, teeth, links: Int
    public let roadRadius, roadY, roadPinRadius, run, pitchRadius, pitch, width, offset: Float
    public let innerDepth, outerDepth, rollerRadius, top, endY, driveX, idlerX: Float
    public let path: TrackPath

    public init(_ d: VehicleDesign) {
        let g = d.runningGear
        wheelCount = min(12,max(3,g.roadWheels))
        rollerCount = min(6,max(0,g.returnRollers))
        width = Float(g.trackWidth)
        offset = Float(d.trackHullHalfWidth + max(0.025,g.trackClearance)) + width/2
        let requestedPitch = Float(g.linkPitch)
        innerDepth = min(0.024,requestedPitch*0.13)
        outerDepth = min(0.044,requestedPitch*0.25)
        let ceiling = Float(d.hull.groundClearance+d.hull.height*d.shoulderFraction) - outerDepth - 0.026
        pitchRadius = min(Float(d.powertrain.finalDrive.sprocketDiameter/2),(ceiling-outerDepth-0.025)/2)
        teeth = max(6,Int((2 * .pi*pitchRadius/requestedPitch).rounded()))
        pitch = 2 * .pi*pitchRadius/Float(teeth)
        let available = Float(d.hull.length)*0.46
        let targetRadius = min(Float(g.wheelDiameter/2), (ceiling-0.063)/(rollerCount>0 ? 2.65:2.2),available*0.24)
        let endGap = pitchRadius + targetRadius + 0.035
        run = min(Float(g.contactLength),2*(available-endGap))
        let spacing = run/Float(wheelCount-1)
        roadRadius = min(targetRadius,spacing*(g.suspension.allowsOverlap ? 0.77:0.48))
        roadPinRadius = roadRadius + innerDepth
        roadY = outerDepth + roadPinRadius
        let roadTop = roadY+roadRadius
        top = min(ceiling,max(roadTop+max(0.10,roadRadius*0.63)+innerDepth,2*pitchRadius+outerDepth+0.025))
        rollerRadius = min(roadRadius*0.28,(top-innerDepth-roadTop-0.012)/2,run/Float(rollerCount+1)*0.43)
        endY = top-pitchRadius
        driveX = run/2 + roadRadius + pitchRadius + 0.035

        // The top-front tangent is pin zero. Advancing the idler closes the loop with an
        // integer number of shoes without accumulating phase error at the sprocket.
        let x = driveX, y = endY, r = pitchRadius, halfRun = run/2, wy = roadY, wr = roadPinRadius
        func wrap(_ idler: Float) -> TrackPath {
            TrackPath(wrapping:[.init(center:.init(x,y),radius:r),.init(center:.init(-idler,y),radius:r),
                                .init(center:.init(-halfRun,wy),radius:wr),.init(center:.init(halfRun,wy),radius:wr)])
        }
        var lo=x, hi=x+pitch*2
        links=Int(ceil(wrap(x).length/pitch))
        let target=Float(links)*pitch
        for _ in 0..<20 {
            let mid=(lo+hi)/2
            if wrap(mid).length<target {lo=mid} else {hi=mid}
        }
        idlerX=(lo+hi)/2
        path=wrap(idlerX)
    }
}
