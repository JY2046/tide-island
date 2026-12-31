import AppKit

/// Only Grok Bot can reconnect. Music observation never changes window state.
enum Background {
    static func windows(_ id:String)->[AXUIElement]? {
        guard let app=Desktop.ax(id) else {return nil}
        return Desktop.read(app,"AXWindows")
    }
    static func minimized(_ window:AXUIElement)->Bool {
        Desktop.read(window,"AXMinimized") as Bool? == true
    }
    static func restore(_ id:String,allowStart:Bool=false,completion:@escaping (Bool)->Void) {
        guard id==Desktop.grok else{completion(false);return}
        let running=Desktop.running(id)
        guard running != nil || allowStart,let url=running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else{completion(false);return}
        let options=NSWorkspace.OpenConfiguration()
        options.activates=false
        options.hides=true
        options.addsToRecentItems=false
        options.createsNewApplicationInstance=false
        NSWorkspace.shared.openApplication(at:url,configuration:options) { app,error in
            DispatchQueue.main.async {
                guard error==nil,let app,app.bundleIdentifier==id,
                      running==nil || app.processIdentifier==running?.processIdentifier else{completion(false);return}
                completion(true)
            }
        }
    }
    static func mainWindow(_ window:AXUIElement) {
        if minimized(window) {
            AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(window,kAXMainAttribute as CFString,kCFBooleanTrue)
    }
    static func prepareBot(_ name:String)->(() -> Void)? {
        guard let app=Desktop.running(Desktop.grok),
              let node=Desktop.bots().first(where:{$0.0.name==name})?.1,
              let window:AXUIElement=Desktop.read(node,"AXWindow") else{return nil}
        let hidden=app.isHidden,mini=minimized(window)
        let wasActive=app.isActive
        if !wasActive || mini || hidden {
            mainWindow(window)
            Thread.sleep(forTimeInterval:0.35)
        }
        return {
            DispatchQueue.main.async {
                guard !app.isTerminated,!app.isActive else{return}
                if mini {AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,kCFBooleanTrue)}
                if hidden {_=app.hide()}
            }
        }
    }
}

final class Reconnector {
    private var active=Set<String>()
    private var last=[String:Date]()
    private var attempts=[String:Int]()
    func ready(_ id:String) {
        attempts[id]=0
    }
    func connecting(_ id:String)->Bool {active.contains(id)}
    // Called on the main queue. Don't relaunch an explicitly quit client
    // unless the user chooses the connect button. Bound retries for a login
    // prompt or other reason the client might not publish a window.
    func reconnect(_ id:String,force:Bool=false,done:@escaping ()->Void) {
        guard id==Desktop.grok,!active.contains(id) else{return}
        let now=Date()
        let cooldown=[3.0,6,15,45][min(3,attempts[id] ?? 0)]
        if !force && now.timeIntervalSince(last[id] ?? .distantPast)<cooldown {return}
        last[id]=now
        attempts[id,default:0]+=1
        active.insert(id)
        let oldFront=NSWorkspace.shared.frontmostApplication
        let previous=Desktop.running(id)
        let closed=previous==nil || Background.windows(id)?.isEmpty==true
        let parked=previous?.isHidden==true
        if !closed && !parked {
            active.remove(id);done();return
        }
        let start=Date()
        var raised=false
        var firstReady:Date?
        func watch() {
            let age=Date().timeIntervalSince(start)
            if let app=Desktop.running(id),let first=Background.windows(id)?.first {
                // Electron may stop loading the sidebar when hidden before
                // its first render. Let it complete behind the foreground app.
                if age<1.5 && app.isActive,let oldFront,!oldFront.isTerminated,
                   oldFront.processIdentifier != app.processIdentifier {
                    _=oldFront.activate(options:[])
                }
                if !raised && age>0.25 && !app.isActive {
                    Background.mainWindow(first)
                    raised=true
                }
                if !Desktop.bots().isEmpty {
                    if firstReady==nil {firstReady=Date()}
                } else {firstReady=nil}
                if age>7 || (firstReady.map {Date().timeIntervalSince($0)>0.6} ?? false) {
                    if !app.isActive && !app.isHidden {_=app.hide()}
                    self.active.remove(id);done();return
                }
            }
            if age>7 {self.active.remove(id);done();return}
            DispatchQueue.main.asyncAfter(deadline:.now()+0.16){watch()}
        }
        if !closed {watch();return}
        Background.restore(id,allowStart:force) { ok in
            if ok {watch()} else {self.active.remove(id);done()}
        }
    }
}

struct BotRoster {
    private var lastLive=[WorkItem]()
    private var lastPID:pid_t?
    private var seen=Date.distantPast
    mutating func update(_ incoming:[WorkItem],pid:pid_t?,loggedIn:Bool,now:Date=Date())->[WorkItem] {
        guard loggedIn,let pid else {lastLive=[];lastPID=nil;return []}
        if pid != lastPID {lastLive=[];lastPID=pid}
        if incoming.isEmpty {
            guard now.timeIntervalSince(seen)<20 else{return []}
            return lastLive.map{ WorkItem(id:$0.id,name:$0.name,state:"重连中") }
        }
        seen=now
        lastLive=incoming.filter(\.active)+incoming.filter{!$0.active && $0.attention}+incoming.filter{!$0.active && !$0.attention}
        return lastLive
    }
}
