import AppKit

/// One explicitly scoped Now Playing session. Never launch or activate a player.
struct MusicTrack: Decodable {
    let title:String, artist:String, duration:Double, elapsedTimeNow:Double
    let playing:Bool, playbackRate:Double, processIdentifier:Int32, bundleIdentifier:String
    var album:String?
    var sampled=Date()
    enum CodingKeys:String,CodingKey {
        case title,artist,duration,elapsedTimeNow,playing,playbackRate,processIdentifier,bundleIdentifier,album
    }
    var key:String { [title,artist,album ?? "",String(duration),String(processIdentifier)].joined(separator:"\u{1f}") }
    func position(_ now:Date)->Double {
        min(duration,max(0,elapsedTimeNow + (playing ? max(0,now.timeIntervalSince(sampled))*playbackRate : 0)))
    }
    static func read(pid:pid_t)->Self? {
        let paths=["/opt/homebrew/bin/media-control","/usr/local/bin/media-control"]
        guard let path=paths.first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{return nil}
        let task=Process(),pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:path)
        task.arguments=["get","--bundle-id="+Desktop.music,"--now","--no-artwork"]
        task.standardOutput=pipe
        task.standardError=FileHandle.nullDevice
        task.standardInput=FileHandle.nullDevice
        do {try task.run()} catch {return nil}
        DispatchQueue.global().asyncAfter(deadline:.now()+2) { if task.isRunning { task.terminate() } }
        let bytes=pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus==0,bytes.count<131072,
              let tracks=try? JSONDecoder().decode([Self].self,from:bytes) else{return nil}
        return tracks.first { $0.bundleIdentifier==Desktop.music && $0.processIdentifier==pid &&
            !$0.title.isEmpty && !$0.artist.isEmpty && $0.duration>0 && $0.elapsedTimeNow <= $0.duration+1 }
    }
}

private final class MusicRedirectPolicy:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

enum CloudLyrics {
    enum Result {case lyrics(TimedText),instrumental,missing,unavailable}
    struct Artist:Decodable {let name:String}
    struct Song:Decodable {
        let id:Int64,name:String,duration:Double,artists:[Artist]
        var album:Artist?
    }
    struct Search:Decodable {
        struct List:Decodable {let songs:[Song]?}
        let code:Int,result:List?
    }
    struct Detail:Decodable {
        struct Lines:Decodable {let lyric:String?}
        let code:Int,pureMusic:Bool?,nolyric:Bool?,lrc:Lines?
    }
    static func normalized(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .filter{!$0.isWhitespace}
    }
    static func match(_ track:MusicTrack,_ songs:[Song])->Int64? {
        let matches=songs.filter { song in
            guard normalized(song.name)==normalized(track.title),
                  abs(song.duration/1000-track.duration)<2.5,!song.artists.isEmpty else{return false}
            let names=song.artists.map{normalized($0.name)}
            let performer=normalized(track.artist)
            return ["/",",","&","、","，",";","·"].contains{names.joined(separator:$0)==performer}
                || (names.count>1 && names.first==performer && track.album != nil && track.album==song.album?.name)
        }
        if matches.count==1 {return matches.first?.id}
        guard let album=track.album,!album.isEmpty else{return nil}
        let exact=matches.filter{normalized($0.album?.name ?? "")==normalized(album)}
        return exact.count==1 ? exact.first?.id : nil
    }
    private static let session:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.urlCache=nil
        config.timeoutIntervalForRequest=6
        config.timeoutIntervalForResource=9
        return URLSession(configuration:config,delegate:MusicRedirectPolicy(),delegateQueue:nil)
    }()
    private static func request<T:Decodable>(_ path:String,_ parameters:[String:String],post:Bool=false) async throws -> T {
        try Task.checkCancellation()
        var parts=URLComponents()
        parts.scheme="https";parts.host="music.163.com";parts.path=path
        parts.queryItems=parameters.map{URLQueryItem(name:$0.key,value:$0.value)}
        let query=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        parts.percentEncodedQuery=post ? nil : query
        guard let url=parts.url else{throw URLError(.badURL)}
        var req=URLRequest(url:url)
        req.setValue("https://music.163.com/",forHTTPHeaderField:"Referer")
        req.setValue("TideIsland/2.4 (macOS)",forHTTPHeaderField:"User-Agent")
        if post {
            req.httpMethod="POST";req.httpBody=query?.data(using:.utf8)
            req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        }
        let (data,response)=try await session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode==200,data.count<=2000000 else{throw URLError(.badServerResponse)}
        return try JSONDecoder().decode(T.self,from:data)
    }
    static func fetch(_ track:MusicTrack) async -> Result {
        do {
            let search:Search=try await request("/api/search/get",["s":track.title+" "+track.artist,"type":"1","limit":"20","offset":"0"],post:true)
            guard search.code==200 else{return .unavailable}
            guard let id=match(track,search.result?.songs ?? []) else{return .missing}
            let detail:Detail=try await request("/api/song/lyric",["id":String(id),"lv":"-1","tv":"-1","kv":"-1"])
            guard detail.code==200 else{return .unavailable}
            if detail.pureMusic==true {return .instrumental}
            guard detail.nolyric != true,let raw=detail.lrc?.lyric,raw.utf8.count<256000 else{return .missing}
            let timeline=TimedText(raw)
            guard !timeline.lines.isEmpty else{return .missing}
            return .lyrics(timeline)
        } catch {return .unavailable}
    }
}

/// Main-queue state. A new track, skip or mode change invalidates every older response.
final class MusicTimeline {
    private(set) var track:MusicTrack?
    private var result:CloudLyrics.Result?
    private var retry=Date.distantPast
    private var generation=0
    private var task:Task<Void,Never>?
    func reset(){
        generation &+= 1
        task?.cancel();task=nil;track=nil;result=nil;retry = .distantPast
    }
    func update(_ current:MusicTrack) {
        if current.key != track?.key {reset()}
        track=current
        guard task==nil,Date()>=retry else{return}
        let token=generation
        retry = .distantFuture
        task=Task { @MainActor [weak self] in
            let value=await CloudLyrics.fetch(current)
            guard let self,token==self.generation,!Task.isCancelled else{return}
            self.task=nil
            self.result=value
            if case .unavailable=value {self.retry=Date().addingTimeInterval(45)}
        }
    }
    func display(_ now:Date)->(Verse,String)? {
        guard let track else{return nil}
        var verse=Verse(title:track.title,artist:track.artist)
        guard now.timeIntervalSince(track.sampled)<7 else{return (verse,"等待网易云更新进度")}
        switch result {
        case .lyrics(let lrc):
            verse=lrc.at(track.position(now),title:track.title)
            verse.artist=track.artist
            return (verse,track.playing ? "网易云时间轴 · 关窗后继续跟随" : "已暂停")
        case .instrumental:return (verse,"纯音乐")
        case .missing:return (verse,"未匹配到时间轴歌词")
        case .unavailable:return (verse,"暂时无法获取歌词，稍后自动重试")
        case nil:return (verse,"正在匹配网易云歌词…")
        }
    }
    var allowWindowFallback:Bool {
        switch result {case .missing,.unavailable:return true; default:return track==nil}
    }
}
