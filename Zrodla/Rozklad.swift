import SwiftUI

// Tools keep their size. A wider panel gets more of them in a row, and later more columns.
struct Knobs:Layout {
    var least=62.0
    var most=80.0
    private func plan(_ width:Double,_ n:Int)->(columns:Int,cell:Double) {
        let c=max(1,min(n,Int(width/least)))
        return (c,min(most,width/Double(c)))
    }
    private func rows(_ v:Subviews,_ columns:Int,_ cell:Double)->[Double] {
        stride(from:0,to:v.count,by:columns).map{i in v[i..<min(v.count,i+columns)].map{$0.sizeThatFits(ProposedViewSize(width:cell,height:nil)).height}.max() ?? 0}
    }
    private func room(_ p:ProposedViewSize,_ n:Int)->Double {let all=most*Double(n),w:Double=p.width.map{Double($0)} ?? all;return w.isFinite ? w:all}
    func sizeThatFits(proposal p:ProposedViewSize,subviews v:Subviews,cache:inout ())->CGSize {
        guard !v.isEmpty else {return .zero}
        let a=plan(room(p,v.count),v.count),h=rows(v,a.columns,a.cell)
        return CGSize(width:a.cell*Double(a.columns),height:h.reduce(0,+)+8*Double(h.count-1))
    }
    func placeSubviews(in r:CGRect,proposal p:ProposedViewSize,subviews v:Subviews,cache:inout ()) {
        guard !v.isEmpty else {return}
        let a=plan(room(p,v.count),v.count),h=rows(v,a.columns,a.cell)
        var y=r.minY
        for i in v.indices {
            v[i].place(at:CGPoint(x:r.minX+a.cell*Double(i%a.columns),y:y),proposal:ProposedViewSize(width:a.cell,height:h[i/a.columns]))
            if i%a.columns==a.columns-1 {y+=h[i/a.columns]+8}
        }
    }
}
// Groups of tools: one below another in a narrow panel, side by side in a wide one.
struct Sections:Layout {
    var least=250.0
    var gap=18.0
    private func plan(_ width:Double,_ v:Subviews)->(cell:Double,spots:[CGPoint],height:Double) {
        let c=max(1,Int((width+gap)/(least+gap))),cell=(width-gap*Double(c-1))/Double(c)
        var ends=[Double](repeating:0,count:c),spots:[CGPoint]=[]
        for s in v {
            // The highest free place. A small difference does not move a group to the other side.
            var k=0
            for i in ends.indices where ends[i]<ends[k]-1 {k=i}
            spots.append(CGPoint(x:Double(k)*(cell+gap),y:ends[k]))
            ends[k]+=s.sizeThatFits(ProposedViewSize(width:cell,height:nil)).height+12
        }
        return (cell,spots,max(0,(ends.max() ?? 0)-12))
    }
    private func room(_ p:ProposedViewSize)->Double {let w:Double=p.width.map{Double($0)} ?? least;return w.isFinite ? max(1,w):least}
    func sizeThatFits(proposal p:ProposedViewSize,subviews v:Subviews,cache:inout ())->CGSize {
        CGSize(width:room(p),height:plan(room(p),v).height)
    }
    func placeSubviews(in r:CGRect,proposal p:ProposedViewSize,subviews v:Subviews,cache:inout ()) {
        let a=plan(r.width,v)
        for (s,q) in zip(v,a.spots) {s.place(at:CGPoint(x:r.minX+q.x,y:r.minY+q.y),proposal:ProposedViewSize(width:a.cell,height:nil))}
    }
}
struct Block<C:View>:View {
    var line=true
    @ViewBuilder let content:C
    var body:some View {
        VStack(alignment:.leading,spacing:10) {if line {Rule()};content}.frame(maxWidth:.infinity,alignment:.leading)
    }
}
