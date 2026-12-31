import SwiftUI

struct ConnectionPanel:View {
    @ObservedObject var hub:Hub
    @State private var screen=CGPreflightScreenCaptureAccess()
    let close:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:19) {
            HStack {
                Wave()
                Text("潮汐岛连接设置").font(.system(size:19,weight:.semibold))
                Spacer()
                Text("2.4").foregroundStyle(dim)
            }
            accessRow("辅助功能","Grok Bot 侧栏和发送、网易云播放控制",hub.access) { hub.authorize() }
            accessRow("屏幕与系统音频录制","仅用于本机识别歌词页，时间轴模式无需录屏",screen) {
                if !CGRequestScreenCaptureAccess() {hub.settings("Privacy_ScreenCapture")}
                screen=CGPreflightScreenCaptureAccess()
            }
            Divider()
            HStack {
                Text("网易云歌词跟随").font(.headline)
                Spacer()
                Button(hub.sync ? "停止跟随" : "开启跟随") {hub.follow()}.disabled(!screen && !hub.cloud && !hub.sync)
            }
            Toggle("向网易云查询时间轴歌词",isOn:Binding(get:{hub.cloud},set:hub.setCloud)).toggleStyle(.switch)
            Text(hub.cloud ? "仅向网易云发送歌名、歌手和歌曲编号。关窗后仍可跟随，不会自动打开窗口。" : "仅本机识别。歌词页可置于其他窗口后方，隐藏或关窗后暂停识别。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text(hub.sync ? (hub.musicNote.isEmpty ? "正在跟随歌词" : hub.musicNote) : "歌词跟随已关闭").foregroundStyle(.secondary)
            HStack {
                Text("系统提示重启时，请退出并重新打开潮汐岛。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成",action:close).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:475)
        .onReceive(Timer.publish(every:1.3,on:.main,in:.common).autoconnect()) { _ in
            if !screen {screen=CGPreflightScreenCaptureAccess()}
        }
    }
    func accessRow(_ name:String,_ hint:String,_ enabled:Bool,_ action:@escaping ()->Void)->some View {
        HStack {
            VStack(alignment:.leading,spacing:6) {
                Text(name).font(.headline)
                Text(hint).font(.system(size:12)).foregroundStyle(.secondary)
            }
            Spacer()
            if enabled {Label("已允许",systemImage:"checkmark.circle.fill").foregroundStyle(.green)}
            else {Button("去开启",action:action).accessibilityLabel("开启"+name)}
        }
    }
}

extension AppController {
    func connections() {
        if connection == nil {
            let view=ConnectionPanel(hub:island.hub){[weak self] in self?.connection?.close()}
            let w=NSWindow(contentViewController:NSHostingController(rootView:view))
            w.isReleasedWhenClosed=false
            w.title="潮汐岛 · 权限与连接"
            w.styleMask=[.titled,.closable]
            w.center()
            connection=w
        }
        NSApp.activate(ignoringOtherApps:true)
        connection?.makeKeyAndOrderFront(nil)
    }
}
