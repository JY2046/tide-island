import SwiftUI
import UniformTypeIdentifiers
import Carbon.HIToolbox

struct IslandRoot: View {
    @ObservedObject var island: Island
    var body: some View {
        Shell(island).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
    }
}

final class IslandHost: NSHostingView<IslandRoot> {
    var model: Island { rootView.island }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func enableDrops() { registerForDraggedTypes([.fileURL]) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !model.tray.running, sender.draggingPasteboard.canReadObject(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) else { return [] }
        model.target = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { model.target ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { model.target = false }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { model.target }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { model.drop(sender.draggingPasteboard) }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.target = false }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            let actions = ["a":"selectAll:", "c":"copy:", "x":"cut:", "v":"paste:", "z":"undo:"]
            if let action = actions[event.charactersIgnoringModifiers ?? ""], let editor = firstResponder as? NSTextView {
                return editor.tryToPerform(NSSelectorFromString(action), with:nil)
            }
            if event.charactersIgnoringModifiers == "q" { NSApp.terminate(nil); return true }
        }
        return super.performKeyEquivalent(with:event)
    }
}

final class AppController: NSObject, NSApplicationDelegate {
    var connection:NSWindow?
    var panel: IslandPanel!
    var island: Island!
    var host: IslandHost!
    var poll: Timer?
    var outside: Any?
    var keys: Any?
    var hotKey: EventHotKeyRef?
    var choosing = false
    var pending: DispatchWorkItem?
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEMO
        if CommandLine.arguments.contains("--demo") { startDemo(); return }
        #endif
        let folder = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask)[0].appendingPathComponent("Tide",isDirectory:true)
        island = Island(.general, folder:folder)
        panel = IslandPanel(contentRect:.zero, styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+3)
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.animationBehavior = .none
        island.resize = { [weak self] in self?.place($0) }
        island.choose = { [weak self] in self?.selectFiles() }
        island.hub.collapse = { [weak self] in self?.island.close() }
        island.hub.resize = { [weak self] in
            guard let self, !self.island.expanded else {return}
            self.place(false,immediate:true)
        }
        island.hub.chooseLRC = { [weak self] in self?.selectLyrics() }
        #if DEMO
        if CommandLine.arguments.contains("--panel-test") {island.active = .clipboard}
        else {island.hub.start()}
        #else
        island.hub.start()
        #endif
        island.hub.setup = { [weak self] in self?.island.close();self?.connections() }
        installShortcut()
        installHost()
        panel.contentView = host
        refresh()
        panel.orderFrontRegardless()
        if CommandLine.arguments.contains("--setup") {connections()}
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
            guard let self, self.island.expanded, !self.island.pinned, !self.choosing else { return }
            self.island.close()
        }
        keys = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if let self, event.window === self.panel, event.keyCode == 53 {
                self.island.close()
                return nil
            }
            return event
        }
        poll = Timer.scheduledTimer(withTimeInterval:0.45,repeats:true) { [weak self] _ in self?.island.history.poll() }
        poll?.tolerance = 0.09
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        #if DEMO
        if CommandLine.arguments.contains("--panel-test") { testPanel() }
        #endif
    }
    func installHost() {
        host = IslandHost(rootView:IslandRoot(island:island))
        host.sizingOptions = []
        host.enableDrops()
    }
    func installShortcut() {
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard), eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _,_,ctx in
            guard let ctx else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<AppController>.fromOpaque(ctx).takeUnretainedValue()
            if !app.choosing { app.island.toggle() }
            return noErr
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),nil)
        let id = EventHotKeyID(signature:0x54494445,id:1)
        island.shortcut = status == noErr && RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),id,GetApplicationEventTarget(),0,&hotKey) == noErr
    }
    @objc func refresh() {
        guard let screen = NSScreen.screens.first else { return }
        island.metrics = Metrics(screen)
        place(island.expanded,immediate:true)
    }
    func place(_ open: Bool, immediate: Bool = false) {
        guard let screen = NSScreen.screens.first else { return }
        pending?.cancel()
        let m = island.metrics
        let size = open ? m.open : island.foldedSize
        let y = m.attached ? screen.frame.maxY : screen.visibleFrame.maxY - 6
        let frame = NSRect(x:screen.frame.midX-size.width/2,y:y-size.height,width:size.width,height:size.height)
        let action = DispatchWorkItem { [weak self] in
            self?.panel.setFrame(frame,display:true)
            self?.panel.hasShadow = open
            self?.panel.invalidateShadow()
        }
        if open || immediate { action.perform() }
        else { pending = action; DispatchQueue.main.asyncAfter(deadline:.now()+0.29,execute:action) }
        if open { panel.makeKeyAndOrderFront(nil) }
        else if panel.isKeyWindow { panel.resignKey() }
    }
    func selectLyrics() {
        guard !choosing else{return}
        choosing=true
        defer {choosing=false}
        let dialog=NSOpenPanel()
        dialog.allowedContentTypes=[UTType(filenameExtension:"lrc") ?? .plainText,.plainText]
        dialog.level = .popUpMenu
        if dialog.runModal() == .OK,let file=dialog.url {island.hub.load(file)}
        island.open(.music)
    }
    func selectFiles() {
        guard !choosing else { return }
        choosing = true
        defer { choosing = false }
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = true
        dialog.prompt = "加入中转区"
        dialog.level = .popUpMenu
        if dialog.runModal() == .OK { island.tray.add(dialog.urls) }
        island.open(.files)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        island.open()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        poll?.invalidate()
    }
}
