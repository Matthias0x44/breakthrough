import Foundation

/// A coarse loft. Columns run around the perimeter, rows run from bottom to top.
/// Adding a seam interpolates its neighbours so the surface is unchanged until dragged.
public struct PanelGrid: Codable, Equatable {
    public private(set) var columns: [Double]
    public private(set) var rows: [Double]
    public var shifts: [[SIMD2<Double>]]
    public let sides: Int

    public init(sides: Int, bands: Int) {
        self.sides=sides
        columns=(0..<sides).map(Double.init)
        rows=(0...bands).map(Double.init)
        shifts=Array(repeating:Array(repeating:.zero,count:sides),count:bands+1)
    }
    enum CodingKeys: CodingKey { case columns, rows, shifts, sides }
    public init(from decoder: Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        sides=try c.decode(Int.self,forKey:.sides)
        columns=try c.decode([Double].self,forKey:.columns)
        rows=try c.decode([Double].self,forKey:.rows)
        shifts=try c.decode([[SIMD2<Double>]].self,forKey:.shifts)
        guard [4,8].contains(sides), columns.count<=64,rows.count<=24,
              columns.first==0,(columns.last ?? 0)<Double(sides), rows.first==0,
              let top=rows.last,[1.0,2.0,3.0].contains(top),
              (0..<sides).allSatisfy({columns.contains(Double($0))}),
              (0...Int(top)).allSatisfy({rows.contains(Double($0))}),
              zip(columns,columns.dropFirst()).allSatisfy(<),zip(rows,rows.dropFirst()).allSatisfy(<),
              shifts.count==rows.count,shifts.allSatisfy({$0.count==columns.count})
        else {throw DecodingError.dataCorruptedError(forKey:.shifts,in:c,debugDescription:"Invalid panel grid")}
    }
    public mutating func splitColumn(at u: Double) {
        guard u.isFinite,u>0,u<Double(sides),columns.count<64, !columns.contains(u),let lo=columns.lastIndex(where:{$0<u}) else {return}
        let next=(lo+1)%columns.count
        let t=(u-columns[lo])/((next==0 ? Double(sides):columns[next])-columns[lo])
        for i in shifts.indices {
            let a=shifts[i][lo],b=shifts[i][next]
            shifts[i].insert(a+(b-a)*t,at:lo+1)
        }
        columns.insert(u,at:lo+1)
    }
    public mutating func splitRow(at v: Double) {
        guard rows.count<24,!rows.contains(v),let hi=rows.firstIndex(where:{$0>v}),hi>0 else {return}
        let t=(v-rows[hi-1])/(rows[hi]-rows[hi-1])
        let new=zip(shifts[hi-1],shifts[hi]).map { $0+($1-$0)*t }
        shifts.insert(new,at:hi); rows.insert(v,at:hi)
    }
    public mutating func removeColumn(_ u:Double) {
        guard u != u.rounded(),let j=columns.firstIndex(of:u) else {return}
        columns.remove(at:j)
        for i in shifts.indices {shifts[i].remove(at:j)}
    }
    public mutating func removeRow(_ v:Double) {
        guard v != v.rounded(),let i=rows.firstIndex(of:v) else {return}
        rows.remove(at:i);shifts.remove(at:i)
    }
    /// Where perimeter position `u` lands when reflected across the centreline, so left and right swap, or across the
    /// middle from front to back. Corners land on corners on both the rectangle and the octagon.
    public static func reflection(_ u:Double,sides:Int,frontToBack:Bool)->Double {
        let n=Double(sides), m=((frontToBack ? 1:n/2+1)-u).truncatingRemainder(dividingBy:n)
        return m<0 ? m+n:m
    }
    /// The column at perimeter position `u`, allowing for rounding in reflected positions.
    public func column(at u:Double)->Int? { columns.firstIndex { abs($0-u)<1e-9 } }

    /// Furthest inward movement of each rectangular wall at these rows.
    public func insets(rows indices:[Int])->(rear:Double,front:Double,side:Double) {
        var rear=0.0, front=0.0, side=0.0
        for i in indices {
            for (j,u) in columns.enumerated() {
                let p=shifts[i][j]
                if u>=3 || u==0 {rear=max(rear,p.x)}
                if u>=1 && u<=2 {front=max(front,-p.x)}
                if u<=1 {side=max(side,p.y)}
                if u>=2 && u<=3 {side=max(side,-p.y)}
            }
        }
        return (rear,front,side)
    }
}

public extension VehicleDesign {
    /// The furthest tub station sets the gauge of both straight track runs.
    var trackHullHalfWidth:Double {
        guard let grid=hull.form?.grid else {return max(tubFloorWidth,lowerHullHalfWidth)}
        var result=0.0
        for (i,v) in grid.rows.enumerated() where v<=1 {
            let w=tubFloorWidth+(lowerHullHalfWidth-tubFloorWidth)*v
            for (j,u) in grid.columns.enumerated() {
                let plan = u<1 ? -1 : u<2 ? 2*(u-1)-1 : u<3 ? 1 : 1-2*(u-3)
                result=max(result,abs(w*plan+grid.shifts[i][j].y*stockTubWidth))
            }
        }
        return result
    }
}
