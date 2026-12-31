import SwiftUI

// The demo is compiled into a separate tool only. All events are window-local.
final class LocalDrop: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = NSPoint.zero
    var draggedImageLocation = NSPoint.zero
    var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any? { nil }
    var draggingSequenceNumber = 1
    func slideDraggedImage(to screenPoint:NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    var draggingFormation: NSDraggingFormation = .stack
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 3
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey : Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight = .none
    func resetSpringLoading() {}
    deinit { draggingPasteboard.releaseGlobally() }
}

func art(_ palette: [Int], _ variant: Int = 0) -> NSImage {
    let w = 1920, h = 1080
    let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    func col(_ i:Int) -> CGColor {
        let v = palette[i % palette.count]
        return CGColor(red:CGFloat(v>>16)/255,green:CGFloat((v>>8)&255)/255,blue:CGFloat(v&255)/255,alpha:1)
    }
    func gradient(_ stops:[Int],_ a:CGPoint,_ b:CGPoint) {
        let g = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:stops.map(col) as CFArray,locations:nil)!
        ctx.drawLinearGradient(g,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    ctx.scaleBy(x:2,y:2)
    gradient([0,1,2,3],CGPoint(x:250,y:40),CGPoint(x:710,y:640))
    if variant != 0 {
        ctx.setFillColor(CGColor(gray:1,alpha:0.87))
        ctx.fillEllipse(in:CGRect(x:330+variant*40,y:287,width:145,height:145))
    }
    for j in 0..<6 {
        let k = CGFloat(j), base = 250 - 38*k
        ctx.saveGState()
        let path = CGMutablePath()
        path.move(to:CGPoint(x:-10,y:base+100))
        path.addCurve(to:CGPoint(x:540,y:base-42),control1:CGPoint(x:230,y:base-100+45*k),control2:CGPoint(x:310,y:base-80-28*k))
        path.addCurve(to:CGPoint(x:970,y:base+190-28*k),control1:CGPoint(x:780,y:base+6+20*k),control2:CGPoint(x:700+30*k,y:base+274-21*k))
        path.addLine(to:CGPoint(x:970,y:-50))
        path.addLine(to:CGPoint(x:-10,y:-50))
        path.closeSubpath()
        ctx.addPath(path); ctx.clip()
        gradient([j%2+3,2,1,0],CGPoint(x:70,y:base+80),CGPoint(x:750,y:base-60))
        ctx.setStrokeColor(CGColor(gray:1,alpha:0.34));ctx.setLineWidth(1.2)
        ctx.addPath(path);ctx.strokePath()
        ctx.restoreGState()
    }
    return NSImage(cgImage:ctx.makeImage()!,size:CGSize(width:960,height:540))
}

final class Demo {
    let board = NSPasteboard.withUniqueName()
    let drag = LocalDrop()
    var card: NSView?
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var files = [URL]()
    func fixtures(_ view: NSView) throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let colors = [[0x152552,0x4057aa,0xa697f4,0xf6c7ae,0x6eaaf3],[0x551339,0xbb3858,0xf59146,0xffe4ad,0xff7850],[0x06253f,0x105e73,0x36c1aa,0xb2f3c6,0x1496ae]]
        let group = NSView(frame:NSRect(x:365,y:105,width:230,height:150))
        for (i,name) in ["暮蓝","落日","青屿"].enumerated() {
            let pic = art(colors[i],i+1)
            let url = root.appendingPathComponent(name+".png")
            try NSBitmapImageRep(cgImage:pic.cgImage(forProposedRect:nil,context:nil,hints:nil)!).representation(using:.png,properties:[:])!.write(to:url)
            files.append(url)
            let tile = NSImageView(frame:NSRect(x:31+20*i,y:40+6*(i%2),width:125,height:74))
            tile.wantsLayer = true; tile.image = pic; tile.imageScaling = .scaleAxesIndependently
            tile.layer?.cornerRadius = 7; tile.layer?.masksToBounds = true
            tile.layer?.borderColor = NSColor.white.cgColor;tile.layer?.borderWidth = 2.5
            tile.frameCenterRotation = CGFloat(12-12*i)
            group.addSubview(tile)
        }
        let title = NSTextField(labelWithString:"3 张 PNG 图片")
        title.alignment = .center; title.font = .systemFont(ofSize:14,weight:.semibold)
        title.textColor = .white
        title.frame = NSRect(x:45,y:4,width:140,height:24)
        group.addSubview(title)
        group.wantsLayer = true
        group.layer?.shadowRadius = 12;group.layer?.shadowOpacity = 0.45
        view.addSubview(group); card = group
        drag.draggingPasteboard.writeObjects(files as [NSURL])
    }
    func cleanup() {
        board.releaseGlobally()
        if !files.isEmpty { try? FileManager.default.removeItem(at:root) }
    }
}
let demo = Demo()
func reply(_ json:[String:Any]) {
    let data = try! JSONSerialization.data(withJSONObject:json)
    FileHandle.standardOutput.write(data + Data([10]))
}
extension AppController {
    func testPanel() {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [self] in
            print("Folded",panel.frame,host.frame,island.shortcut,host.registeredDraggedTypes)
            precondition(panel.frame.size == island.metrics.folded && host.registeredDraggedTypes.contains(.fileURL))
            click(x:24,y:15)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { [self] in
                print("Open",panel.frame,host.frame,panel.isKeyWindow, panel.firstResponder is NSTextView)
                precondition(panel.frame.size == island.metrics.open && panel.isKeyWindow)
                island.close()
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [self] in
                    precondition(panel.frame.size == island.metrics.folded)
                    print("PASS panel geometry & key window")
                    NSApp.terminate(nil)
                }
            }
        }
    }
    func click(x:CGFloat,y:CGFloat) {
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let event = NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:panel.frame.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            NSApp.postEvent(event,atStart:false)
        }
    }
    func startDemo() {
        let files = CommandLine.arguments.contains("files")
        island = Island(demo.board,folder:demo.root.appendingPathComponent("Tide"))
        panel = IslandPanel(contentRect:NSRect(x:0,y:0,width:960,height:540),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title = "Tide • Local Preview"
        panel.hidesOnDeactivate = false
        panel.center()
        let backdrop = NSImageView(frame:NSRect(x:0,y:0,width:960,height:540))
        backdrop.image = art([0x091739,0x153f73,0x337691,0x8edcca,0x4f96bc])
        panel.contentView = backdrop
        let mode=CommandLine.arguments.last!
        let hub=island.hub
        hub.demo=true
        hub.access=true
        hub.musicOpen=true
        hub.playing=false
        hub.taskOK=true
        hub.status="已登录"
        hub.meter=Meter(battery:"82%",power:"电池供电",down:"3.2 MB/s",up:"96 KB/s")
        if ["music","agents","grok","quick"].contains(mode) {
            hub.tasks=[WorkItem(id:"atlas",name:"星图 · 检查夜间模式布局",state:"进行中",active:true),
                       WorkItem(id:"garden",name:"花园手记 · 整理图标",state:"已完成"),
                       WorkItem(id:"sea",name:"海风电台 · 构建播放器",state:"已完成")]
            hub.bots=[WorkItem(id:"wind",name:"风铃",state:"未读动态",attention:true),
                      WorkItem(id:"shell",name:"贝壳",state:"思考中",active:true),
                      WorkItem(id:"dawn",name:"晨间灵感",state:"主 Bot")]
            island.active = mode=="music" ? .music : mode=="quick" ? .quick : mode=="grok" ? .grok : .agents
            if mode=="music" {
                let lyrics=TimedText("[00:00.00]风把星光吹向海面\n[00:02.80]月亮捡起一片蓝\n[00:05.90]小船从云朵里出发\n[00:08.30]浪花捎来你的晚安\n[00:11.30]海风把梦送回沙滩\n[00:14.80]等一颗星星靠岸")
                hub.sync=true
                hub.playing=true
                var t=0.0
                func advance() {
                    let v=lyrics.at(t,title:"星星靠岸")
                    hub.verse=Verse(title:v.title,artist:"潮汐乐队 · 演示曲",previous:v.previous,line:v.line,next:v.next)
                }
                advance()
                _=Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){ _ in
                    if hub.playing==true {t=(t+0.1).truncatingRemainder(dividingBy:16);advance()}
                }
            }
            if mode=="quick" {
                _=Timer.scheduledTimer(withTimeInterval:1.3,repeats:true){ _ in
                    hub.meter.down=Meter.rate(Double.random(in:1...6)*1048576)
                    hub.meter.up=Meter.rate(Double.random(in:50...250)*1024)
                }
            }
        } else if files {
            try! demo.fixtures(backdrop)
            demo.drag.draggingDestinationWindow = panel
        } else {
            island.active = .clipboard
            island.history.setListening(true)
            for s in ["Luna 夏季展览  ·  视觉手册与印刷清单", "https://studio.example/luna/poster", "#62F2D1", "Luna 海报定稿，周五下午三点送印", "潮汐工作室  ·  本周灵感收藏"] {
                demo.board.clearContents();demo.board.setString(s,forType:.string);island.history.poll()
            }
        }
        installHost()
        host.frame = NSRect(x:180,y:134,width:600,height:406)
        backdrop.addSubview(host)
        panel.makeKeyAndOrderFront(nil)
        if CommandLine.arguments.contains("floating") {
            island.metrics.attached = false
            island.metrics.cutout = 30
            host.frame.origin.y -= 22
        }
        reply(["window_id":panel.windowNumber])
        DispatchQueue.global().async {
            while let line = readLine() {
                let words = line.split(separator:" ").map(String.init)
                DispatchQueue.main.async { [self] in
                    let args = words.dropFirst().compactMap { Double($0) }
                    let h = island.history, t = island.tray
                    switch words.first {
                    case "tap": click(x:args[0],y:args[1])
                    case "type":
                        guard let field = panel.firstResponder as? NSTextView else { reply(["error":"search not focused"]); return }
                        field.insertText(words[1],replacementRange:field.selectedRange())
                    case "move":
                        demo.card?.setFrameOrigin(NSPoint(x:args[0]-115,y:540-args[1]-75))
                        demo.drag.draggingLocation = NSPoint(x:args[0],y:540-args[1])
                        if args[1] < 34 {
                            if !island.target { _ = host.draggingEntered(demo.drag) }
                            demo.card?.alphaValue = 0.48
                        }
                    case "drop":
                        guard host.prepareForDragOperation(demo.drag), host.performDragOperation(demo.drag) else { reply(["error":"drop rejected"]);return }
                        demo.card?.removeFromSuperview()
                        host.draggingEnded(demo.drag)
                    case "snap":
                        let r = backdrop.bounds
                        if let bmp = backdrop.bitmapImageRepForCachingDisplay(in:r) {
                            backdrop.cacheDisplay(in:r,to:bmp)
                            try! bmp.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:words[1]))
                        }
                    default: break
                    }
                    reply(["selected":hub.selected?.id ?? "", "notice":hub.notice,"draft":hub.draft,"play":hub.playing ?? false,"expanded":island.expanded,"tab":island.active.rawValue,"focus":panel.firstResponder is NSTextView,"query":h.query,"n":h.results.count,"pins":h.items.filter(\.pinned).count,"copied":h.copied != nil && h.results.first?.text == demo.board.string(forType:.string),"files":t.items.count,"format":t.format.rawValue,"done":t.items.compactMap(\.result).filter { NSImage(contentsOf:$0) != nil }.count,"message":t.message])
                }
            }
            DispatchQueue.main.async { demo.cleanup(); NSApp.terminate(nil) }
        }
    }
}
