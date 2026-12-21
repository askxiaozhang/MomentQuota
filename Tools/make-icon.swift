import AppKit
let dir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
let sizes = [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)]
for (base, scale) in sizes {
 let n = base * scale
 let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:n, pixelsHigh:n,
     bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
     colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
 NSGraphicsContext.saveGraphicsState()
 NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
 let context = NSGraphicsContext.current!.cgContext
 context.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
 let rect = NSRect(x:32,y:32,width:960,height:960)
 NSColor(calibratedRed:0.07,green:0.11,blue:0.09,alpha:1).setFill()
 NSBezierPath(roundedRect:rect,xRadius:220,yRadius:220).fill()
 let circle = NSBezierPath(ovalIn:NSRect(x:220,y:205,width:584,height:584))
 NSColor(calibratedRed:0.65,green:0.94,blue:0.76,alpha:1).setStroke()
 circle.lineWidth=37;circle.stroke()
 let clock = NSBezierPath();clock.move(to:NSPoint(x:512,y:680));clock.line(to:NSPoint(x:512,y:497));clock.line(to:NSPoint(x:640,y:419));clock.lineWidth=42;clock.lineCapStyle = .round;clock.lineJoinStyle = .round;clock.stroke()
 let cap = NSBezierPath(roundedRect:NSRect(x:444,y:838,width:136,height:39),xRadius:19,yRadius:19)
 NSColor(calibratedRed:0.65,green:0.94,blue:0.76,alpha:1).setFill();cap.fill()
 NSGraphicsContext.restoreGraphicsState()
 let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
 try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir).appendingPathComponent(name))
}
