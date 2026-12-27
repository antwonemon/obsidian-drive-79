import AppKit
import CoreGraphics
import Foundation

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.translateBy(x: 0, y: CGFloat(size))
c.scaleBy(x: 2, y: -2)
func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: a)
}
func fill(_ hex: UInt32, _ path: CGPath) {
    c.setFillColor(color(hex)); c.addPath(path); c.fillPath()
}
func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
func line(_ x1:CGFloat,_ y1:CGFloat,_ x2:CGFloat,_ y2:CGFloat,_ hex:UInt32,_ width:CGFloat,_ alpha:CGFloat = 1) {
    c.setStrokeColor(color(hex,alpha)); c.setLineWidth(width); c.setLineCap(.round); c.move(to:point(x1,y1)); c.addLine(to:point(x2,y2)); c.strokePath()
}
let bg = CGPath(roundedRect:CGRect(x:22,y:22,width:468,height:468),cornerWidth:104,cornerHeight:104,transform:nil)
fill(0x242c30,bg)
c.setStrokeColor(color(0x4d575c)); c.setLineWidth(2); c.addPath(bg); c.strokePath()
c.saveGState(); c.translateBy(x:0,y:1)
let p=CGMutablePath()
p.move(to:point(56,284)); p.addQuadCurve(to:point(70,255),control:point(58,266)); p.addQuadCurve(to:point(119,236),control:point(89,243)); p.addLine(to:point(156,230)); p.addQuadCurve(to:point(211,190),control:point(180,202)); p.addQuadCurve(to:point(270,193),control:point(246,182)); p.addQuadCurve(to:point(345,235),control:point(310,208)); p.addLine(to:point(374,242)); p.addQuadCurve(to:point(432,253),control:point(406,242)); p.addQuadCurve(to:point(449,280),control:point(444,263)); p.addLine(to:point(452,294)); p.addQuadCurve(to:point(419,302),control:point(443,302)); p.addLine(to:point(400,302)); p.addQuadCurve(to:point(329,302),control:point(364.5,230)); p.addLine(to:point(182,302)); p.addQuadCurve(to:point(111,302),control:point(146.5,230)); p.addLine(to:point(77,302)); p.addQuadCurve(to:point(56,292),control:point(60,300)); p.closeSubpath(); fill(0xe4e9e6,p)
let w1=CGMutablePath(); w1.move(to:point(175,229)); w1.addQuadCurve(to:point(219,197),control:point(195,205)); w1.addQuadCurve(to:point(245,194),control:point(232,194)); w1.addLine(to:point(249,230)); w1.closeSubpath(); fill(0x252d31,w1)
let w2=CGMutablePath(); w2.move(to:point(254,195)); w2.addQuadCurve(to:point(309,216),control:point(286,200)); w2.addLine(to:point(330,231)); w2.addLine(to:point(258,230)); w2.closeSubpath(); fill(0x252d31,w2)
line(65,278,86,274,0x282e32,5); line(426,270,443,274,0x282e32,5); line(191,249,316,249,0xaab7b0,3,0.85)
for x in [CGFloat(147), CGFloat(365)] {
    let wheel = CGPath(ellipseIn:CGRect(x:x-29,y:273,width:58,height:58),transform:nil)
    fill(0xbfcac5,wheel); c.setStrokeColor(color(0x20282b)); c.setLineWidth(7); c.addPath(wheel); c.strokePath()
    fill(0x293031,CGPath(ellipseIn:CGRect(x:x-12,y:290,width:24,height:24),transform:nil))
}
c.restoreGState()
let image = c.makeImage()!
let bitmap = NSBitmapImageRep(cgImage:image)
let data = bitmap.representation(using:.png,properties:[:])!
try data.write(to: URL(fileURLWithPath:CommandLine.arguments[1]))
