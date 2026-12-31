import AppKit
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
for pt in [16,32,128,256,512] {
    for scale in 1...2 {
        let px = pt*scale
        let bmp = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bmp)!
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let r = NSRect(x:80,y:80,width:864,height:864)
        let outline = NSBezierPath(roundedRect:r,xRadius:197,yRadius:197)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-18),blur:35,color:NSColor.black.withAlphaComponent(0.35).cgColor)
        NSColor.black.setFill(); outline.fill()
        ctx.restoreGState()
        NSGradient(colors:[NSColor(srgbRed:0.015,green:0.034,blue:0.068,alpha:1),NSColor(srgbRed:0.085,green:0.14,blue:0.21,alpha:1)])!.draw(in:outline,angle:80)
        NSColor.white.withAlphaComponent(0.16).setStroke()
        outline.lineWidth = 6; outline.stroke()
        for (i,h) in [158,331,226,416,180].enumerated() {
            let rect = NSRect(x:222+i*124,y:512-h/2,width:84,height:h)
            let bar = NSBezierPath(roundedRect:rect,xRadius:42,yRadius:42)
            let c = NSColor(srgbRed:0.25,green:0.64,blue:1,alpha:1).blended(withFraction:CGFloat(i)/4,of:NSColor(srgbRed:0.31,green:1,blue:0.76,alpha:1))!
            ctx.setShadow(offset:.zero,blur:50,color:c.withAlphaComponent(0.22).cgColor)
            c.setFill(); bar.fill()
        }
        let name = "icon_\(pt)x\(pt)" + (scale == 1 ? "" : "@2x") + ".png"
        try bmp.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
        NSGraphicsContext.current = nil
    }
}
