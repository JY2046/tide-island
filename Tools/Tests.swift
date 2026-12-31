import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct Tests {
    static func main() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let history = History(board)
        func write(_ s: String) {
            board.clearContents()
            board.setString(s,forType:.string)
            history.poll()
        }
        write("skip")
        history.setListening(true)
        history.poll()
        precondition(history.items.isEmpty)
        write("LUNA 月光海报")
        history.pin(history.items[0])
        write("星光")
        history.query = "月光 luna"
        precondition(history.results.count == 1)
        history.copy(history.results[0])
        history.poll()
        precondition(board.string(forType:.string) == "LUNA 月光海报")
        history.query = ""
        precondition(history.results.first?.pinned == true && history.items.count == 2)
        for kind in History.skipped {
            board.clearContents()
            board.setString("skip",forType:.string)
            board.setData(Data(),forType:kind)
            history.poll()
        }
        write("   ")
        write(String(repeating:"a",count:131073))
        precondition(history.items.count == 2)
        history.setListening(false)
        write("private")
        history.setListening(true)
        for i in 0...110 { write("item \(i)") }
        precondition(history.results.count == 100 && history.results.first!.pinned)
        write("item 99")
        precondition(history.items.first?.text == "item 99" && history.items.filter { $0.text == "item 99" }.count == 1)
        history.remove(history.items[0])
        precondition(history.items.count == 99)
        history.clear()
        precondition(history.results.isEmpty)
        print("PASS  clipboard opt-in, exclusions, search, copy, pin, pause, limit, remove, clear")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:tmp) }
        let source = tmp.appendingPathComponent("a.png")
        let ctx = CGContext(data:nil,width:640,height:360,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red:0,green:1,blue:0.5,alpha:1))
        ctx.fill(CGRect(x:10,y:10,width:512,height:200))
        let image = ctx.makeImage()!
        let original = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
        try original.write(to:source)
        for fmt in Format.allCases {
            let file = try Converter.convert(source,to:fmt,in:tmp)
            let data = try Data(contentsOf:file)
            if fmt == .pdf {
                let page = CGPDFDocument(file as CFURL)!.page(at:1)!
                precondition(page.getBoxRect(.mediaBox).size == CGSize(width:640,height:360))
            } else {
                let ref = CGImageSourceCreateWithURL(file as CFURL,nil)!
                let im = CGImageSourceCreateImageAtIndex(ref,0,nil)!
                precondition(CGImageSourceGetType(ref) as String? == fmt.type.identifier && im.width == 640 && im.height == 360)
            }
            let second = try Converter.convert(source,to:fmt,in:tmp)
            let unchanged = try Data(contentsOf:file)
            precondition(second != file && unchanged == data)
            print("PASS  \(fmt.rawValue) type, dimensions, decode & no overwrite")
        }
        let preserved = try Data(contentsOf:source)
        precondition(preserved == original)
        let invalid = tmp.appendingPathComponent("invalid.jpg")
        try Data("test".utf8).write(to:invalid)
        let doc = tmp.appendingPathComponent("notes.txt")
        try Data("test".utf8).write(to:doc)
        let tray = Tray(folder:tmp)
        board.clearContents()
        board.writeObjects([source,invalid,doc] as [NSURL])
        precondition(tray.accept(board) && tray.accept(board) && tray.items.count == 3)
        precondition(tray.candidates.count == 2)
        tray.convert()
        let limit = Date().addingTimeInterval(12)
        while tray.running && Date() < limit { RunLoop.current.run(until:Date().addingTimeInterval(0.04)) }
        precondition(!tray.running && tray.items.filter { $0.result != nil }.count == 1 && tray.items.filter { $0.problem != nil }.count == 1)
        tray.clear()
        precondition(tray.items.isEmpty && FileManager.default.fileExists(atPath:source.path))
        print("PASS  multi-file drop, deduplication, partial failures and preservation")
    }
}
