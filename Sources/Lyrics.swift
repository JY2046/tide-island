import AppKit
import ScreenCaptureKit
import Vision

struct Verse: Equatable {
    var title="", artist="", previous="", line="", next=""
}

// A capture begun before a transition must never overwrite the new track.
struct LyricGate {
    private(set) var generation=0
    private var previous=""
    private var until=Date.distantPast
    mutating func reset(after title:String="",now:Date=Date()) {
        generation &+= 1
        if !title.isEmpty {previous=title;until=now.addingTimeInterval(7)}
    }
    mutating func accept(_ verse:Verse,from token:Int,now:Date=Date())->Bool {
        guard token==generation else{return false}
        if verse.title==previous && now<until {return false}
        previous=""
        return true
    }
}

struct TimedText {
    var lines=[(Double,String)]()
    var duration: Double { (lines.last?.0 ?? 0)+6 }
    init(_ content:String) {
        var offset=0.0
        let pattern=try! NSRegularExpression(pattern:#"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
        for raw in content.components(separatedBy:.newlines) {
            if raw.hasPrefix("[offset:"),let value=Double(raw.dropFirst(8).dropLast()) {offset=value/1000}
            let str=raw as NSString
            let matches=pattern.matches(in:raw,range:NSRange(location:0,length:str.length))
            guard let last=matches.last else {continue}
            let lyric=str.substring(from:NSMaxRange(last.range)).trimmingCharacters(in:.whitespaces)
            for match in matches {
                guard let m=Double(str.substring(with:match.range(at:1))),let s=Double(str.substring(with:match.range(at:2)).replacingOccurrences(of:":",with:".")),s<60 else {continue}
                lines.append((m*60+s,lyric))
            }
        }
        lines=lines.map{(max(0,$0.0-offset),$0.1)}.sorted{$0.0<$1.0}
    }
    func at(_ time:Double,title:String) -> Verse {
        let i=lines.lastIndex{$0.0<=time} ?? -1
        func line(_ n:Int)->String {lines.indices.contains(n) ? lines[n].1 : ""}
        return Verse(title:title,artist:"本地 LRC",previous:line(i-1),line:line(i),next:line(i+1))
    }
}

// The only frame source is a desktop-independent window belonging to NetEase.
// Frames stay in RAM for a single recognition pass. No screen or audio stream.
enum LyricReader {
    struct Line {
        var text:String
        var x:Double
        var y:Double
        var contrast:Double
        var height:Double
    }
    static func parse(_ rows:[Line]) -> Verse? {
        let centered=rows.filter{abs($0.x-0.5)<0.085 && !$0.text.isEmpty}
        guard let header=centered.filter({$0.y>0.065 && $0.y<0.215 && $0.height>0.015}).max(by:{$0.height<$1.height}) else {return nil}
        let artist=centered.filter{$0.y>header.y+0.023 && $0.y<header.y+0.09}.min(by:{$0.y<$1.y})
        let body=centered.filter{$0.y>0.285 && $0.y<0.826}.sorted{$0.y<$1.y}
        func weight(_ row:Line)->Double {row.contrast + min(row.height,0.05)*550 - abs(row.y-0.575)*180}
        guard let idx=body.indices.filter({abs(body[$0].y-0.56)<0.16}).max(by:{weight(body[$0])<weight(body[$1])}) else {
            return Verse(title:header.text,artist:artist?.text ?? "")
        }
        let main=body[idx]
        // Avoid presenting the first dim line in a long instrumental intro
        // as the highlighted lyric.
        guard main.contrast>header.contrast*0.55 || main.y<0.64 else {
            return Verse(title:header.text,artist:artist?.text ?? "")
        }
        let prev=body.prefix(idx).last(where:{main.y-$0.y>0.045})
        let next=body.dropFirst(idx+1).first(where:{$0.y-main.y>0.045})
        return Verse(title:header.text,artist:artist?.text ?? "",previous:prev?.text ?? "",line:main.text,next:next?.text ?? "")
    }
    static func recognize(_ image:CGImage) throws -> Verse? {
        let width=image.width,height=image.height
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages=["zh-Hans","en-US","zh-Hant","ja","ko"]
        request.minimumTextHeight=0.011
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        var gray=[UInt8](repeating:0,count:width*height)
        gray.withUnsafeMutableBytes { buffer in
            let c=CGContext(data:buffer.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
            c?.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        }
        var rows=[Line]()
        for observation in request.results ?? [] {
            let box=observation.boundingBox
            guard let guess=observation.topCandidates(1).first,guess.confidence>0.20 else {continue}
            let x0=max(0,Int(box.minX*Double(width))), x1=min(width,Int(box.maxX*Double(width)))
            let y0=max(0,Int((1-box.maxY)*Double(height))), y1=min(height,Int((1-box.minY)*Double(height)))
            var hi=0,lo=255
            for y in y0..<max(y0,y1) {
                for x in stride(from:x0,to:x1,by:2) {
                    let v=Int(gray[y*width+x]); hi=max(hi,v);lo=min(lo,v)
                }
            }
            rows.append(Line(text:guess.string,x:box.midX,y:1-box.midY,contrast:Double(hi-lo),height:box.height))
        }
        return parse(rows)
    }
    // A window covered by other apps can still render. Hidden, closed or
    // minimized windows can return a frozen surface and must be left alone.
    static func canReadWindow() -> Bool {
        guard let player=Desktop.running(Desktop.music),!player.isHidden else{return false}
        guard let windows=Background.windows(Desktop.music) else{return true}
        return windows.contains { !Background.minimized($0) }
    }
    static func read() async throws -> Verse? {
        guard CGPreflightScreenCaptureAccess(),let player=Desktop.running(Desktop.music),!player.isHidden else {return nil}
        let list=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let matches=list.windows.filter{
            $0.isOnScreen && $0.owningApplication?.processID==player.processIdentifier && $0.owningApplication?.bundleIdentifier==Desktop.music && $0.windowLayer==0 &&
            $0.frame.width>=720 && $0.frame.height>=480
        }
        guard let target=matches.max(by:{$0.frame.width*$0.frame.height<$1.frame.width*$1.frame.height}) else {return nil}
        let filter=SCContentFilter(desktopIndependentWindow:target)
        let opts=SCStreamConfiguration()
        opts.showsCursor=false
        opts.capturesAudio=false
        opts.ignoreShadowsSingleWindow=true
        let size=target.frame.size
        opts.sourceRect=CGRect(x:size.width*0.1,y:0,width:size.width*0.8,height:size.height*0.865)
        opts.width=Int(min(1850,opts.sourceRect.width*2))
        opts.height=Int(Double(opts.width)*opts.sourceRect.height/opts.sourceRect.width)
        let frame=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:opts)
        let verse=try recognize(frame)
        guard !player.isTerminated,!player.isHidden,canReadWindow() else{return nil}
        return verse
    }
}
