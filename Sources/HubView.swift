import SwiftUI

struct Pill:View {
    var label:String
    var icon:String
    var color:Color=sea
    var action:()->Void
    var body:some View {
        Button(action:action) {
            Label(label,systemImage:icon).font(.system(size:12,weight:.medium))
                .padding(.horizontal,12).frame(height:30).background(color.opacity(0.12),in:Capsule()).foregroundStyle(color)
        }
    }
}

struct PlayerView:View {
    @ObservedObject var hub:Hub
    var isPlaying:Bool { hub.local == nil ? hub.playing==true : hub.ticking }
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:11) {
                ZStack {
                    Circle().fill(AngularGradient(colors:[.black,Color(white:0.33),.black,Color(white:0.22),.black],center:.center))
                    Circle().stroke(.white.opacity(0.18)).padding(5)
                    Circle().fill(Color(red:1,green:0.32,blue:0.4)).padding(12)
                    Image(systemName:"music.note").font(.system(size:12,weight:.heavy))
                }.frame(width:48,height:48)
                VStack(alignment:.leading,spacing:5) {
                    Text(hub.verse.title.isEmpty ? "网易云音乐" : hub.verse.title).font(.system(size:16,weight:.semibold)).lineLimit(1)
                    Text(hub.verse.artist.isEmpty ? (hub.musicOpen ? (hub.playing == nil ? "客户端已打开" : isPlaying ? "播放中":"已暂停") : "客户端未打开") : hub.verse.artist).foregroundStyle(dim).lineLimit(1)
                }
                Spacer()
                ToolButton("backward.fill",hub.local==nil ? "上一首" : "上一句",.white) {hub.control("上一个")}
                Button {hub.control("切换")} label:{
                    Image(systemName:isPlaying ? "pause.fill":"play.fill").font(.system(size:15,weight:.heavy)).frame(width:39,height:39).foregroundStyle(.black).background(sea,in:Circle())
                }
                ToolButton("forward.fill",hub.local==nil ? "下一首" : "下一句",.white) {hub.control("下一个")}
            }.padding(.horizontal,12).padding(.top,7)
            VStack(spacing:12) {
                if hub.sync || hub.local != nil {
                    Text(hub.verse.previous).font(.system(size:14)).foregroundStyle(dim).lineLimit(1)
                    Text(hub.verse.line.isEmpty ? (hub.musicNote.isEmpty ? "等待下一句" : hub.musicNote) : hub.verse.line)
                        .font(.system(size:21,weight:.semibold)).foregroundStyle(sea).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.72)
                        .contentTransition(.opacity).animation(.easeInOut(duration:0.3),value:hub.verse.line)
                    Text(hub.verse.next).font(.system(size:14)).foregroundStyle(dim).lineLimit(1)
                } else {
                    Image(systemName:"quote.bubble.fill").font(.system(size:25)).foregroundStyle(sea)
                    Text("让歌词跟着刘海走").font(.system(size:17,weight:.semibold))
                    Text(hub.cloud ? "开启后仅向网易云查询时间轴歌词。\n可隐藏或关闭网易云窗口。" : "在网易云点左下角封面，打开居中滚动歌词页。\n开启后仅在本机识别该窗口，不保存画面。").foregroundStyle(dim).multilineTextAlignment(.center).lineSpacing(5)
                }
            }.padding(.horizontal,16).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(LinearGradient(colors:[cobalt.opacity(0.13),sea.opacity(0.065)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
            if let text=hub.local {
                HStack {
                    Text(String(format:"%02d:%02d",Int(hub.seconds)/60,Int(hub.seconds)%60)).monospacedDigit()
                    Slider(value:Binding(get:{hub.seconds},set:hub.seek),in:0...text.duration)
                    ToolButton("xmark.circle","关闭本地歌词"){hub.local=nil;hub.ticking=false;hub.verse=Verse();hub.layout()}
                }
            }
            HStack(spacing:10) {
                Pill(label:hub.sync ? "停止跟随":"跟随歌词",icon:hub.sync ? "stop.fill":"waveform") {hub.follow()}
                Button("导入 LRC"){hub.chooseLRC()}.foregroundStyle(dim)
                Spacer()
                if !hub.access && hub.local==nil {
                    Button("授权播放控制"){hub.authorize()}.foregroundStyle(cobalt)
                }
                ToolButton("arrow.up.right.square","打开网易云音乐") {hub.launch(Desktop.music)}
            }
            Text(hub.local != nil ? "本地歌词独立计时 · 用进度条对齐音乐" : (!hub.musicNote.isEmpty ? hub.musicNote : hub.sync ? "后台跟随中 · 不会自动打开网易云" : hub.cloud ? "时间轴歌词 · 无需打开网易云窗口" : "本机识别需要录屏权限，播放控制需要辅助功能"))
                .font(.system(size:11)).foregroundStyle(dim).lineLimit(1)
        }.padding(.bottom,6)
    }
}

struct WorkList:View {
    @ObservedObject var hub:Hub
    let grok:Bool
    var rows:[WorkItem] {grok ? hub.bots : hub.tasks}
    var bundle:String {grok ? Desktop.grok : Desktop.codex}
    var tint:Color {grok ? violet : sea}
    var body:some View {
        VStack(spacing:8) {
            HStack {
                Text(grok ? "Grok Bot   ·   "+(hub.liveBots ? "\(hub.runningBots) 个执行中" : hub.status) : (hub.taskOK ? "最近 24 小时   ·   \(rows.filter(\.active).count) 个进行中" : "本地任务状态不可用")).foregroundStyle(dim)
                Spacer()
                if grok && !hub.access {Pill(label:"连接侧栏",icon:"lock.open",color:violet){hub.authorize()}}
                if grok && hub.access {
                    if !hub.liveBots && hub.status != "未登录" {
                        Button("后台连接") {hub.connectBot()}.foregroundStyle(tint).disabled(hub.busy || hub.status=="后台重连中")
                    }
                    Button("取回草稿") {hub.recoverDraft()}.foregroundStyle(tint)
                        .disabled(hub.selected==nil || hub.busy).help("从已选 Bot 读取未发出的草稿，不会自动发送")
                }
                ToolButton("arrow.clockwise","刷新") {if grok && !hub.liveBots {hub.connectBot()} else if grok {hub.refreshBot()} else {hub.sample()}}
                ToolButton("arrow.up.right.square","打开客户端") {hub.launch(bundle)}
            }
            if rows.isEmpty {
                VStack(spacing:11) {
                    Image(systemName:grok ? "bubble.left.and.bubble.right" : "terminal").font(.system(size:28)).foregroundStyle(tint)
                    Text(grok ? (hub.access ? (hub.status=="未登录" ? "请先登录 Grok Bot" : hub.status=="后台重连中" ? "正在后台连接 Bot…" : "点「后台连接」载入 Bot 列表"):"开启辅助功能后显示 Bot 和未读动态") : "暂无可显示的任务")
                    if grok { Text("发送后仅核对目标会话末尾的消息和回复").foregroundStyle(dim) }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:5) {
                        ForEach(Array(rows.enumerated()),id:\.offset) { _,row in
                            let accent=row.attention ? Color.orange : row.active ? sea : dim
                            let selected=hub.selected?.id==row.id
                            HStack(spacing:9) {
                                Button {hub.select(row,grok:grok)} label:{
                                    HStack(spacing:10) {
                                        Image(systemName:row.attention ? "bell.badge.fill" : row.active ? "waveform" : grok ? "bubble.left.fill" : "terminal")
                                            .foregroundStyle(accent).frame(width:30,height:30).background(accent.opacity(0.11),in:Circle())
                                        Text(row.name).font(.system(size:14,weight:.medium)).lineLimit(1)
                                        Spacer()
                                        if let date=row.changed {Text(date,style:.time).font(.caption).foregroundStyle(dim)}
                                        Text(row.state).font(.system(size:12)).foregroundStyle(accent).lineLimit(1)
                                    }.contentShape(Rectangle())
                                }
                                ToolButton("arrow.up.right","打开对应对话",tint){hub.launch(bundle,row)}
                            }.padding(.horizontal,10).frame(height:46).background(selected ? tint.opacity(0.14) : .white.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12).stroke(selected ? tint.opacity(0.55) : .clear))
                        }
                    }
                }
            }
            if !hub.response.isEmpty {
                HStack(alignment:.top) {
                    ScrollView {
                        Text(hub.response).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:66)
                    ToolButton("xmark","收起回答"){hub.response=""}
                }.padding(9).background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:11))
            }
            HStack {
                TextField(hub.selected==nil ? "先选择一条会话…" : "回复 · "+(hub.selected?.name ?? ""),text:$hub.draft)
                    .textFieldStyle(.plain).padding(.leading,12).disabled(hub.busy || hub.selected==nil)
                if grok && hub.recovered != nil && !hub.busy {
                    ToolButton("xmark.circle","放下岛内草稿，Grok 里的内容不变") {
                        hub.recovered=nil;hub.retryClick=false;hub.draft="";hub.notice="已保留 Grok 草稿"
                    }
                }
                Button {hub.reply(grok:grok)} label:{
                    Label(hub.busy ? "等待中" : (grok && hub.recovered != nil ? "发送草稿" : "发送"),systemImage:hub.busy ? "hourglass" : "paperplane.fill")
                        .frame(minWidth:62,minHeight:30).contentShape(Rectangle())
                        .font(.system(size:13,weight:.semibold)).foregroundStyle(tint)
                }.disabled(hub.selected==nil || hub.draft.isEmpty || hub.busy || (grok && hub.recovered != nil && hub.draft != hub.recovered)).padding(.horizontal,12)
            }.frame(height:37).background(wash,in:RoundedRectangle(cornerRadius:11))
            Text(hub.notice.isEmpty ? (hub.selected==nil ? "点选一行直接回复，右侧箭头可打开原会话" : "发给「"+(hub.selected?.name ?? "")+"」"+(grok ? " · 后台发送 · 保留已有草稿" : " · 仅限空闲会话，使用只读模式")) : hub.notice)
                .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(hub.uncertain ? .orange : dim).font(.system(size:11)).lineLimit(1)
        }.padding(.bottom,6)
    }
}

struct QuickView:View {
    @ObservedObject var hub:Hub
    func gauge(_ name:String,_ icon:String,_ value:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:10){
            Label(name,systemImage:icon).foregroundStyle(color)
            Text(value).font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:16))
    }
    var body:some View {
        VStack(spacing:12){
            HStack {
                gauge(hub.meter.power,"battery.75percent",hub.meter.battery,sea)
                gauge("下载","arrow.down",hub.meter.down,cobalt)
                gauge("上传","arrow.up",hub.meter.up,violet)
            }
            HStack {
                Text("菜单栏快捷入口").foregroundStyle(dim)
                Spacer()
                if !hub.access {Button("授权访问菜单"){hub.authorize()}.foregroundStyle(cobalt)}
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                ForEach(Desktop.extras,id:\.1) { name,id,icon in
                    Button {hub.extra(id)} label:{
                        HStack(spacing:9) {
                            Image(systemName:icon).foregroundStyle(cobalt)
                            Text(name).lineLimit(1).minimumScaleFactor(0.76)
                            Spacer()
                            Image(systemName:"arrow.up.right").font(.caption2).foregroundStyle(dim)
                        }.padding(.horizontal,12).frame(height:53).background(wash,in:RoundedRectangle(cornerRadius:13))
                    }
                }
            }
            Spacer(minLength:0)
            Text(hub.notice.isEmpty ? "网速为本机 en 接口估算 · 优先打开原菜单，不可用时打开应用" : hub.notice).foregroundStyle(dim).font(.caption)
        }.padding(.vertical,8)
    }
}
