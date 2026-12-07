import simd
import Foundation
import BTCore

public let lampPosition = V3(-5.35,5.12,1.45)
public func elevation(_ x: Float,_ z: Float) -> Float {
    let r = sqrt(x*x+z*z)
    let fade = min(1,max(0,(r-10)/23))
    let wave = sin(0.06*x+0.041*z)*0.94 + cos(0.113*z-0.03*x)*0.49
    let ridge = max(0,min(1,(r-42)/61))
    return fade*(wave + 0.11*sin(x*0.7)*cos(z*0.46)) + ridge*(2.9+3.5*sin(x*0.062+z*0.015)+2.4*cos(z*0.055))
}

public struct ProvingGround {
    public var mesh = Mesh()
    public init() {
        var rng = RandomSeries()
        let soil = V3(repeating:0.5), concrete = V3(0.30,0.323,0.324)
        let iron = V3(0.114,0.132,0.133), wood = V3(0.16,0.15,0.13)
        var coords: [Float] = []
        for i in -56...56 {
            let k = Float(abs(i))
            coords.append(Float(i.signum())*(k<=20 ? k*1.0 : 20+(k-20)*2.3+pow((k-20)/36,3)*85))
        }
        for i in 1..<coords.count { for j in 1..<coords.count {
            let x = coords[i-1], X = coords[i], z = coords[j-1], Z = coords[j]
            mesh.quad(V3(x,elevation(x,z),z),V3(x,elevation(x,Z),Z),
                      V3(X,elevation(X,Z),Z),V3(X,elevation(X,z),z),soil,.ground)
        }}
        // Folded-neck sodium lamp, marker hut, earthworks and survey boards.
        let base = V3(-6.05,elevation(-6.05,1.6),1.6)
        mesh.box(base+V3(0,0.22,0),V3(0.60,0.44,0.61),concrete,.concrete)
        mesh.tube(base,base+up*4.87,0.093,0.061,iron)
        mesh.line(base+up*4.87,lampPosition+V3(-0.22,0.11,0),0.059,iron)
        mesh.box(lampPosition+V3(0,0.105,0),V3(0.53,0.16,0.26),iron)
        mesh.box(lampPosition,V3(0.41,0.065,0.18),V3(1,0.56,0.21),.lamp)

        func barrier(_ p: V3, length l: Float) {
            func ring(_ y: Float,_ w: Float) -> [V3] {
                [V3(-l/2,y,-w),V3(l/2,y,-w),V3(l/2,y,w),V3(-l/2,y,w)].map{$0+p}
            }
            mesh.loft([ring(0,0.49),ring(0.25,0.49),ring(0.68,0.26),ring(1.03,0.23)],concrete,.concrete)
            for x: Float in [-0.37,0.37] {
                let a = p+V3(x*l,1.02,0)
                mesh.line(a,a+V3(0.0,0.09,0),0.021,iron)
                mesh.line(a+V3(0,0.09,0),a+V3(0.13,0.09,0),0.021,iron)
                mesh.line(a+V3(0.13,0.09,0),a+V3(0.13,0,0),0.021,iron)
            }
        }
        for i in 0..<4 {
            let x = 6.6+Float(i)*3.85, z: Float = -6.1
            barrier(V3(x,elevation(x,z),z),length:3.7)
        }
        let board = V3(6.6,elevation(6.6,-9),-9)
        for dx: Float in [-0.67,0.67] { mesh.box(board+V3(dx,1.15,0),V3(0.11,2.30,0.14),iron) }
        mesh.box(board+V3(0,2.27,0),V3(1.98,1.24,0.10),iron,.rangeSign)
        mesh.box(board+V3(0,2.79,0.061),V3(1.80,0.065,0.02),V3(0.63,0.38,0.16),.enamel)

        let hut = V3(8,elevation(8,-27),-27)
        mesh.box(hut+up*1.67,V3(7.3,3.34,3.7),concrete*0.81,.concrete)
        mesh.box(hut+up*3.42,V3(7.9,0.24,4.15),iron)
        mesh.box(hut+V3(0,2.48,1.86),V3(6.25,0.73,0.058),V3(0.091,0.15,0.16),.glass)
        for i in -2...2 { mesh.box(hut+V3(Float(i)*1.12,2.47,1.91),V3(0.095,0.78,0.07),concrete,.concrete) }
        for i in -8...8 {
            let x = Float(i)*4.5,z: Float = -19.2, y = elevation(x,z)
            mesh.line(V3(x,y,z),V3(x,y+1.63,z),0.045,iron)
            if i<8 { for h: Float in [0.73,1.42] {
                mesh.line(V3(x,y+h,z),V3(x+4.5,elevation(x+4.5,z)+h,z),0.016,iron)
            }}
        }
        for i in -4...3 {
            let x = Float(i)*13.0-9,z: Float = -33, p = V3(x,elevation(x,z),z)
            mesh.tube(p,p+up*7.7,0.16,0.105,wood,.wood)
            mesh.box(p+up*7.2,V3(2.6,0.14,0.17),wood,.wood)
            if i<3 {
                for dx: Float in [-0.94,0.94] {
                    var a = p+V3(dx,7.35,0)
                    for k in 1...6 {
                        let f = Float(k)/6
                        let b = V3(x+13*f+dx,7.35+(1-f)*p.y+f*elevation(x+13,z)-2.4*f*(1-f),z)
                        mesh.line(a,b,0.019,iron); a=b
                    }
                }
            }
        }
        // Jagged fir skirts interspersed with sparse, forked winter birches.
        for tree in 0..<670 {
            let x = rng.range(-116,101), z = rng.range(-122,24)
            if (abs(x)<38 && z > -47) || (x > -29 && z > -12) { continue }
            let p = V3(x,elevation(x,z)-0.10,z), h = rng.range(3.2,11.8)
            let lean = V3(rng.range(-0.4,0.4),h,rng.range(-0.3,0.3))
            mesh.tube(p,p+lean,h*0.014,h*0.002,wood,.wood,5)
            if tree%5 < 2 {
                let col = V3(0.060,0.118,0.105)*rng.range(0.72,1.22)
                // Layered whorls with drooping outer tips break up the crown silhouette.
                let crown = rng.range(0.12,0.36), breadth = rng.range(0.12,0.19)
                for j in 0..<7 {
                    let f = crown+Float(j)*(1-crown)*0.127
                    let rad = h*(1-f)*breadth
                    let phase = rng.range(0,6.28), apex = p+lean*min(1.02,f+0.245)
                    for k in 0..<9 {
                        let t = phase+Float(k)*2 * .pi/9, reach = rad*rng.range(0.73,1.22)
                        let axis = V3(cos(t),0,sin(t)), across = V3(-sin(t),0,cos(t))
                        let mid = p+lean*f+axis*reach*0.61, tip = mid+axis*reach*0.39-up*rng.range(0.04,0.35)
                        let left = mid+across*rad*0.30, right = mid-across*rad*0.29
                        let ridge = mid+up*reach*0.29
                        mesh.triangle(apex,left,ridge,col*1.05,.foliage)
                        mesh.triangle(apex,ridge,right,col,.foliage)
                        mesh.triangle(left,tip,ridge,col*0.94,.foliage)
                        mesh.triangle(ridge,tip,right,col*0.83,.foliage)
                    }
                }
            } else {
                for _ in 0..<15 {
                    let f = rng.range(0.27,0.86), t = rng.range(0,6.28), reach = h*(1-f)*rng.range(0.19,0.36)
                    let a = p+lean*f, b = a+V3(cos(t)*reach,reach*0.37,sin(t)*reach)
                    let c = b+V3(cos(t)*reach*0.5,reach*0.9,sin(t)*reach*0.5)
                    mesh.tube(a,b,0.047,0.028,wood,.wood,4); mesh.tube(b,c,0.030,0.010,wood,.wood,4)
                    let fork = b+V3(cos(t+0.76)*reach*0.54,reach*0.57,sin(t+0.76)*reach*0.54)
                    mesh.tube(b,fork,0.021,0.008,wood,.wood,3)
                }
            }
        }
        // Tawny sedge growing through the margins of the packed lane.
        for _ in 0..<1650 {
            let x = rng.range(-37,32), z = rng.range(-34,17)
            if abs(z-0.012*x*x)<2.65 || (abs(x)<4 && abs(z)<2) { continue }
            let crossing = abs(abs(x-1.85-z*0.55+0.028*z*z)-1.33)
            if z>2 && crossing<0.46 {continue}
            let p = V3(x,elevation(x,z)-0.045,z), h = rng.range(0.12,0.46)
            for _ in 0..<5 {
                let a = p+V3(rng.range(-0.19,0.19),0,rng.range(-0.16,0.16))
                let b = a+V3(rng.range(-0.155,0.12),h*rng.range(0.61,1.2),rng.range(-0.12,0.12))
                mesh.triangle(a-V3(0.011,0,0),a+V3(0.011,0,0),b,V3(0.31,0.28,0.185),.grass)
            }
        }
    }
}
