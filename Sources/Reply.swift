import AppKit

struct Delivery {
    enum State { case failed, uncertain, pending, accepted }
    let state:State
    let summary:String
    var answer:String = ""
    var thread:String? = nil
    var retryClick=false
    static func fail(_ message:String) -> Self { .init(state:.failed,summary:message) }
    static func unclear(_ message:String) -> Self { .init(state:.uncertain,summary:message) }
}

enum GrokReply {
    private static func matching(_ node:AXUIElement,_ name:String,depth:Int=6) -> AXUIElement? {
        let cl:[String]=Desktop.read(node,"AXDOMClassList") ?? []
        if cl.contains(name) {return node}
        if depth<=0 || cl.contains("sand-chat-stage") || cl.contains("sand-agents-sidebar") {return nil}
        for child in Desktop.children(node) {
            if let hit=matching(child,name,depth:depth-1) {return hit}
        }
        return nil
    }
    private static func botWindow(_ name:String)->AXUIElement? {
        guard let app=Desktop.ax(Desktop.grok),let windows=Desktop.read(app,"AXWindows") as [AXUIElement]? else{return nil}
        guard windows.count>1 else {return windows.first}
        let hits=Desktop.bots().filter{$0.0.name==name}
        return hits.count==1 ? Desktop.read(hits[0].1,"AXWindow") : nil
    }
    private static func find(_ name:String) -> (AXUIElement,AXUIElement)? {
        guard let w=botWindow(name),
              let chat=matching(w,"sand-chat",depth:10),
              let header=matching(chat,"sand-chat-header__name"),
              Desktop.children(header).contains(where:{ Desktop.read($0,"AXValue") as String? == name }),
              let dock=matching(chat,"sand-chat-input-dock"),
              let field=matching(dock,"sand-prompt-field"),
              let button=matching(dock,"sand-prompt-send") else {return nil}
        return (field,button)
    }
    private static func content(_ field:AXUIElement)->String? {
        guard let value:String=Desktop.read(field,"AXValue") else{return nil}
        return normalized(value)
    }
    // Only inspect the last two rendered messages of the confirmed conversation.
    // Require a new user row with exactly the outgoing text before accepting an answer.
    static func tail(_ name:String) -> [(String,String)] {
        guard find(name) != nil,let w=botWindow(name),
              let chat=matching(w,"sand-chat",depth:10),
              let stage=matching(chat,"sand-chat-stage") else{return []}
        var inner=stage
        for _ in 0..<6 {
            if (Desktop.read(inner,"AXDOMClassList") as [String]? ?? []).contains("sand-virtual-transcript__inner") {break}
            guard let next=Desktop.children(inner).first else{return []}
            inner=next
        }
        var result=[(String,String)]()
        for row in Desktop.children(inner).suffix(4).reversed() {
            guard let k:String=Desktop.read(row,"AXTitle"), let message=matching(row,"sand-message",depth:5),
                  let title:String=Desktop.read(message,"AXTitle") else{continue}
            result.append((k,title))
            if result.count==2 {break}
        }
        return result
    }
    // A submission is visible only when a new matching outgoing message is
    // present in this conversation. A cleared editor alone is not a receipt.
    typealias Rows=[(String,String)]
    static func normalized(_ value:String)->String {
        value.replacingOccurrences(of:"\r\n",with:"\n")
            .trimmingCharacters(in:.newlines.union(CharacterSet(charactersIn:"\u{200b}")))
    }
    static func outgoing(_ row:(String,String),_ text:String)->Bool {
        ["你 ","You "].contains { prefix in
            row.1.hasPrefix(prefix) && normalized(String(row.1.dropFirst(prefix.count)))==text
        }
    }
    static func receipt(_ rows:Rows,baseline:Rows,text:String)->String? {
        rows.first { row in
            outgoing(row,text) && !baseline.contains(where:{$0.0==row.0 && $0.1==row.1})
        }?.0
    }
    static func answer(_ rows:Rows,receipt:String,text:String,name:String) -> String? {
        guard rows.count==2,rows[1].0==receipt,outgoing(rows[1],text),
              rows[0].1.hasPrefix(name+" ") else{return nil}
        return String(rows[0].1.dropFirst(name.count+1).prefix(4000))
    }
    static func ready(_ button:AXUIElement)->Bool {
        guard let label:String=Desktop.read(button,"AXDescription"),
              ["发送","发送消息","Send","Send message"].contains(label),
              Desktop.read(button,"AXEnabled") as Bool? == true else{return false}
        return true
    }
    // Resolve and verify the sidebar selection, including when the Electron
    // window is hidden. Some versions focus a sidebar button on AXPress.
    static func select(_ name:String) -> Bool {
        let hits=Desktop.bots().filter{$0.0.name==name}
        guard hits.count==1,let app=Desktop.running(Desktop.grok) else{return false}
        if find(name) != nil {return true}
        let button=hits[0].1
        _=AXUIElementSetAttributeValue(button,kAXFocusedAttribute as CFString,kCFBooleanTrue)
        Thread.sleep(forTimeInterval:0.14)
        guard AXUIElementPerformAction(button,kAXPressAction as CFString) == .success else{return false}
        for attempt in 0..<22 {
            Thread.sleep(forTimeInterval:0.12)
            if find(name) != nil {
                Thread.sleep(forTimeInterval:0.26)
                return find(name) != nil
            }
            if attempt==4,
               let target=Desktop.bots().first(where:{$0.0.name==name})?.1,CFEqual(button,target),
               (Desktop.read(target,"AXRole") as String?)=="AXButton",
               Desktop.read(target,"AXFocused") as Bool? == true,
               let root=Desktop.ax(Desktop.grok),
               let down=CGEvent(keyboardEventSource:nil,virtualKey:36,keyDown:true),
               let up=CGEvent(keyboardEventSource:nil,virtualKey:36,keyDown:false) {
                if let focus:AXUIElement=Desktop.read(root,"AXFocusedUIElement"), !CFEqual(focus,target) {return false}
                guard let w=botWindow(name),
                      let chat=matching(w,"sand-chat",depth:10),
                      let dock=matching(chat,"sand-chat-input-dock"),
                      let editor=matching(dock,"sand-prompt-field"),
                      Desktop.read(editor,"AXFocused") as Bool? == false,
                      Desktop.read(target,"AXFocused") as Bool? == true else{return false}
                down.flags=[];up.flags=[]
                down.postToPid(app.processIdentifier);up.postToPid(app.processIdentifier)
            }
        }
        return false
    }
    static func draft(for name:String)->String? {
        guard let finish=Background.prepareBot(name) else{return nil}
        defer {finish()}
        guard select(name) else{return nil}
        guard Desktop.bots().filter({$0.0.name==name}).count==1,
              let (field,button)=find(name),ready(button),
              let value=content(field),!value.isEmpty else{return nil}
        return value
    }
    enum Initial {case write, resume, refuse}
    static func initial(existing:String, text:String, recovered:Bool) -> Initial {
        if recovered {return existing==text && !text.isEmpty ? .resume : .refuse}
        return existing.isEmpty ? .write : .refuse
    }
    // Only the verified Grok process receives the key. Do not inject global
    // input. Never send both a click and a key for the same user action.
    private static func submit(_ name:String,field:AXUIElement,text:String,pid:pid_t,click:Bool)->Bool {
        guard let (current,button)=find(name),CFEqual(field,current),ready(button),
              Desktop.running(Desktop.grok)?.processIdentifier==pid,
              content(current)==text else{return false}
        if click {return AXUIElementPerformAction(button,kAXPressAction as CFString) == .success}
        guard Desktop.read(current,"AXFocused") as Bool? == true,
              let down=CGEvent(keyboardEventSource:nil,virtualKey:36,keyDown:true),
              let up=CGEvent(keyboardEventSource:nil,virtualKey:36,keyDown:false) else{return false}
        var owner:pid_t=0
        guard AXUIElementGetPid(current,&owner) == .success,owner==pid,
              let app=Desktop.ax(Desktop.grok) else{return false}
        if let focused:AXUIElement=Desktop.read(app,"AXFocusedUIElement"),!CFEqual(focused,current) {return false}
        guard Desktop.read(current,"AXFocused") as Bool? == true,content(current)==text else{return false}
        down.flags=[]; up.flags=[]
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
    static func send(_ text:String,to name:String,recovered:Bool=false,useClick:Bool=false,progress:@escaping (String)->Void = {_ in}) -> Delivery {
        guard AXIsProcessTrusted(),let pid=Desktop.running(Desktop.grok)?.processIdentifier else{return .fail("请打开 Grok Bot 并允许辅助功能")}
        let same=Desktop.bots().filter{$0.0.name==name}
        guard same.count==1 else{return .fail("未找到唯一的 Bot，请展开侧栏后重试")}
        guard let finish=Background.prepareBot(name) else{return .fail("等待后台重连，未发送")}
        // Electron defers incoming transcript renders while hidden. Restore
        // the previous visibility only after the answer or the bounded wait.
        defer {finish()}
        if find(name)==nil {
            guard select(name) else{return .fail("未能在后台选中目标，未发送。请点刷新重连")}
        }
        guard let (field,previous)=find(name),let original=content(field) else{return .fail("请在 Grok 选中对应 Bot 后重试")}
        let mode=initial(existing:original,text:text,recovered:recovered)
        guard mode != .refuse else{
            return .fail(recovered ? "草稿已变化，未发送。请重新取回核对" : "Grok 已有草稿，未覆盖。可点「取回草稿」核对")
        }
        if mode == .write {
            let title=Desktop.read(previous,"AXDescription") as String? ?? ""
            guard ["发起语音聊天","开始语音聊天","Start voice chat","Voice chat"].contains(title) else {
                return .fail("输入区非空或 Bot 正忙，未写入")
            }
        } else if !ready(previous) {return .fail("草稿暂不可发，请检查 Grok Bot")}
        let baseline=tail(name)
        if mode == .resume && baseline.contains(where:{outgoing($0,text)}) {
            return .unclear("最近消息中有相同内容，请先核对 Grok，未重复发送")
        }
        if Desktop.read(field,"AXFocused") as Bool? != true {
            _=AXUIElementSetAttributeValue(field,kAXFocusedAttribute as CFString,kCFBooleanTrue)
            Thread.sleep(forTimeInterval:0.15)
        }
        guard let (checked,_)=find(name),CFEqual(field,checked),content(checked)==original else{return .fail("会话或草稿已变化，未发送")}
        if mode == .write {
            guard AXUIElementSetAttributeValue(field,kAXValueAttribute as CFString,text as CFString) == .success else {return .fail("客户端不接受输入，未发送")}
        }
        var stable=0
        for _ in 0..<32 {
            Thread.sleep(forTimeInterval:0.14)
            guard let (current,button)=find(name),CFEqual(current,field),content(current)==text,ready(button) else{stable=0;continue}
            stable+=1
            if stable<3 {continue}
            if Desktop.read(current,"AXFocused") as Bool? != true && !useClick && stable<7 {
                _=AXUIElementSetAttributeValue(current,kAXFocusedAttribute as CFString,kCFBooleanTrue)
                continue
            }
            guard Desktop.bots().filter({$0.0.name==name}).count==1 else{return .fail("目标变化，未发送")}
            let beforeSubmit=tail(name)
            if receipt(beforeSubmit,baseline:baseline,text:text) != nil {
                return .unclear("已出现同文消息，未重复发送")
            }
            let click=useClick || Desktop.read(current,"AXFocused") as Bool? != true
            let triggered=submit(name,field:current,text:text,pid:pid,click:click)
            progress("正在核对 Grok 对话中的新消息…")
            for _ in 0..<26 {
                Thread.sleep(forTimeInterval:0.21)
                let rows=tail(name)
                guard let key=receipt(rows,baseline:baseline+beforeSubmit,text:text) else {continue}
                progress("已在 "+name+" 对话中看到消息，等待回复…")
                var latest=rows
                for _ in 0..<55 {
                    if let reply=answer(latest,receipt:key,text:text,name:name),!reply.isEmpty {
                        return .init(state:.accepted,summary:name+" 已回复",answer:reply)
                    }
                    Thread.sleep(forTimeInterval:0.7)
                    guard find(name) != nil else{break}
                    latest=tail(name)
                }
                return .init(state:.accepted,summary:"消息已出现在 Grok 对话里，暂未核实回复")
            }
            if let (current,button)=find(name),content(current)==text,ready(button) {
                return Delivery(state:.pending,summary:"草稿仍在 Grok，未确认发出。核对后可再试一次",retryClick:!click)
            }
            return .unclear(triggered ? "未见新消息，结果未知。请核对 Grok，勿重复发送" : "无法确认发送操作，请先核对 Grok")
        }
        return .fail("未发现可用的发送按钮，未发送。请核对 Grok 草稿")
    }
}

// Only communicate with a child process over private stdin/stdout pipes.
// No service binds a port and no prompt or output is written to our own logs.
final class CodexReply {
    typealias Object=[String:Any]
    private let child=Process(), input=Pipe(), output=Pipe()
    private var bytes=Data(), index=0
    private var deadline=Date()
    private enum Failure:Error {case io,rejected,timeout}
    private func post(_ packet:Object) throws {
        try input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:packet)+Data([10]))
    }
    private func next() throws -> Object {
        let fd=output.fileHandleForReading.fileDescriptor
        while Date()<deadline {
            if let pos=bytes.firstIndex(of:10) {
                let line=bytes[..<pos]
                bytes.removeSubrange(...pos)
                if let data=try? JSONSerialization.jsonObject(with:line) as? Object {
                    if let id=data["id"],data["method"] != nil {
                        try post(["id":id,"error":["code":-32601,"message":"Not supported by Tide"]])
                        continue
                    }
                    return data
                }
                continue
            }
            var descriptor=pollfd(fd:fd,events:Int16(POLLIN),revents:0)
            if Darwin.poll(&descriptor,1,400)<=0 {continue}
            let part=output.fileHandleForReading.availableData
            guard !part.isEmpty,bytes.count<16_777_216 else {throw Failure.io}
            bytes.append(part)
        }
        throw Failure.timeout
    }
    private func request(_ method:String,_ params:Object) throws -> Object {
        index+=1
        try post(["id":index,"method":method,"params":params])
        while true {
            let x=try next()
            if x["id"] as? Int==index {
                guard let reply=x["result"] as? Object else {throw Failure.rejected}
                return reply
            }
        }
    }
    static func idle(_ id:String)->Bool {
        guard UUID(uuidString:id) != nil else{return false}
        let base=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let sql="SELECT status FROM thread_turns WHERE thread_id='"+id+"' ORDER BY rollout_ordinal DESC LIMIT 1"
        guard let state=LocalTasks.query(base.appendingPathComponent("thread_history_1.sqlite"),sql)?.first?.first else{return false}
        return ["completed","interrupted","failed"].contains(state)
    }
    func run(_ text:String,thread:String?, progress:@escaping (String)->Void = {_ in}) -> Delivery {
        if let id=thread, !Self.idle(id) {return .fail("任务运行中或状态未知，暂不并发写入")}
        let tool="/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        guard FileManager.default.isExecutableFile(atPath:tool) else {return .fail("未找到本机 Codex CLI")}
        child.executableURL=URL(fileURLWithPath:tool)
        child.arguments=["app-server","--stdio"]
        child.standardInput=input
        child.standardOutput=output
        child.standardError=FileHandle.nullDevice
        let folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Tide/Replies")
        child.currentDirectoryURL=folder
        var submitted=false
        defer {
            try? input.fileHandleForWriting.close()
            if child.isRunning {child.terminate()}
        }
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try child.run()
            deadline=Date().addingTimeInterval(30)
            _=try request("initialize",["clientInfo":["name":"tide_island","version":"2.1","title":"Tide"]])
            try post(["method":"initialized","params":Object()])
            var options:Object=["sandbox":"read-only","approvalPolicy":"never"]
            if let thread {options["threadId"]=thread;options["excludeTurns"]=true}
            else {options["cwd"]=folder.path}
            let initReply=try request(thread==nil ? "thread/start":"thread/resume",options)
            guard let chat=initReply["thread"] as? Object,let key=chat["id"] as? String, UUID(uuidString:key) != nil,
                  thread==nil || key==thread else{return .fail("会话编号不匹配，未发送")}
            if let thread,(!Self.idle(thread) || (chat["status"] as? Object)?["type"] as? String=="active") {
                return .fail("会话正在执行，未发送")
            }
            if text.isEmpty { return .init(state:.failed, summary:"已核对会话，未发送",thread:key) }
            submitted=true
            let result=try request("turn/start",["threadId":key,"input":[["type":"text","text":text]],"sandboxPolicy":["type":"readOnly","networkAccess":false] as Object,"approvalPolicy":"never"])
            guard let info=result["turn"] as? Object, let turnID=info["id"] as? String else {throw Failure.io}
            progress("Codex 已接收，正在等待回答…")
            deadline=Date().addingTimeInterval(180)
            var answer=""
            while true {
                let event=try next()
                guard let p=event["params"] as? Object,p["threadId"] as? String==key else {continue}
                if event["method"] as? String=="item/completed",p["turnId"] as? String==turnID,
                   let item=p["item"] as? Object,item["type"] as? String=="agentMessage",
                   let value=item["text"] as? String {answer=String(value.prefix(4000))}
                if event["method"] as? String=="turn/completed",let turn=p["turn"] as? Object,turn["id"] as? String==turnID {
                    let done=turn["status"] as? String=="completed"
                    return Delivery(state:.accepted,summary:done ? "Codex 已回复":"Codex 已接收，本轮未完成",answer:answer,thread:key)
                }
            }
        } catch {
            return submitted ? .unclear("提交后未收到完整回执，请先核对原会话") : .fail("未能连接 Codex 或恢复会话，未发送")
        }
    }
}
