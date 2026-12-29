import AppKit

/// North is up. The orange arrow always refers to the original adsbdb listing.
final class RouteCompass: NSView {
    let warning: RouteCheck.Warning
    private let teal = NSColor(srgbRed:0,green:0.40,blue:0.38,alpha:1)
    private let orange = NSColor(srgbRed:0.70,green:0.29,blue:0.06,alpha:1)
    private let ink = NSColor(srgbRed:0.08,green:0.20,blue:0.29,alpha:1)

    init(_ warning: RouteCheck.Warning, photo: NSImageView?) {
        self.warning = warning
        super.init(frame:NSRect(x:0,y:0,width:photo == nil ? 370 : 480,height:photo == nil ? 164 : 198))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(warning.summary)
        if let photo {
            photo.frame = NSRect(x:180,y:37,width:300,height:158)
            addSubview(photo)
        }
    }
    required init?(coder:NSCoder) { return nil }

    static func vector(_ degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x:sin(radians),y:cos(radians))
    }

    override func draw(_ dirtyRect: NSRect) {
        let compact = subviews.isEmpty
        let cx: CGFloat = 83, cy: CGFloat = compact ? 82 : 116
        let centre = CGPoint(x:cx,y:cy)
        func point(_ angle: Double, _ r: CGFloat) -> CGPoint {
            let v = Self.vector(angle)
            return CGPoint(x:cx+r*v.x,y:cy+r*v.y)
        }
        func label(_ text:String, _ pos:CGPoint, _ color:NSColor, _ size:CGFloat) {
            let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:color]
            let s = text.size(withAttributes:attrs)
            text.draw(at:CGPoint(x:pos.x-s.width/2,y:pos.y-s.height/2),withAttributes:attrs)
        }
        NSColor.white.setFill()
        NSBezierPath(roundedRect:NSRect(x:0,y:0,width:compact ? bounds.width : 166,height:bounds.height),xRadius:9,yRadius:9).fill()
        if !compact { NSBezierPath(roundedRect:NSRect(x:0,y:0,width:bounds.width,height:32),xRadius:8,yRadius:8).fill() }
        let ring = NSBezierPath(ovalIn:NSRect(x:cx-61,y:cy-61,width:122,height:122))
        teal.withAlphaComponent(0.04).setFill(); ring.fill()
        ink.withAlphaComponent(0.35).setStroke(); ring.stroke()
        for a in stride(from:0.0,to:360,by:30) {
            NSBezierPath.strokeLine(from:point(a,56),to:point(a,61))
        }
        for (i,name) in ["N","E","S","W"].enumerated() {
            label(name,point(Double(i)*90,72),ink,11)
        }
        func arrow(_ angle:Double, _ color:NSColor, dashed:Bool) {
            let shaft = NSBezierPath()
            shaft.move(to:centre); shaft.line(to:point(angle,48)); shaft.lineWidth = 3
            if dashed { shaft.setLineDash([6,3],count:2,phase:0) }
            color.setStroke(); shaft.stroke()
            let tip = NSBezierPath()
            tip.move(to:point(angle,58)); tip.line(to:point(angle-7,46))
            tip.line(to:point(angle+7,46)); tip.close()
            color.setFill(); tip.fill()
        }
        arrow(warning.bearing,orange,dashed:true)
        arrow(warning.track,teal,dashed:false)
        ink.setFill(); NSBezierPath(ovalIn:NSRect(x:cx-4,y:cy-4,width:8,height:8)).fill()
        let labels = [("Track " + warning.trackText,teal),("To " + warning.airport + " " + warning.bearingText,orange),("Difference " + warning.deltaText,ink)]
        for (i,pair) in labels.enumerated() {
            let pos = compact ? CGPoint(x:262,y:112-i*30) : CGPoint(x:80+i*160,y:16)
            label(pair.0,pos,pair.1,13)
        }
    }
}
