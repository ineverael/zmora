import SwiftUI

// The parade and the vectorscope. The picture of the chart comes ready, here are only its lines.
struct ChartView:View {
    let kind:Int
    let image:CGImage?
    private let zoom=1.35      // ordinary films keep near the middle of a vectorscope
    var body:some View {
        Canvas {ctx,size in
            if kind==2 {
                for v in [0.0,0.25,0.5,0.75,1.0] {
                    var l=Path();l.move(to:CGPoint(x:0,y:size.height*(1-v)));l.addLine(to:CGPoint(x:size.width,y:size.height*(1-v)));ctx.stroke(l,with:.color(.white.opacity(0.12)),lineWidth:0.5)
                }
                if let image {ctx.blendMode = .plusLighter;ctx.draw(Image(decorative:image,scale:1),in:CGRect(origin:.zero,size:size));ctx.blendMode = .normal}
                for k in 1...2 {var l=Path();l.move(to:CGPoint(x:size.width*Double(k)/3,y:0));l.addLine(to:CGPoint(x:size.width*Double(k)/3,y:size.height));ctx.stroke(l,with:.color(.white.opacity(0.25)),lineWidth:0.5)}
            } else {
                let r=size.height/2-3,mid=CGPoint(x:size.width/2,y:size.height/2),full=size.height*zoom
                func at(_ x:Double,_ y:Double)->CGPoint {CGPoint(x:mid.x+(x-0.5)*full,y:mid.y-(y-0.5)*full)}
                ctx.stroke(Path(ellipseIn:CGRect(x:mid.x-r,y:mid.y-r,width:2*r,height:2*r)),with:.color(.white.opacity(0.2)),lineWidth:0.5)
                var cross=Path();cross.move(to:CGPoint(x:mid.x-r,y:mid.y));cross.addLine(to:CGPoint(x:mid.x+r,y:mid.y));cross.move(to:CGPoint(x:mid.x,y:mid.y-r));cross.addLine(to:CGPoint(x:mid.x,y:mid.y+r));ctx.stroke(cross,with:.color(.white.opacity(0.12)),lineWidth:0.5)
                if let image {ctx.blendMode = .plusLighter;ctx.draw(Image(decorative:image,scale:1),in:CGRect(x:mid.x-full/2,y:mid.y-full/2,width:full,height:full));ctx.blendMode = .normal}
                let a:Double=Skin.line * .pi/180,end=CGPoint(x:mid.x+CGFloat(Darwin.cos(a))*r,y:mid.y-CGFloat(Darwin.sin(a))*r);var skin=Path();skin.move(to:mid);skin.addLine(to:end)
                ctx.stroke(skin,with:.color(Color.head),lineWidth:1)
                ctx.draw(Text(tr("skóra")).font(.system(size:9)).foregroundColor(.head),at:CGPoint(x:end.x-4,y:end.y+4),anchor:.trailing)
                for (name,c) in Chart.marks {
                    let p=Chart.spot(c),v=CGPoint(x:p.x-0.5,y:p.y-0.5),k=(r-7)/hypot(v.x,v.y)
                    ctx.draw(Text(name).font(.system(size:8)).foregroundColor(.faint),at:CGPoint(x:mid.x+v.x*k,y:mid.y-v.y*k))
                }
            }
        }.frame(height:kind==2 ? 96:150).background(Color.black).clipShape(RoundedRectangle(cornerRadius:4)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.line,lineWidth:1))
        .accessibilityElement(children:.ignore).accessibilityLabel(kind==2 ? tr("Parada RGB"):tr("Wektoroskop"))
        .help(kind==2 ? tr("Czerwony, zielony i niebieski obok siebie. Gdy szare rzeczy leżą w nich na tej samej wysokości, biel jest dobra."):tr("Kolory bez jasności: im dalej od środka, tym mocniejsze. Skóra o każdej karnacji leży blisko kreski „skóra”."))
    }
}
