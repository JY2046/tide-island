import AppKit

@main struct LiveTests {
    static func main() async throws {
        _=NSApplication.shared
        let demo=TimedText("[offset:100]\n[00:01.00][00:12.50]海面\n[00:05.5]月光\n[00:08:10]潮汐")
        precondition(demo.lines.count==4)
        precondition(demo.at(0,title:"").line.isEmpty)
        precondition(demo.at(5.41,title:"").line=="月光")
        precondition(demo.at(8.3,title:"").next=="海面")
        precondition(demo.at(12.5,title:"").previous=="潮汐")
        let rows:[LyricReader.Line]=[
            .init(text:"星",x:0.5,y:0.15,contrast:190,height:0.036),
            .init(text:"乐队",x:0.5,y:0.2,contrast:140,height:0.023),
            .init(text:"上一句",x:0.51,y:0.42,contrast:88,height:0.023),
            .init(text:"本句",x:0.48,y:0.535,contrast:192,height:0.035),
            .init(text:"翻译",x:0.49,y:0.575,contrast:126,height:0.020),
            .init(text:"下一句",x:0.49,y:0.685,contrast:87,height:0.023)]
        let v=LyricReader.parse(rows)!
        precondition(v.title=="星" && v.line=="本句" && v.previous=="上一句" && v.next=="下一句")
        precondition(LyricReader.parse(Array(rows.dropFirst(2)))==nil)
        precondition(Desktop.bot("松鼠, 未读动态").attention && !Desktop.bot("松鼠, 未读动态").active)
        precondition(Desktop.bot("云朵, 思考中").active)
        precondition(!Desktop.bot("云朵").active)
        let intro=Array(rows.prefix(2))+[LyricReader.Line(text:"待唱",x:0.5,y:0.67,contrast:91,height:0.04)]
        precondition(LyricReader.parse(intro)?.line=="")
        var gate=LyricGate()
        let old=gate.generation
        let now=Date()
        gate.reset(after:v.title,now:now)
        precondition(!gate.accept(v,from:old,now:now))
        precondition(!gate.accept(v,from:gate.generation,now:now))
        precondition(gate.accept(Verse(title:"新曲"),from:gate.generation,now:now))
        precondition(!gate.accept(v,from:old,now:now))
        let song=MusicTrack(title:"潮汐",artist:"云 / 海",duration:202.1,elapsedTimeNow:5,
                            playing:true,playbackRate:1,processIdentifier:42,bundleIdentifier:Desktop.music,album:"月",sampled:now)
        precondition(song.position(now.addingTimeInterval(3))==8)
        precondition(song.position(now.addingTimeInterval(250))==song.duration)
        let paused=MusicTrack(title:"潮汐",artist:"云 / 海",duration:202.1,elapsedTimeNow:5,
                              playing:false,playbackRate:0,processIdentifier:42,bundleIdentifier:Desktop.music,album:"月",sampled:now)
        precondition(paused.key==song.key && paused.position(now.addingTimeInterval(10))==5)
        let artists=[CloudLyrics.Artist(name:"云"),CloudLyrics.Artist(name:"海")]
        let right=CloudLyrics.Song(id:1,name:"潮汐",duration:202000,artists:artists,album:.init(name:"月"))
        let wrong=CloudLyrics.Song(id:2,name:"潮汐",duration:220000,artists:artists)
        let other=CloudLyrics.Song(id:3,name:"潮汐",duration:202000,artists:[.init(name:"风")])
        let album=CloudLyrics.Song(id:4,name:"潮汐",duration:202000,artists:artists,album:.init(name:"星"))
        precondition(CloudLyrics.match(song,[wrong,other])==nil)
        precondition(CloudLyrics.match(song,[album,right,wrong])==1)
        precondition(CloudLyrics.match(song,[right,right])==nil)
        precondition(CloudLyrics.match(song,[right])==1)
        print("PASS  playback clock, pause, duration, artist, album and ambiguous matches")
        var roster=BotRoster()
        let list=[Desktop.bot("夜"),Desktop.bot("云, 未读动态"),Desktop.bot("星, 月, 工作中")]
        precondition(roster.update(list,pid:7,loggedIn:true,now:now).map{$0.name}==["星, 月","云","夜"])
        let stale=roster.update([],pid:7,loggedIn:true,now:now.addingTimeInterval(2))
        precondition(stale.count==3 && stale.allSatisfy{!$0.active && !$0.attention && $0.state=="重连中"})
        precondition(roster.update([],pid:7,loggedIn:true,now:now.addingTimeInterval(21)).isEmpty)
        _=roster.update(list,pid:7,loggedIn:true)
        precondition(roster.update([],pid:8,loggedIn:true).isEmpty)
        precondition(roster.update(list,pid:8,loggedIn:false).isEmpty)
        precondition(Meter.rate(1048576)=="1.0 MB/s")
        print("PASS  stale frames, roster, timed lyrics, line selection, sidebar markers and traffic units")
        if CommandLine.arguments.contains("--live") {
            let a=LocalTasks.codex()
            let b=Desktop.bots()
            print("Availability only",a != nil,"active",a?.filter(\.active).count ?? -1,"bots",b.count,"unread",b.filter{$0.0.attention}.count,"player controls",Desktop.player() != nil)
            if CGPreflightScreenCaptureAccess() {
                let sample=try await LyricReader.read()
                print("NetEase recognition: title",sample?.title.isEmpty==false,"line",sample?.line.isEmpty==false)
            }
        }
    }
}
