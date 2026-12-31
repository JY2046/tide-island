import SwiftUI

enum Module: String, CaseIterable {
    case music = "歌词", agents = "Codex", grok = "Grok Bot", quick = "菜单", clipboard = "剪贴板", files = "文件中转"
    var glyph:String {
        switch self {
        case .music:return "music.note"
        case .agents:return "terminal"
        case .grok:return "bubble.left.and.bubble.right"
        case .quick:return "square.grid.2x2"
        case .clipboard:return "doc.on.clipboard"
        case .files:return "tray.full"
        }
    }
    var compact:Bool {self == .clipboard || self == .files}
}
struct Metrics {
    var cutout: CGFloat = 156
    var top: CGFloat = 28
    var attached: Bool = true
    var folded: CGSize { CGSize(width: cutout + (attached ? 76 : 94), height: max(34,top + 6)) }
    var open: CGSize { CGSize(width:600, height: 406 + max(0,top-28)) }
    var header: CGFloat { max(36,top + 8) }
    init() {}
    init(_ screen: NSScreen) {
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            top = screen.safeAreaInsets.top
            cutout = r.minX-l.maxX
        } else { attached = false; top = 0; cutout = 30 }
    }
}
final class Island: ObservableObject {
    let hub=Hub()
    var foldedSize:CGSize {
        var size=metrics.folded
        if hub.showsLyric {
            size.height += 23
            size.width=max(232,size.width)
        }
        return size
    }
    let history: History
    let tray: Tray
    @Published var active = Module.agents
    @Published var expanded = false
    @Published var pinned = false
    @Published var target = false
    @Published var metrics = Metrics()
    @Published var focus = 0
    var resize: (Bool) -> Void = { _ in }
    var choose: () -> Void = {}
    var shortcut = true
    init(_ board: NSPasteboard, folder: URL) {
        history = History(board)
        tray = Tray(folder:folder)
    }
    func open(_ page: Module? = nil) {
        if let page, page != active {
            hub.select(nil,grok:page == .grok)
            active = page
        }
        if active == .grok {hub.refreshBot()}
        expanded = true
        resize(true)
        if active == .clipboard { focus += 1 }
    }
    func close() {
        expanded = false
        target = false
        history.query = ""
        resize(false)
    }
    func toggle() { expanded ? close() : open() }
    func drop(_ board: NSPasteboard) -> Bool {
        target = false
        guard tray.accept(board) else { return false }
        open(.files)
        return true
    }
}

let sea = Color(red:0.38, green:0.95, blue:0.82)
let dim = Color(white:0.64)
let wash = Color.white.opacity(0.075)
let cobalt = Color(red:0.46, green:0.73, blue:1)
let violet = Color(red:0.75, green:0.64, blue:1)
let soft = Animation.spring(response:0.32,dampingFraction:0.86)

struct Rim: Shape {
    var attached: Bool
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, b = min(radius,h/2), top: CGFloat = 9
        if !attached { return Path(roundedRect:rect, cornerRadius:b) }
        var p = Path()
        p.move(to:.zero)
        p.addQuadCurve(to:CGPoint(x:top,y:top),control:CGPoint(x:top,y:0))
        p.addLine(to:CGPoint(x:top,y:h-b))
        p.addQuadCurve(to:CGPoint(x:top+b,y:h),control:CGPoint(x:top,y:h))
        p.addLine(to:CGPoint(x:w-top-b,y:h))
        p.addQuadCurve(to:CGPoint(x:w-top,y:h-b),control:CGPoint(x:w-top,y:h))
        p.addLine(to:CGPoint(x:w-top,y:top))
        p.addQuadCurve(to:CGPoint(x:w,y:0),control:CGPoint(x:w-top,y:0))
        p.closeSubpath()
        return p
    }
}

struct Wave: View {
    var body: some View {
        HStack(spacing:2.3) {
            ForEach(0..<5) { i in
                Capsule().fill([cobalt,cobalt,sea,sea,sea][i])
                    .frame(width:3.3,height:[8,15,10,18,9][i])
            }
        }
    }
}
struct ToolButton: View {
    let symbol: String
    let label: String
    var tint: Color = dim
    let action: () -> Void
    @State private var over = false
    init(_ icon: String, _ hint: String, _ color: Color = dim, action: @escaping () -> Void) {
        symbol = icon; label = hint; tint = color; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:13,weight:.medium))
                .foregroundStyle(over ? .white : tint).frame(width:27,height:27)
                .background(over ? wash : .clear,in:Circle()).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(label).accessibilityLabel(label)
    }
}
struct Shell: View {
    @ObservedObject var island: Island
    @ObservedObject var tray: Tray
    @ObservedObject var hub: Hub
    @ObservedObject var history: History
    @State private var over = false
    init(_ island: Island) {
        self.island = island; hub = island.hub; tray = island.tray; history = island.history
    }
    var body: some View {
        let m = island.metrics
        let size = island.expanded ? m.open : island.foldedSize
        let rim = Rim(attached:m.attached,radius:island.expanded ? 30 : 17)
        ZStack(alignment:.top) {
            rim.fill(Color.black)
            if island.expanded {
                VStack(spacing:0) {
                    HStack(spacing:6) {
                        Wave()
                        Text("TIDE").font(.system(size:11,weight:.heavy)).tracking(2.4)
                        Spacer()
                        if island.active == .clipboard && (history.listening || !history.items.isEmpty) {
                            ToolButton(history.listening ? "pause.fill" : "play.fill","暂停或恢复记录") { history.setListening(!history.listening) }
                        }
                        if island.active == .files { ToolButton("plus","添加文件",sea,action:island.choose).disabled(tray.running) }
                        ToolButton(island.pinned ? "pin.fill" : "pin", "保持展开", island.pinned ? sea : dim) { island.pinned.toggle() }
                        ToolButton("chevron.up", "收起  Esc") { island.close() }
                    }.frame(height:m.header)
                    HStack(spacing:3) {
                        ForEach(Module.allCases,id:\.self) { page in
                            let selected = island.active == page
                            Button { island.open(page) } label: {
                                HStack(spacing:5) {
                                    Image(systemName:page.glyph)
                                    if !page.compact {Text(page.rawValue).lineLimit(1)}
                                    if (page == .agents && hub.tasks.contains(where:{$0.active})) || (page == .grok && hub.bots.contains(where:{$0.attention || $0.active})) || (page == .files && !tray.items.isEmpty) {
                                        Circle().fill(page == .grok ? Color.orange : sea).frame(width:5,height:5)
                                    }
                                }.font(.system(size:13,weight:.semibold)).padding(.horizontal,10).frame(height:33)
                                    .background(selected ? sea.opacity(0.14) : .clear,in:Capsule())
                                    .foregroundStyle(selected ? sea : dim).contentShape(Capsule())
                            }.help(page.rawValue).accessibilityLabel(page.rawValue)
                        }
                        Spacer(minLength:1)
                        Menu {
                            if island.active == .clipboard {
                                Button("清空全部记录（含置顶）",role:.destructive) { history.clear() }.disabled(history.items.isEmpty)
                            } else if island.active == .files {
                                Button("清空中转区，保留磁盘文件") { tray.clear() }.disabled(tray.running)
                            }
                            Button("剪贴板") {island.open(.clipboard)}
                            Button("文件中转") {island.open(.files)}
                            Button("权限与连接") {hub.setup()}
                            Divider()
                            Button("退出潮汐岛") { NSApp.terminate(nil) }
                        } label: { Image(systemName:"ellipsis.circle").font(.system(size:16)).foregroundStyle(dim).frame(width:26,height:26) }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    }.frame(height:48)
                    switch island.active {
                    case .clipboard:ClipboardView(history:history,island:island)
                    case .files:FilesView(tray:tray,island:island)
                    case .music:PlayerView(hub:hub)
                    case .agents:WorkList(hub:hub,grok:false)
                    case .grok:WorkList(hub:hub,grok:true)
                    case .quick:QuickView(hub:hub)
                    }
                }.padding(.horizontal,31).padding(.bottom,12)
                    .background(LinearGradient(colors:[.black,Color(white:0.047),Color(white:0.052)],startPoint:.top,endPoint:.bottom).clipShape(rim))
                    .transition(.opacity.combined(with:.scale(scale:0.88,anchor:.top)))
            } else {
                VStack(spacing:0) {
                    HStack(spacing:0) {
                        Wave().scaleEffect(over ? 0.91 : 0.72)
                        Spacer()
                        if tray.running {ProgressView().controlSize(.small)}
                        else if hub.count>0 {
                            Text(String(min(99,hub.count))).font(.system(size:12,weight:.bold,design:.rounded)).foregroundStyle(hub.bots.contains(where:{$0.attention}) ? .orange : sea).frame(width:21)
                        } else {
                            Image(systemName:tray.items.isEmpty ? "chevron.down" : "tray.full.fill").foregroundStyle(sea).frame(width:21)
                        }
                    }.padding(.horizontal,m.attached ? 13 : 14).frame(height:m.folded.height)
                    if hub.showsLyric {
                        Text(hub.verse.line).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.76)
                            .foregroundStyle(sea).padding(.horizontal,17).frame(height:19).padding(.bottom,4)
                    }
                }.contentShape(Rectangle()).onTapGesture { island.open(hub.showsLyric ? .music : (hub.runningBots>0 ? .grok : nil)) }.onHover { over = $0 }
                    .help("点击展开 · 数字为进行中任务和有动态的 Bot · 可拖入文件").accessibilityLabel("展开潮汐岛")
            }
            if island.target {
                rim.fill(.black.opacity(island.expanded ? 0.94 : 0.3)).overlay(rim.stroke(sea,lineWidth:3))
                if island.expanded {
                    VStack(spacing:12) {
                        Image(systemName:"tray.and.arrow.down.fill").font(.system(size:38))
                        Text("松开即可加入中转区").font(.headline)
                    }.foregroundStyle(sea).frame(width:size.width,height:size.height)
                }
            }
        }.frame(width:size.width,height:size.height).clipShape(rim)
            .font(.system(size:13)).buttonStyle(.plain).foregroundStyle(.white).tint(sea)
            .environment(\.colorScheme,.dark).animation(soft,value:island.expanded)
    }
}

struct ClipboardView: View {
    @ObservedObject var history: History
    @ObservedObject var island: Island
    @FocusState private var focused: Bool
    var body: some View {
        let matches = history.results
        VStack(spacing:0) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundStyle(focused ? sea : dim)
                TextField("搜索文本、链接或色值",text:$history.query).textFieldStyle(.plain)
                    .font(.system(size:14)).focused($focused)
                    .onSubmit { if let first = matches.first { history.copy(first) } }
                if !history.query.isEmpty {
                    Text("\(matches.count) 条").foregroundStyle(dim)
                    ToolButton("xmark.circle.fill","清除搜索") { history.query = ""; focused = true }
                } else if island.shortcut { Text("⌃ ⌥ 空格").font(.system(size:11)).foregroundStyle(dim) }
            }.padding(.horizontal,13).frame(height:39)
                .background(wash,in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(focused ? sea.opacity(0.46) : wash))
                .padding(.vertical,6)
            if matches.isEmpty {
                VStack(spacing:12) {
                    Image(systemName:history.query.isEmpty ? "doc.on.clipboard" : "text.magnifyingglass")
                        .font(.system(size:30,weight:.light)).foregroundStyle(sea)
                    Text(!history.query.isEmpty ? "没有匹配的记录" : history.listening ? "复制一段文字试试" : "开启剪贴板历史").font(.headline)
                    Text(!history.query.isEmpty ? "试试更短的关键词" : "仅记录开启后复制的文本，最多 100 条，退出即清空。").foregroundStyle(dim)
                    if !history.listening && history.query.isEmpty {
                        Button { history.setListening(true); focused = true } label: {
                            Text("开始记录").fontWeight(.semibold).padding(.horizontal,19).frame(height:32)
                                .foregroundStyle(.black).background(sea,in:Capsule())
                        }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(matches) { item in
                                ClipRow(clip:item,history:history).id(item.id)
                            }
                        }
                    }.onChange(of:matches.first?.id) { _,id in if let id { proxy.scrollTo(id,anchor:.top) } }
                }
            }
            HStack(spacing:7) {
                Circle().fill(history.listening ? sea : .orange).frame(width:6,height:6)
                Text(history.notice.isEmpty ? (history.listening ? "仅本次运行 · 本地记录" : "未在记录") : history.notice)
                Spacer()
                if !matches.isEmpty {
                    if history.copied != nil { Label("已复制到剪贴板",systemImage:"checkmark").foregroundStyle(sea) }
                    else { Text("点击复制   ·   ↩ 复制首条") }
                }
            }.foregroundStyle(dim).font(.system(size:12)).padding(.horizontal,4).frame(height:34)
        }.onAppear { DispatchQueue.main.async { focused = true } }.onChange(of:island.focus) { focused = true }
    }
}

struct ClipRow: View {
    let clip: Clip
    @ObservedObject var history: History
    @State private var hover = false
    var body: some View {
        let color = clip.kind == .link ? cobalt : clip.kind == .color ? violet : sea
        let copied = history.copied == clip.id
        HStack(spacing:6) {
            Button { history.copy(clip) } label: {
                HStack(spacing:12) {
                    Image(systemName:clip.kind == .link ? "link" : clip.kind == .color ? "paintpalette.fill" : "text.alignleft")
                        .font(.system(size:14,weight:.medium)).foregroundStyle(color)
                        .frame(width:32,height:32).background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:10))
                    Text(clip.text).font(.system(size:14)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength:4)
                    Text(clip.date,style:.time).font(.system(size:11,design:.rounded)).foregroundStyle(dim)
                }.frame(height:52).contentShape(Rectangle())
            }.help(String(clip.text.prefix(400)))
            ToolButton(clip.pinned ? "pin.fill" : "pin",clip.pinned ? "取消置顶" : "置顶",clip.pinned ? sea : dim) { history.pin(clip) }
            ToolButton(copied ? "checkmark" : "doc.on.doc","复制",copied ? sea : dim) { history.copy(clip) }
        }.padding(.horizontal,9)
            .background(copied ? sea.opacity(0.14) : .white.opacity(hover ? 0.11 : 0.05),in:RoundedRectangle(cornerRadius:12))
            .onHover { hover = $0 }
            .contextMenu {
                Button("复制") { history.copy(clip) }
                Button(clip.pinned ? "取消置顶" : "置顶") { history.pin(clip) }
                Divider()
                Button("删除记录",role:.destructive) { history.remove(clip) }
            }
    }
}
