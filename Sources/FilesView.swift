import SwiftUI

struct FilesView: View {
    @ObservedObject var tray: Tray
    @ObservedObject var island: Island
    var body: some View {
        VStack(spacing:0) {
            if tray.items.isEmpty {
                Button(action:island.choose) {
                    VStack(spacing:11) {
                        Image(systemName:"tray.and.arrow.down").font(.system(size:37,weight:.light)).foregroundStyle(sea)
                        Text("拖入文件，或点击选择").font(.system(size:16,weight:.semibold))
                        Text("任意文件可中转 · 静态图片可批量转换").foregroundStyle(dim)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                        .background(sea.opacity(0.038),in:RoundedRectangle(cornerRadius:18))
                        .overlay(RoundedRectangle(cornerRadius:18).stroke(sea.opacity(0.38),style:StrokeStyle(lineWidth:1.2,dash:[5,4])))
                }.padding(.vertical,6)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:5) {
                            ForEach(tray.items) { item in
                                FileRow(item:item,tray:tray).id(item.id)
                            }
                        }
                    }.padding(.vertical,5).onChange(of:tray.items.first?.id) { _, id in
                        if let id { proxy.scrollTo(id,anchor:.top) }
                    }
                }
            }
            HStack(spacing:5) {
                Text("转为").foregroundStyle(dim).padding(.trailing,3)
                ForEach(Format.allCases) { fmt in
                    Button { tray.format = fmt } label: {
                        Text(fmt.rawValue).font(.system(size:12,weight:.semibold,design:.rounded))
                            .frame(width:53,height:30)
                            .foregroundStyle(fmt == tray.format ? sea : .white)
                            .background(fmt == tray.format ? sea.opacity(0.15) : wash,in:RoundedRectangle(cornerRadius:9))
                            .overlay(RoundedRectangle(cornerRadius:9).stroke(fmt == tray.format ? sea.opacity(0.54) : .clear))
                    }.disabled(tray.running)
                }
                Spacer()
                Button { tray.convert() } label: {
                    HStack(spacing:6) {
                        Image(systemName:"arrow.triangle.2.circlepath")
                        Text(tray.running ? "\(tray.progress) / \(tray.candidates.count)" : tray.candidates.isEmpty ? "转换图片" : "转换 \(tray.candidates.count) 张")
                    }.font(.system(size:13,weight:.bold)).frame(width:126,height:35)
                        .foregroundStyle(.black).background(sea,in:Capsule())
                }.disabled(tray.running || tray.candidates.isEmpty).opacity(tray.candidates.isEmpty ? 0.42 : 1)
            }.frame(height:52)
            HStack {
                if !tray.message.isEmpty {
                    Text(tray.message).foregroundStyle(sea)
                } else { Text("拖出文件即可使用 · 原件保留") }
                Spacer()
                Button {
                    let folder = tray.folder
                    NSWorkspace.shared.open(FileManager.default.fileExists(atPath:folder.path) ? folder : folder.deletingLastPathComponent())
                } label: { Label("下载 / Tide", systemImage:"folder") }.help("在访达中打开输出目录")
            }.foregroundStyle(dim).font(.system(size:12)).padding(.horizontal,4).frame(height:28)
        }
    }
}

struct FileRow: View {
    let item: TrayItem
    @ObservedObject var tray: Tray
    var body: some View {
        HStack(spacing:6) {
            HStack(spacing:12) {
                if let pic = item.preview {
                    Image(nsImage:pic).resizable().scaledToFill().frame(width:52,height:43).clipShape(RoundedRectangle(cornerRadius:8))
                } else {
                    Image(nsImage:NSWorkspace.shared.icon(forFile:item.url.path)).resizable().scaledToFit().frame(width:52,height:43)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(item.shown.lastPathComponent).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    if let problem = item.problem {
                        Text(problem).foregroundStyle(.orange).lineLimit(1).help(problem)
                    } else {
                        HStack(spacing:7) {
                            if item.result != nil {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(sea)
                                Text("\(item.url.pathExtension.uppercased()) → \(item.shown.pathExtension.uppercased())").foregroundStyle(sea)
                            } else { Text(item.convertible ? item.url.pathExtension.uppercased() : "仅中转") }
                            Text(item.size(item.shown))
                        }.foregroundStyle(dim)
                    }
                }.font(.system(size:12,design:.rounded))
                Spacer()
                Image(systemName:"circle.grid.2x2.fill").foregroundStyle(dim.opacity(0.6))
            }.frame(height:64).contentShape(Rectangle())
                .overlay(OutgoingFile(file:item.shown))
            ToolButton("folder","在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.shown]) }
            ToolButton("xmark","移出中转区") { tray.remove(item) }.disabled(tray.running)
        }.padding(.horizontal,10).background(.white.opacity(0.058),in:RoundedRectangle(cornerRadius:14))
            .contextMenu {
                Button("在访达中显示原件") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Button("移出中转区") { tray.remove(item) }.disabled(tray.running)
            }
    }
}

// Advertise copy only, even if Finder would normally move a file on the same volume.
struct OutgoingFile: NSViewRepresentable {
    let file: URL
    func makeNSView(context: Context) -> FileHandleView { FileHandleView() }
    func updateNSView(_ view: FileHandleView, context: Context) {
        view.file = file
        view.toolTip = "拖出副本 · " + file.lastPathComponent
    }
    final class FileHandleView: NSView, NSDraggingSource {
        var file: URL?
        var start: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
        override func mouseUp(with event: NSEvent) { start = nil }
        override func mouseDragged(with event: NSEvent) {
            guard let p = start, let url = file,
                  hypot(event.locationInWindow.x-p.x,event.locationInWindow.y-p.y) > 3 else { return }
            start = nil
            let item = NSDraggingItem(pasteboardWriter:url as NSURL)
            let point = convert(event.locationInWindow,from:nil)
            let icon = NSWorkspace.shared.icon(forFile:url.path)
            item.setDraggingFrame(NSRect(x:point.x-24,y:point.y-24,width:48,height:48),contents:icon)
            beginDraggingSession(with:[item],event:event,source:self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    }
}
