import Foundation

// Who gets a turn of the wheel: the knob the pointer rests on, or the panel.
func testKnobWheel() throws {
    let a = UUID(),b = UUID(),here = CGPoint(x:100,y:100),far = CGPoint(x:140,y:100)
    var s = Spin()
    check(s.take(.notch,at:1,mouse:here) == .panel,"poza pokrętłem przewija się panel")
    s = Spin();s.enter(a,at:1)
    check(s.ready(at:1.2,mouse:here)==nil && s.take(.notch,at:1.2,mouse:here) == .panel,"kursor tylko przejeżdża nad pokrętłem")
    s = Spin();s.enter(a,at:1)
    check(s.ready(at:1.5,mouse:here)==a,"kursor spoczywa na pokrętle")
    check(s.take(.notch,at:1.5,mouse:here) == .knob(a) && s.take(.notch,at:1.6,mouse:here) == .knob(a) && s.take(.notch,at:3,mouse:here) == .knob(a),"kółko kręci pokrętłem")
    // The panel moves and brings a knob under the pointer, which stands still.
    s = Spin();check(s.take(.began,at:1,mouse:here) == .panel,"panel rusza");s.enter(a,at:1.1)
    check(s.take(.going,at:1.6,mouse:here) == .panel && s.take(.glide,at:2.2,mouse:here) == .panel,"rozpęd panelu nie rusza pokrętła")
    check(s.take(.notch,at:4,mouse:here) == .panel && s.take(.notch,at:6,mouse:here) == .panel,"kolejne ząbki dalej przewijają panel")
    check(s.ready(at:7,mouse:far)==a && s.take(.notch,at:7,mouse:far) == .knob(a),"po ruchu myszą pokrętło działa")
    // Magic Mouse: the finger turns, the glide after it does nothing.
    s = Spin();s.enter(a,at:1)
    check(s.take(.began,at:2,mouse:here) == .knob(a) && s.take(.going,at:2.1,mouse:here) == .knob(a) && s.take(.glide,at:2.2,mouse:here) == .nobody,"rozpęd gładzika nie zmienia nastawy")
    // The pointer leaves in the middle of a move: neither the next knob nor the panel jumps.
    s = Spin();s.enter(a,at:1);check(s.take(.began,at:2,mouse:here) == .knob(a),"ruch na pokrętle");s.leave(a);s.enter(b,at:2.1)
    check(s.take(.going,at:2.6,mouse:far) == .nobody,"ruch zaczęty na jednym pokrętle nie przechodzi na drugie")
    check(s.take(.began,at:3,mouse:far) == .knob(b),"nowy ruch bierze drugie pokrętło")
    check(Spin.step(1,precise:false,inverted:false,slow:false)==0.02 && Spin.step(-1,precise:false,inverted:true,slow:false)==0.02,"do przodu zawsze dodaje")
    check(abs(Spin.step(50,precise:true,inverted:false,slow:false)-0.1)<1e-9 && Spin.step(1,precise:false,inverted:false,slow:true)==0.005,"gładzik i wolniejszy krok z Shift")
    check(Spin.step(40,precise:false,inverted:false,slow:false)==0.1,"szybkie kółko nie przeskakuje całej skali")
}
