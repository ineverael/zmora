import Foundation
import CoreGraphics
import simd

// Two more charts of the finished preview frame. Each is a ready small picture, so the window only shows it.
enum Chart {
    struct Picture:Equatable {let image:CGImage;static func ==(a:Picture,b:Picture)->Bool {a.image===b.image}}
    static func draw(_ kind:Int,_ p:[UInt8],width:Int,height:Int)->Picture? {
        (kind==2 ? paradeImage(parade(p,width:width,height:height)):vectorImage(vectors(p,width:width,height:height))).map{Picture(image:$0)}
    }
    static let columns = 240,rows = 100,side = 160
    private static let glow:[UInt8] = (0...1023).map{UInt8(min(255,255*pow(Double($0)/1023,0.55)))}
    private static func image(_ p:[UInt8],_ w:Int,_ h:Int)->CGImage? {
        CGDataProvider(data:Data(p) as CFData).flatMap{CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:$0,decode:nil,shouldInterpolate:true,intent:.defaultIntent)}
    }
    // How many pixels of each channel have each level, column by column: red, green and blue beside one another. Row 0 is black.
    static func parade(_ p:[UInt8],width:Int,height:Int)->[Float] {
        var n = [Float](repeating:0,count:columns*rows);let third = columns/3
        guard width>0,height>0,p.count>=width*height*4 else {return n}
        let row = (0..<256).map{($0*(rows-1)+127)/255*columns},col = (0..<width).map{$0*third/width}
        p.withUnsafeBufferPointer{p in n.withUnsafeMutableBufferPointer{n in
            var i = 0
            for _ in 0..<height {for x in 0..<width {
                n[row[Int(p[i])]+col[x]] += 1;n[row[Int(p[i+1])]+third+col[x]] += 1;n[row[Int(p[i+2])]+2*third+col[x]] += 1;i += 4
            }}
        }}
        let top = Float(height)*Float(width)/Float(third)/8;for k in n.indices {n[k] = min(1,n[k]/top)};return n
    }
    static func paradeImage(_ n:[Float])->CGImage? {
        var o = [UInt8](repeating:0,count:columns*rows*4);let third = columns/3
        for r in 0..<rows {for c in 0..<columns {
            let v = n[r*columns+c];guard v>0.01 else {continue}
            let g = Int(glow[Int(v*1023)]),k = ((rows-1-r)*columns+c)*4,ch = c/third
            for q in 0..<3 {o[k+q] = UInt8(q==ch ? g:g*(ch==2 ? 45:22)/100)};o[k+3] = UInt8(g)
        }}
        return image(o,columns,rows)
    }
    // Colours alone, without brightness: grey in the middle, stronger colours further out. Row 0 is the bottom.
    static func vectors(_ p:[UInt8],width:Int,height:Int)->[Float] {
        var n = [Float](repeating:0,count:side*side)
        guard width>0,height>0,p.count>=width*height*4 else {return n}
        p.withUnsafeBufferPointer{p in n.withUnsafeMutableBufferPointer{n in
            // Whole numbers: Cb and Cr of Rec.709 times 65536, one step of the chart is 255/side levels.
            for i in stride(from:0,to:width*height*4,by:4) {
                let r = Int(p[i]),g = Int(p[i+1]),b = Int(p[i+2])
                let u = (-7509*r-25259*g+32768*b)*side/255,w = (32768*r-29763*g-3005*b)*side/255
                let x = min(side-1,max(0,side/2+(u>>16))),y = min(side-1,max(0,side/2+(w>>16)));n[y*side+x] += 1
            }
        }}
        let top = Float(width*height)/900;for k in n.indices {n[k] = min(1,n[k]/top)};return n
    }
    static func vectorImage(_ n:[Float])->CGImage? {
        var o = [UInt8](repeating:0,count:side*side*4)
        for r in 0..<side {for c in 0..<side {
            let v = n[r*side+c];guard v>0 else {continue}
            // Every point has the colour it speaks of.
            let cb = (Double(c)+0.5)/Double(side)-0.5,cr = (Double(r)+0.5)/Double(side)-0.5,y = 0.62
            let rgb = simd_clamp(SIMD3(y+1.5748*cr,y-0.1873*cb-0.4681*cr,y+1.8556*cb),SIMD3(repeating:0),SIMD3(repeating:1)),g = max(70,Double(glow[Int(v*1023)])),k = ((side-1-r)*side+c)*4
            o[k] = UInt8(rgb.x*g);o[k+1] = UInt8(rgb.y*g);o[k+2] = UInt8(rgb.z*g);o[k+3] = UInt8(g)
        }}
        return image(o,side,side)
    }
    // Where a colour lies on the chart, 0...1 from its bottom left corner.
    static func spot(_ c:SIMD3<Double>)->CGPoint {let v = Skin.chroma(c);return CGPoint(x:0.5+v.x,y:0.5+v.y)}
    static let marks:[(String,SIMD3<Double>)] = [("R",SIMD3(0.75,0,0)),("Mg",SIMD3(0.75,0,0.75)),("B",SIMD3(0,0,0.75)),("Cy",SIMD3(0,0.75,0.75)),("G",SIMD3(0,0.75,0)),("Yl",SIMD3(0.75,0.75,0))]
}
