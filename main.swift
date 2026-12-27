import AppKit
import ApplicationServices
import QuartzCore

final class CarView: NSView {
    var angle: CGFloat = 0
    var phase: CGFloat = 0
    var paint = NSColor(srgbRed: 0.56, green: 0.69, blue: 0.82, alpha: 1)
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState(); c.translateBy(x: bounds.midX, y: bounds.midY); c.rotate(by: angle); c.scaleBy(x: 0.92, y: 0.92); c.translateBy(x: -50, y: -23)
        func col(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->CGColor { NSColor(srgbRed:r,green:g,blue:b,alpha:a).cgColor }
        func path(_ f:(CGMutablePath)->Void)->CGPath { let p=CGMutablePath(); f(p); return p }
        func fill(_ p:CGPath,_ color:CGColor){c.addPath(p);c.setFillColor(color);c.fillPath()}
        func line(_ p:CGPath,_ color:CGColor,_ width:CGFloat){c.addPath(p);c.setStrokeColor(color);c.setLineWidth(width);c.strokePath()}
        func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:CGColor){c.setFillColor(color);c.fill(CGRect(x:x,y:y,width:w,height:h))}
        func ellipse(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:CGColor){c.setFillColor(color);c.fillEllipse(in:CGRect(x:x,y:y,width:w,height:h))}
        func gradient(_ p:CGPath,_ colors:[CGColor],_ bottom:CGFloat,_ top:CGFloat){c.saveGState();c.addPath(p);c.clip();if let g=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:nil){c.drawLinearGradient(g,start:CGPoint(x:0,y:bottom),end:CGPoint(x:0,y:top),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])};c.restoreGState()}
        // Original hand-drawn G-series silhouette, nose facing right.
        for i in 0..<5 {let q=CGFloat(i);ellipse(3+q,1+q*0.35,94-2*q,7-q*0.6,col(0,0,0,0.08))}
        let body=path{p in
            p.move(to:CGPoint(x:3,y:13));p.addLine(to:CGPoint(x:3,y:23));p.addQuadCurve(to:CGPoint(x:15,y:28),control:CGPoint(x:7,y:27));p.addCurve(to:CGPoint(x:42,y:43),control1:CGPoint(x:24,y:30),control2:CGPoint(x:30,y:43));p.addCurve(to:CGPoint(x:63,y:35),control1:CGPoint(x:53,y:45),control2:CGPoint(x:59,y:40));p.addLine(to:CGPoint(x:73,y:28));p.addQuadCurve(to:CGPoint(x:88,y:30),control:CGPoint(x:82,y:28));p.addQuadCurve(to:CGPoint(x:96,y:22),control:CGPoint(x:94,y:29));p.addLine(to:CGPoint(x:98,y:13));p.addLine(to:CGPoint(x:98,y:10));p.addLine(to:CGPoint(x:3,y:10));p.closeSubpath()
            for x:CGFloat in [21,79]{p.addEllipse(in:CGRect(x:x-11,y:1,width:22,height:22))}
        }
        c.saveGState();c.addPath(body);c.clip(using:.evenOdd);gradient(path{$0.addRect(CGRect(x:0,y:0,width:100,height:46))},[col(0.09,0.15,0.22),col(0.22,0.35,0.48),col(0.54,0.72,0.85),col(0.25,0.39,0.53),col(0.79,0.88,0.94)],10,44)
        rect(3,13,95,2,col(0.06,0.07,0.08));rect(4,16,93,0.8,col(0.65,0.78,0.86,0.7));rect(4,24,91,0.65,col(0.85,0.94,1,0.45))
        for i in 0..<110 {let x=CGFloat((i*37)%95)+3;let y=CGFloat((i*19)%30)+12;rect(x,y,0.22,0.22,col(1,1,1,0.12))};c.restoreGState()
        let glass=path{p in p.move(to:CGPoint(x:18,y:28));p.addCurve(to:CGPoint(x:42,y:40),control1:CGPoint(x:27,y:32),control2:CGPoint(x:33,y:40));p.addQuadCurve(to:CGPoint(x:59,y:36),control:CGPoint(x:52,y:42));p.addLine(to:CGPoint(x:68,y:28));p.closeSubpath()}
        gradient(glass,[col(0.05,0.07,0.09),col(0.13,0.21,0.28),col(0.47,0.60,0.69)],28,41);line(glass,col(0.04,0.05,0.06),1.4)
        line(path{p in p.move(to:CGPoint(x:39,y:28));p.addLine(to:CGPoint(x:41,y:40));p.move(to:CGPoint(x:58,y:28));p.addLine(to:CGPoint(x:55,y:38))},col(0.05,0.06,0.07),1.5)
        line(path{p in p.move(to:CGPoint(x:40,y:27));p.addLine(to:CGPoint(x:39,y:16));p.addQuadCurve(to:CGPoint(x:66,y:16),control:CGPoint(x:51,y:14));p.addLine(to:CGPoint(x:68,y:27))},col(0.08,0.13,0.19,0.85),0.65)
        rect(43,25,5,0.9,col(0.06,0.07,0.08));ellipse(64,27,6,3,col(0.29,0.44,0.58));rect(65,26,1,2,col(0.06,0.07,0.08))
        rect(3,17,8,3,col(0.08,0.09,0.10));rect(90,16,8,3,col(0.08,0.09,0.10));for i in 0..<4{rect(5+CGFloat(i)*1.3,17,0.45,3,col(0.35,0.36,0.37));rect(91+CGFloat(i)*1.3,16,0.45,3,col(0.35,0.36,0.37))}
        rect(3,23,6,2.5,col(0.65,0.06,0.08));rect(3,24,5,0.7,col(1,0.29,0.22));rect(91,20,5,2,col(0.95,0.48,0.12));ellipse(90,25,5,5,col(0.12,0.16,0.19));ellipse(91,26,3.5,3.5,col(0.86,0.93,0.96));ellipse(92,28,1.5,1,col(1,1,1))
        for x:CGFloat in [21,79] {
            ellipse(x-10,2,20,20,col(0.035,0.04,0.045));ellipse(x-8.8,3.2,17.6,17.6,col(0.13,0.14,0.15));ellipse(x-7.2,4.8,14.4,14.4,col(0.69,0.72,0.74));ellipse(x-6.1,5.9,12.2,12.2,col(0.06,0.07,0.08));
            for i in 0..<5 {let a=phase+CGFloat(i)*2*CGFloat.pi/5; c.saveGState();c.translateBy(x:x,y:12);c.rotate(by:a);ellipse(-1.35,1.2,2.7,4.4,col(0.65,0.69,0.72));c.restoreGState()};ellipse(x-1.5,10.5,3,3,col(0.46,0.48,0.50));ellipse(x-0.6,11.4,1.2,1.2,col(0.77,0.60,0.31))
        }
        c.restoreGState()
    }
}
final class Overlay: NSObject, NSApplicationDelegate {
    var panel: NSPanel!; var car: CarView!; var timer: Timer?; var item: NSStatusItem!; var distance: CGFloat = 0; var last = ProcessInfo.processInfo.systemUptime; var paused = false; var speed: CGFloat = 85; var tick = 0; var target: CGRect?; var status: NSMenuItem!
    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:112,height:112),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false; panel.backgroundColor = .clear; panel.hasShadow=false; panel.ignoresMouseEvents=true; panel.level = .floating; panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]; panel.hidesOnDeactivate=false; panel.isReleasedWhenClosed=false
        car=CarView(frame:NSRect(x:0,y:0,width:112,height:112)); panel.contentView=car
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength); item.button?.title="911"; let menu=NSMenu(); status=NSMenuItem(title:"Waiting for VS Code",action:nil,keyEquivalent:""); menu.addItem(status)
        for (title,action) in [("Pause / Resume",#selector(toggle)),("Slower",#selector(slower)),("Faster",#selector(faster)),("Quit Obsidian Drive",#selector(quit))] { let m=NSMenuItem(title:title,action:action,keyEquivalent:""); m.target=self; menu.addItem(m) }; item.menu=menu
        timer=Timer.scheduledTimer(withTimeInterval:1.0/30.0,repeats:true){ [weak self] _ in self?.update() }; if let timer=timer { RunLoop.main.add(timer,forMode:.common) }
    }
    @objc func toggle(){paused.toggle()}; @objc func slower(){speed=max(20,speed-20)}; @objc func faster(){speed=min(240,speed+20)}; @objc func quit(){NSApp.terminate(nil)}
    func findWindow()->CGRect? {
        guard let app=NSWorkspace.shared.frontmostApplication, ["com.microsoft.VSCode","com.microsoft.VSCodeInsiders"].contains(app.bundleIdentifier ?? "") else { return nil }
        guard let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else { return nil }
        for w in windows { guard (w[kCGWindowOwnerPID as String] as? Int)==Int(app.processIdentifier), (w[kCGWindowLayer as String] as? Int)==0, let b=w[kCGWindowBounds as String] as? [String:Any], let r=CGRect(dictionaryRepresentation:b as CFDictionary),r.width>200,r.height>150 else {continue}; let h=NSScreen.screens.first?.frame.maxY ?? 0; return CGRect(x:r.minX,y:h-r.maxY,width:r.width,height:r.height) }; return nil
    }
    func update(){ let now=ProcessInfo.processInfo.systemUptime; let dt=min(now-last,0.1); last=now; tick+=1; if tick%6==1 {target=findWindow()}; guard let r=target else {panel.orderOut(nil);status.title="Waiting for VS Code";return}; status.title=paused ? "Parked" : "Driving"; if !paused {distance += CGFloat(dt)*speed;car.phase -= CGFloat(dt)*speed/7}; let a=r.insetBy(dx:-8,dy:-8); let w=a.width,h=a.height; let perimeter=2*(w+h); distance=distance.truncatingRemainder(dividingBy:perimeter); let d=distance; var p:CGPoint; var angle:CGFloat
        if d<w {p=CGPoint(x:a.minX+d,y:a.minY);angle=0} else if d<w+h {p=CGPoint(x:a.maxX,y:a.minY+d-w);angle = .pi/2} else if d<2*w+h {p=CGPoint(x:a.maxX-(d-w-h),y:a.maxY);angle = .pi} else {p=CGPoint(x:a.minX,y:a.maxY-(d-2*w-h));angle = -.pi/2}
        // Keep the accessory visible even when the editor touches a display edge.
        if let screen=NSScreen.screens.first(where:{$0.frame.intersects(r)}) {let f=screen.visibleFrame; p.x=min(max(p.x,f.minX+48),f.maxX-48);p.y=min(max(p.y,f.minY+48),f.maxY-48)}
        car.angle=angle;car.needsDisplay=true;panel.setFrameOrigin(NSPoint(x:p.x-56,y:p.y-56));if !panel.isVisible {panel.orderFrontRegardless()}
    }
}
let app=NSApplication.shared; let delegate=Overlay(); app.delegate=delegate; app.setActivationPolicy(.accessory); app.run()
