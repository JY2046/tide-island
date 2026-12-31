import AppKit
import SQLite3
import IOKit.ps

struct WorkItem: Identifiable, Equatable {
    var id:String
    var name:String
    var state:String
    var active:Bool = false
    var changed:Date? = nil
    var attention:Bool = false
}

enum LocalTasks {
    static func query(_ file:URL, _ sql:String) -> [[String]]? {
        var db: OpaquePointer?, stmt:OpaquePointer?
        defer { sqlite3_finalize(stmt); sqlite3_close(db) }
        guard sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX,nil)==SQLITE_OK,
              sqlite3_db_readonly(db,"main")==1 else { return nil }
        sqlite3_busy_timeout(db,120)
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK else { return nil }
        var rows = [[String]]()
        while true {
            let status = sqlite3_step(stmt)
            if status == SQLITE_DONE { return rows }
            guard status == SQLITE_ROW else { return nil }
            rows.append((0..<sqlite3_column_count(stmt)).map { col in
                sqlite3_column_text(stmt,col).map { String(cString:$0) } ?? ""
            })
        }
    }
    static func codex(root:URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) -> [WorkItem]? {
        let sql = """
        SELECT t.thread_id,t.status,coalesce(t.completed_at,
          max(coalesce(t.started_at,0),coalesce((SELECT created_at_ms/1000 FROM thread_items i
          WHERE i.thread_id=t.thread_id AND i.turn_id=t.turn_id ORDER BY rollout_ordinal DESC LIMIT 1),0))) AS changed
        FROM thread_turns t WHERE t.first_user_item_id IS NOT NULL
          AND (t.root_turn_id IS NULL OR t.root_turn_id=t.turn_id)
          AND NOT EXISTS (SELECT 1 FROM thread_turns n WHERE n.thread_id=t.thread_id AND n.rollout_ordinal>t.rollout_ordinal)
          AND (t.status='inProgress' OR t.completed_at >= strftime('%s','now')-86400)
        ORDER BY changed DESC LIMIT 80
        """
        guard let rows = query(root.appendingPathComponent("thread_history_1.sqlite"),sql) else { return nil }
        let ids = rows.map{$0[0]}.filter{UUID(uuidString:$0) != nil}
        if ids.isEmpty { return [] }
        let list = ids.map{"'"+$0+"'"}.joined(separator:",")
        guard let names = query(root.appendingPathComponent("state_5.sqlite"),"SELECT id,substr(name,1,80) FROM threads WHERE archived=0 AND id IN ("+list+")") else { return nil }
        let labels = Dictionary(uniqueKeysWithValues:names.map{($0[0],$0[1])})
        var result=[WorkItem]()
        for row in rows {
            guard let label=labels[row[0]],let seconds=Double(row[2]) else { continue }
            let date=Date(timeIntervalSince1970:seconds)
            let age=Date().timeIntervalSince(date)
            if age > 86400 { continue }
            let active = row[1]=="inProgress" && age<900
            let state = ["completed":"已完成","failed":"失败","interrupted":"已中断","inProgress":active ? "进行中":"长时间无更新"][row[1]] ?? "未知"
            result.append(WorkItem(id:row[0],name:label.isEmpty ? "任务 · "+row[0].suffix(6) : label,state:state,active:active,changed:date,attention:row[1]=="failed"))
        }
        return result.filter(\.active)+result.filter{!$0.active}
    }
}

enum Desktop {
    static let grok="com.anysphere.sand", codex="com.openai.codex", music="com.netease.163music"
    static let extras = [
        ("OpenUsageCN","ai.cogine.openusagecn","chart.bar.fill"),
        ("OneDrive","com.microsoft.OneDrive-mac","cloud.fill"),
        ("Clash Verge","io.github.clash-verge-rev.clash-verge-rev","network"),
        ("飞书","com.bytedance.macos.feishu","paperplane.fill"),
        ("微信","com.tencent.xinWeChat","bubble.left.and.bubble.right.fill"),
        ("钉钉","5ZSL2CJU2T.com.dingtalk.mac","bolt.fill")]
    static func running(_ id:String) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier:id).first }
    static func ax(_ id:String) -> AXUIElement? {
        guard AXIsProcessTrusted(), let a=running(id) else {return nil}
        let el=AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(el,0.22)
        return el
    }
    static func read<T>(_ el:AXUIElement,_ key:String) -> T? {
        var x:CFTypeRef?
        guard AXUIElementCopyAttributeValue(el,key as CFString,&x) == .success else {return nil}
        return x as? T
    }
    static func children(_ el:AXUIElement)->[AXUIElement] { read(el,"AXChildren") ?? [] }
    static func menu(_ id:String,_ title:String) -> [AXUIElement] {
        guard let app=ax(id),let bar:AXUIElement=read(app,"AXMenuBar"),
              let control=children(bar).first(where:{read($0,"AXTitle") as String? == title}),
              let items=children(control).first else { return [] }
        return children(items)
    }
    static func player(_ command:String?=nil) -> Bool? {
        let controls=menu(music,"控制")
        let names=controls.map{read($0,"AXTitle") as String? ?? ""}
        if let command {
            guard let i=names.firstIndex(where:{ command=="切换" ? ["播放","暂停"].contains($0) : $0==command }) else {return nil}
            return AXUIElementPerformAction(controls[i],kAXPressAction as CFString) == .success
        }
        return names.contains("暂停") ? true : names.contains("播放") ? false : nil
    }
    static func grokStatus() -> String {
        guard let a=running(grok) else {return "未运行"}
        let p=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Grok Bot/desktop-status.json")
        struct Status:Decodable {let signedIn:Bool;let pid:Int32}
        guard let d=try? Data(contentsOf:p), let s=try? JSONDecoder().decode(Status.self,from:d),s.pid==a.processIdentifier else {return "已运行"}
        return s.signedIn ? "已登录" : "未登录"
    }
    static func bot(_ description:String) -> WorkItem {
        var parts=description.replacingOccurrences(of:"，",with:", ").components(separatedBy:", ")
        let flags=["主 Bot","Main Bot","工作中","正在工作","等待回复","等待确认","需要确认","运行中","思考中","处理中","未读动态","Working","Running","Thinking","Unread activity","Waiting for response"]
        var markers=[String]()
        while parts.count>1,let tail=parts.last,flags.contains(where:{$0.caseInsensitiveCompare(tail) == .orderedSame}) {markers.insert(parts.removeLast(),at:0)}
        let details=markers.joined(separator:" ")
        let busy=["正在","工作中","思考中","运行中","处理中","working","running","thinking"].contains{ details.localizedCaseInsensitiveContains($0) }
        let attention=["未读","unread","等待","waiting","需要确认"].contains{details.localizedCaseInsensitiveContains($0)}
        let name=parts.joined(separator:", ")
        return WorkItem(id:name,name:name,state:details.isEmpty ? "无状态标记" : String(details.prefix(32)),active:busy,attention:attention)
    }
    // Visit only the sidebar. Never enumerate messages, attachments or the composer.
    static func bots() -> [(WorkItem,AXUIElement)] {
        guard let app=ax(grok),let windows=read(app,"AXWindows") as [AXUIElement]? else {return []}
        var budget=230, found=[(WorkItem,AXUIElement)]()
        func walk(_ el:AXUIElement,_ depth:Int,_ inside:Bool) -> Bool {
            if budget<=0 || depth>21 {return false}
            budget-=1
            let classes:[String]=read(el,"AXDOMClassList") ?? []
            let sidebar=classes.contains("sand-agents-sidebar")
            if inside && classes.contains("sand-agent-item") {
                if let d:String=read(el,"AXDescription"), !d.isEmpty {
                    var row=bot(d)
                    for child in children(el) {
                        let c:[String]=read(child,"AXDOMClassList") ?? []
                        if c.contains("sand-agent-item__trailing"),let v:String=read(child,"AXDescription") {
                            let mark=bot(row.name+", "+v)
                            if mark.active || mark.attention {row.active = row.active || mark.active;row.attention = row.attention || mark.attention;row.state=mark.state}
                        }
                    }
                    found.append((row,el))
                }
                return false
            }
            if !inside && !sidebar && depth>=10 {return false}
            for sub in children(el) {
                if walk(sub,depth+1,inside || sidebar) && !inside {return true}
            }
            return sidebar
        }
        for window in windows.prefix(5) {
            budget=230
            if walk(window,0,false) && !found.isEmpty {break}
        }
        return found
    }
    static func open(_ id:String, row:WorkItem? = nil, completion:@escaping (String)->Void) {
        let ws=NSWorkspace.shared
        guard let url=running(id)?.bundleURL ?? ws.urlForApplication(withBundleIdentifier:id) else {completion("找不到应用");return}
        if id==codex,let row,UUID(uuidString:row.id) != nil,
           let link=URL(string:"codex://threads/"+row.id+"?hostId=local") {
            ws.open([link],withApplicationAt:url,configuration:.init()){ _,error in
                DispatchQueue.main.async {completion(error == nil ? "" : "无法打开任务")}
            }
            return
        }
        if id==grok,let row {
            let matches=bots().filter{$0.0.name==row.name}
            guard matches.count==1,AXUIElementPerformAction(matches[0].1,kAXPressAction as CFString) == .success else {completion("无法唯一定位 Bot，请刷新后重试");return}
        }
        ws.openApplication(at:url,configuration:.init()){ _,error in DispatchQueue.main.async { completion(error == nil ? "" : "启动失败") } }
    }
    static func pop(_ id:String) -> Bool {
        guard let app=ax(id),let bar:AXUIElement=read(app,"AXExtrasMenuBar"),let item=children(bar).first else{return false}
        return AXUIElementPerformAction(item,kAXPressAction as CFString) == .success
    }
}

struct Meter: Equatable {
    var battery="—", power="电源", down="—", up="—"
    static func energy() -> (String,String) {
        guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let items=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {return ("—","无电池")}
        for item in items {
            if let values=IOPSGetPowerSourceDescription(info,item)?.takeUnretainedValue() as? [String:Any],
               let n=values["Current Capacity"] as? Int, let m=values["Max Capacity"] as? Int, m>0 {
                return ("\(n*100/m)%",values["Is Charging"] as? Bool == true ? "充电中" : (values["Power Source State"] as? String=="AC Power" ? "外接电源":"电池供电"))
            }
        }
        return ("—","无电池")
    }
    static func traffic() -> (Double,Double) {
        var first:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first)==0 else{return(0,0)}
        defer {freeifaddrs(first)}
        var p=first,rx=0.0,tx=0.0
        while let a=p?.pointee {
            p=a.ifa_next
            guard a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString:a.ifa_name).hasPrefix("en"),
                  let v=a.ifa_data?.assumingMemoryBound(to:if_data.self).pointee else {continue}
            rx += Double(v.ifi_ibytes);tx += Double(v.ifi_obytes)
        }
        return (rx,tx)
    }
    static func rate(_ b:Double)->String {
        b>=1048576 ? String(format:"%.1f MB/s",b/1048576) : String(format:"%.0f KB/s",max(0,b)/1024)
    }
}
