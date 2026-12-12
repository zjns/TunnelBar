import AppKit
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = ctx
        let g = ctx.cgContext
        g.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let shape = NSBezierPath(roundedRect: NSRect(x: 88,y: 88,width: 848,height: 848), xRadius: 192,yRadius: 192)
        NSGradient(starting: NSColor(srgbRed: 0.06, green: 0.17, blue: 0.59, alpha: 1),
                   ending: NSColor(srgbRed: 0.13, green: 0.65, blue: 1, alpha: 1))!.draw(in: shape, angle: 55)
        g.translateBy(x: 512, y: 512)
        g.rotate(by: .pi / 4)
        for i in 0...1 {
            g.rotate(by: .pi)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: -15,y: -139))
            path.line(to: NSPoint(x: 190,y: -139))
            path.appendArc(withCenter: NSPoint(x: 190,y: 0), radius: 139, startAngle: -90, endAngle: 90)
            path.line(to: NSPoint(x: -15,y: 139))
            (i == 0 ? NSColor.white : NSColor(srgbRed: 0.39,green: 1,blue: 0.91,alpha: 1)).setStroke()
            path.lineCapStyle = .round
            path.lineWidth = 79
            path.stroke()
        }
        g.setLineWidth(74)
        g.setLineCap(.round)
        g.setStrokeColor(NSColor.white.cgColor)
        g.move(to: CGPoint(x: -138,y: 0))
        g.addLine(to: CGPoint(x: 138,y: 0))
        g.strokePath()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(filename))
    }
}
