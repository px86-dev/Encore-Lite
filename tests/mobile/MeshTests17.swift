import Foundation

@main
enum MeshTests17 {
    typealias M = EncoreMeshMath17
    typealias P = SIMD2<Float>
    typealias C = SIMD4<Float>

    static func main() {
        let points: [P] = [P(0,0), P(1,0), P(0,1), P(1,1)]
        var handles: [P] = []
        for p in points {
            handles.append(contentsOf: [p - P(1/3,0), p - P(0,1/3), p + P(1/3,0), p + P(0,1/3)])
        }
        let mid = M.patch(0,1,2,3,0.5,0.5,points,handles)
        precondition(abs(mid.x-0.5)<0.0001 && abs(mid.y-0.5)<0.0001)
        handles[2].y = 0.4
        handles[4].y = 0.4
        let top = M.patch(0,1,2,3,0.5,0,points,handles)
        precondition(abs(top.y-0.3)<0.0001)
        precondition(M.patch(0,1,2,3,0,0,points,handles) == points[0])
        precondition(M.patch(0,1,2,3,1,1,points,handles) == points[3])
        let red = C(1,0,0,1), blue = C(0,0,1,1)
        for perceptual in [false,true] {
            for color in [red, blue, C(1,1,1,1), C(0.4,0.8,0.6,0.4), C(0,0,0,0)] {
                let value = M.rgba(M.ink(color, perceptual: perceptual), perceptual: perceptual)
                for i in 0..<3 { precondition(abs(value[i]-color[i]*color.w)<0.0001) }
                precondition(value.w == color.w)
            }
            let invisible = M.ink(C(0,1,0,0), perceptual: perceptual)
            let semi = M.rgba((M.ink(red, perceptual: perceptual)+invisible)*0.5, perceptual: perceptual)
            precondition(abs(semi.x-0.5)<0.0001 && semi.y<0.0001 && semi.z<0.0001 && semi.w==0.5)
        }
        func paint(_ h: [P], _ perceptual: Bool, _ smooth: Bool, _ width: Int = 2, _ points2: [P]? = nil) -> [UInt8]? {
            M.render(width: width, height: 2, points: points2 ?? points, handles: h, colors: [red,blue,red,blue],
                     background: .zero, smooth: smooth, perceptual: perceptual, rasterWidth: 65, rasterHeight: 39)
        }
        let flat = paint([],false,false)!
        let curved = paint(handles,false,false)!
        precondition(flat.count == 65*39*4 && flat[32*4+3]==255 && curved[32*4+3]==0)
        precondition((0..<(65*39)).allSatisfy { flat[$0*4+3] == 255 })
        let perceptual = paint([],true,false)!
        precondition(flat != perceptual)
        precondition(paint([],false,true) != flat)
        precondition(paint([],false,false,Int.max) == nil)
        precondition(paint([P.zero],false,false) == nil)
        precondition(paint([],false,false,2,[P(.nan,0),P(1,0),P(0,1),P(1,1)]) != nil)
        precondition(paint([],false,false,2,[P(-1e30,0),P(1,0),P(0,1),P(1,1)]) != nil)
        precondition(M.rasterSize(width: 0.1,height: 0.2,scale: 2)! == (1,1))
        precondition(M.rasterSize(width: 8192,height: 4096,scale: 3)! == (512,256))
        precondition(M.rasterSize(width: .nan,height: 46,scale: 2) == nil)
        print("Mesh controls, seams, alpha, color spaces, resolution and nonfinite inputs passed")
    }
}
