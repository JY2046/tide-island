import SwiftUI

final class Hub: ObservableObject {
    @Published var tasks=[WorkItem]()
    @Published var bots=[WorkItem]()
    @Published var taskOK=false
    @Published var status="正在检查"
    @Published var access=false
    @Published var musicOpen=false
    @Published var playing:Bool?
    @Published var meter=Meter()
    @Published var verse=Verse()
    @Published var sync=false
    @Published var musicNote=""
    @Published var notice=""
    @Published var draft=""
    @Published var selected:WorkItem?
    @Published var local:TimedText?
    @Published var seconds=0.0
    @Published var ticking=false
    var demo=false
    var collapse:()->Void = {}
    var resize:()->Void = {}
    var setup:()->Void = {}
    var chooseLRC:()->Void = {}
    var lastSize=false
    private var monitor:Timer?
    private var stamp=Date(), lastSample=Date.distantPast, lastFrame=Date.distantPast
    private var traffic:(Double,Double)?
    private let queue=DispatchQueue(label:"local.tide.updates",qos:.utility)
    private var loading=false, scanning=false, title=""
    private let connector=Reconnector()
    private var roster=BotRoster()
    private var gate=LyricGate()
    private var canReadLyrics=false
    @Published private(set) var cloud=UserDefaults.standard.bool(forKey:"neteaseTimedLyrics")
    private let timeline=MusicTimeline()
    private var musicEpoch=0
    private var skippedKey:String?
    private var skipUntil=Date.distantPast
    private var fallbackVerse:Verse?
    func setCloud(_ enabled:Bool) {
        guard cloud != enabled else{return}
        cloud=enabled
        UserDefaults.standard.set(enabled,forKey:"neteaseTimedLyrics")
        guard sync else{return}
        resetMusic("正在切换歌词来源")
    }
    private func resetMusic(_ hint:String,skip:Bool=false) {
        musicEpoch &+= 1
        skippedKey=skip ? timeline.track?.key : nil
        skipUntil=Date().addingTimeInterval(skip ? 5:0)
        timeline.reset()
        fallbackVerse=nil
        clearLyrics(hint,skip:skip)
        lastSample = .distantPast
    }
    private func renderTimeline(_ now:Date) {
        guard sync,cloud,let (line,hint)=timeline.display(now) else{return}
        var current=line, note=hint
        if canReadLyrics,timeline.allowWindowFallback,let backup=fallbackVerse,
           CloudLyrics.normalized(backup.title)==CloudLyrics.normalized(line.title) {
            current=backup
            note="正在本机识别网易云歌词页"
        }
        if verse != current {verse=current}
        if musicNote != note {musicNote=note}
    }
    private var scanStart=Date.distantPast
    var runningBots:Int { bots.filter(\.active).count }
    var liveBots:Bool {bots.contains{$0.state != "重连中"}}
    private func clearLyrics(_ hint:String,skip:Bool=false) {
        gate.reset(after:skip ? verse.title : "")
        verse=Verse()
        musicNote=hint
        lastFrame = .distantPast
        layout()
    }
    func refreshBot() {
        guard !demo,access,!busy,status != "未登录" else{return}
        // Hidden Electron windows may keep the previous sidebar until rendered.
        if Desktop.running(Desktop.grok)?.isHidden==true {
            connector.reconnect(Desktop.grok,force:true){ [weak self] in self?.lastSample = .distantPast }
        } else {sample()}
    }
    func connectBot() {
        guard !demo,access,!busy else{return}
        if status=="未登录" {notice="请先登录 Grok Bot";return}
        status="后台重连中"
        connector.reconnect(Desktop.grok,force:true){ [weak self] in self?.sample() }
    }
    // Only wait before touching an editor. Never retry a submission.
    private func whenReady(_ name:String,_ work:@escaping ()->Void) {
        if Desktop.bots().isEmpty && Desktop.running(Desktop.grok) != nil {
            notice="正在后台连接 "+name+"…"
            connector.reconnect(Desktop.grok,force:true){ [weak self] in self?.sample() }
        }
        let pid=Desktop.running(Desktop.grok)?.processIdentifier
        func check(_ remaining:Int) {
            if let pid,Desktop.running(Desktop.grok)?.processIdentifier==pid,
               !connector.connecting(Desktop.grok),Desktop.bots().contains(where:{$0.0.name==name}) {
                work()
            } else if remaining>0 && pid != nil {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.3){check(remaining-1)}
            } else {
                busy=false;notice="后台未连接到目标，请刷新后重试"
            }
        }
        check(25)
    }
    var count:Int { tasks.filter(\.active).count+bots.filter{$0.active || $0.attention}.count }
    var showsLyric:Bool { (sync || local != nil) && !verse.line.isEmpty && (local == nil ? playing != false : ticking) }
    func layout() {
        if showsLyric != lastSize { lastSize=showsLyric;resize() }
    }
    func start() {
        sync=UserDefaults.standard.bool(forKey:"followLyrics") && (cloud || CGPreflightScreenCaptureAccess())
        monitor=Timer.scheduledTimer(withTimeInterval:0.3,repeats:true){ [weak self] _ in self?.tick() }
        monitor?.tolerance=0.05
        tick()
    }
    func tick() {
        let now=Date()
        if local != nil && ticking {seek(seconds + max(0,min(1,now.timeIntervalSince(stamp))))}
        stamp=now
        if now.timeIntervalSince(lastSample)>1.65 {sample()}
        if sync && scanning && now.timeIntervalSince(scanStart)>6 && !verse.title.isEmpty && fallbackVerse != nil {
            fallbackVerse=nil
            clearLyrics("等待网易云更新画面")
        }
        renderTimeline(now)
        if sync && !scanning && musicOpen && canReadLyrics && timeline.allowWindowFallback
            && now>=skipUntil && CGPreflightScreenCaptureAccess()
            && now.timeIntervalSince(lastFrame) > (playing == false ? 3.5 : 0.68) {
            scanning=true
            lastFrame=now
            scanStart=now
            let token=gate.generation
            Task { @MainActor [weak self] in
                let value=try? await LyricReader.read()
                guard let self else{return}
                self.scanning=false
                guard self.sync,self.canReadLyrics,self.timeline.allowWindowFallback,token==self.gate.generation else{return}
                self.fallbackVerse=nil
                if self.timeline.track != nil {
                    if Date().timeIntervalSince(now)<=6 {self.fallbackVerse=value}
                    self.renderTimeline(Date())
                } else if Date().timeIntervalSince(now)>6 {
                    self.clearLyrics("等待网易云更新画面")
                } else if let value {
                    guard self.gate.accept(value,from:token) else{return}
                    self.fallbackVerse=value
                    // The player changes its header before replacing the previous
                    // track's lyric group. Drop that group during the transition.
                    if !self.verse.title.isEmpty && value.title != self.verse.title && self.verse.line==value.line {
                        self.verse=Verse(title:value.title,artist:value.artist)
                    } else {self.verse=value}
                    self.musicNote=self.verse.line.isEmpty ? "等待歌词出现" : ""
                } else {
                    self.verse=Verse()
                    self.musicNote=CGPreflightScreenCaptureAccess() ? "请点网易云左下角封面，保持居中滚动歌词页" : "请允许屏幕录制并重新打开潮汐岛"
                }
                self.layout()
            }
        }
        layout()
    }
    func sample() {
        guard !loading && !demo else{return}
        loading=true
        let elapsed=Date().timeIntervalSince(lastSample)
        lastSample=Date()
        let old=traffic
        let useTimeline=sync && cloud,epoch=musicEpoch
        queue.async { [weak self] in
            let trusted=AXIsProcessTrusted()
            let items=LocalTasks.codex()
            let bots=Desktop.bots().map{$0.0}
            let state=Desktop.grokStatus()
            let pid=Desktop.running(Desktop.grok)?.processIdentifier
            let closed=trusted && pid != nil && bots.isEmpty && (Background.windows(Desktop.grok)?.isEmpty==true || Desktop.running(Desktop.grok)?.isHidden==true)
            let readable=LyricReader.canReadWindow()
            let player=Desktop.running(Desktop.music)
            let open=player != nil
            let track=useTimeline ? player.flatMap{ MusicTrack.read(pid:$0.processIdentifier) } : nil
            let song=Desktop.player()
            let traffic=Meter.traffic()
            let energy=Meter.energy()
            let meter=Meter(battery:energy.0,power:energy.1,down:old.map{Meter.rate((traffic.0-$0.0)/max(0.1,elapsed))} ?? "—",up:old.map{Meter.rate((traffic.1-$0.1)/max(0.1,elapsed))} ?? "—")
            DispatchQueue.main.async {
                guard let self else{return}
                self.loading=false
                self.access=trusted
                self.taskOK=items != nil
                self.tasks=items ?? []
                let available=trusted && state != "未登录"
                self.bots=self.roster.update(bots,pid:pid,loggedIn:available)
                if !bots.isEmpty {self.connector.ready(Desktop.grok)}
                if available && closed && !self.busy {
                    self.connector.reconnect(Desktop.grok){ [weak self] in self?.lastSample = .distantPast }
                }
                self.status=self.connector.connecting(Desktop.grok) ? "后台重连中" : (available && pid != nil && bots.isEmpty ? "等待侧栏" : state)
                self.musicOpen=open
                if self.canReadLyrics != readable {
                    self.canReadLyrics=readable
                    self.fallbackVerse=nil
                    self.gate.reset()
                    self.lastFrame = .distantPast
                }
                if self.sync && self.musicEpoch==epoch {
                    let waitingForSkip=Date()<self.skipUntil && (track==nil || track?.key==self.skippedKey)
                    if !open {
                        self.timeline.reset()
                        self.fallbackVerse=nil
                        self.clearLyrics("网易云音乐未运行")
                    } else if !waitingForSkip,let track,player?.isTerminated==false {
                        if self.timeline.track?.key != track.key {
                            self.gate.reset()
                            self.fallbackVerse=nil
                        }
                        self.skipUntil = .distantPast
                        self.timeline.update(track)
                        self.renderTimeline(Date())
                    } else if !waitingForSkip {
                        if self.timeline.track != nil {
                            self.timeline.reset()
                            self.fallbackVerse=nil
                            self.clearLyrics("等待网易云播放信息")
                        }
                        if !readable || !CGPreflightScreenCaptureAccess() {
                            self.clearLyrics(self.cloud ? "等待网易云播放信息" : "窗口不可见，已暂停识别")
                        }
                    }
                }
                let isPlaying=song ?? self.timeline.track?.playing
                if self.playing != isPlaying {self.lastFrame = .distantPast}
                self.playing=isPlaying
                self.meter=meter
                self.traffic=traffic
                self.layout()
            }
        }
    }
    func follow() {
        if demo {sync.toggle();layout();return}
        if !sync && !cloud && !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            musicNote="请允许屏幕录制并重新打开潮汐岛"
            settings("Privacy_ScreenCapture")
            return
        }
        local=nil; ticking=false;resetMusic("")
        sync.toggle()
        UserDefaults.standard.set(sync,forKey:"followLyrics")
        musicNote=sync ? "正在读取网易云播放信息" : ""
        lastFrame = .distantPast
        layout()
    }
    func load(_ url:URL) {
        guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<2_000_000,
              let s=try? String(contentsOf:url,encoding:.utf8), !TimedText(s).lines.isEmpty else {musicNote="请使用带时间戳的 UTF-8 LRC 文件";return}
        if sync {follow()}
        title=url.deletingPathExtension().lastPathComponent
        local=TimedText(s)
        musicNote=""
        ticking=false
        seek(0)
    }
    func seek(_ t:Double) {
        guard let text=local else {return}
        seconds=max(0,min(text.duration,t))
        if seconds>=text.duration {ticking=false}
        verse=text.at(seconds,title:title)
        layout()
    }
    func control(_ command:String) {
        if let text=local {
            switch command {
            case "上一个":seek(text.lines.last(where:{$0.0<seconds-0.4})?.0 ?? 0)
            case "下一个":seek(text.lines.first(where:{$0.0>seconds})?.0 ?? text.duration)
            default: if seconds>=text.duration {seek(0)};ticking.toggle()
            }
            layout()
        } else if demo {playing = !(playing ?? false);layout()}
        else if !musicOpen {musicNote="网易云音乐未运行，点右侧箭头打开"}
        else if !access {settings("Privacy_Accessibility")}
        else {
            if Desktop.player(command)==true {
                if sync && ["上一个","下一个"].contains(command) {resetMusic("切歌中…",skip:true)}
                else {musicNote=""}
            } else {musicNote="找不到网易云控制菜单"}
            lastSample = .distantPast
            lastFrame = .distantPast
        }
    }
    func settings(_ pane:String) {
        if !demo {NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?"+pane)!)}
    }
    func authorize() {
        if demo {return}
        let hint=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(hint) {settings("Privacy_Accessibility")}
    }
    @Published var busy=false
    @Published var response=""
    @Published var uncertain=false
    @Published var targetKey=""
    @Published var recovered:String?
    @Published var retryClick=false
    private var sentDraft=""
    private var sentTarget=""
    private var replies=[String:(String,String)]()
    func select(_ row:WorkItem?,grok:Bool) {
        let key=(grok ? "g:" : "c:")+(row?.id ?? "")
        if targetKey != key {draft="";recovered=nil;retryClick=false}
        selected=row
        targetKey=key
        notice=replies[key]?.0 ?? ""
        response=replies[key]?.1 ?? ""
        uncertain=false
    }
    func recoverDraft() {
        guard !busy,let row=selected,targetKey=="g:"+row.id else{return}
        let key=targetKey
        if demo {notice="演示模式不读取真实草稿";return}
        if !access {authorize();return}
        busy=true
        whenReady(row.name) {
            DispatchQueue.global(qos:.userInitiated).async {
                let text=GrokReply.draft(for:row.name)
                DispatchQueue.main.async {
                    self.busy=false
                    guard self.targetKey==key else{return}
                    guard let text else{self.notice="未读到该 Bot 的可发送草稿";return}
                    guard self.draft.isEmpty || self.draft==text else{self.notice="岛内有不同的文字，未覆盖。请先保留或清空";return}
                    self.recovered=text
                    self.draft=text
                    self.uncertain=false
                    self.notice="已取回「"+row.name+"」草稿，确认后点「发送草稿」"
                }
            }
        }
    }
    func reply(grok:Bool) {
        guard let row=selected,!busy else{return}
        let resume=grok && recovered != nil
        if resume && recovered != draft {notice="内容变动，请核对 Grok 中的原稿，未发送";return}
        let text=resume ? draft : draft.trimmingCharacters(in:.whitespacesAndNewlines)
        let click=resume && retryClick
        guard !text.isEmpty, text.count<=8000 else {notice="请输入 1 至 8000 个字符";return}
        let key=targetKey
        guard key==(grok ? "g:" : "c:")+row.id else {notice="请重新选择目标";return}
        if key==sentTarget && text==sentDraft {notice="此消息已提交或状态未知，请先核对，已阻止重复发送";return}
        if !demo && !grok && (row.active || row.state=="长时间无更新") {notice="请等本轮完成后再回复，避免同时写入";return}
        if !demo && grok && !access {authorize();return}
        response=""
        notice="正在核对 "+row.name+"…"
        busy=true
        let show:(String)->Void={ [weak self] message in
            DispatchQueue.main.async {
                if self?.targetKey==key { self?.notice=message }
            }
        }
        let finish:(Delivery)->Void={ [weak self] result in
            DispatchQueue.main.async {
                guard let self else{return}
                self.busy=false
                if result.state == .accepted || result.state == .uncertain {self.sentTarget=key;self.sentDraft=text}
                let status=String(result.summary.prefix(130))
                self.replies[key]=(status,result.answer)
                if self.targetKey==key {
                    self.notice=status
                    self.response=result.answer
                    self.uncertain=result.state != .accepted
                    if result.state == .pending {
                        self.recovered=text
                        self.retryClick=result.retryClick
                    }
                    if result.state == .accepted {self.draft="";self.recovered=nil;self.retryClick=false}
                }
                self.lastSample = .distantPast
            }
        }
        if demo {
            notice="演示 · 等待回复"
            DispatchQueue.main.asyncAfter(deadline:.now()+0.75) {
                finish(.init(state:.accepted,summary:"演示回复 · 未向外部发送",answer:grok ? "今天的灵感已经按主题分好组了。" : "深色模式下，建议提高次要文字的亮度。"))
            }
            return
        }
        let submit={
            DispatchQueue.global(qos:.userInitiated).async {
                let result=grok ? GrokReply.send(text,to:row.name,recovered:resume,useClick:click,progress:show) : CodexReply().run(text,thread:row.id,progress:show)
                finish(result)
            }
        }
        if grok {whenReady(row.name,submit)} else {submit()}
    }
    func launch(_ app:String, _ row:WorkItem?=nil) {
        if demo {notice="已选中演示任务";return}
        Desktop.open(app,row:row) { [weak self] error in
            self?.notice=error
            if error.isEmpty {self?.collapse()}
        }
    }
    func extra(_ id:String) {
        if demo {notice="已选中菜单入口";return}
        if access && Desktop.pop(id) {collapse()}
        else {launch(id)}
    }
}
