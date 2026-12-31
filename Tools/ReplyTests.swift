import AppKit
@main struct ReplyTests {
    static func main() {
        typealias G = GrokReply
        let old=[("prior","你 test"),("prev","ExampleBot OK")]
        let new=[("current","你 test"),("prev","ExampleBot OK")]
        let rows=[("reply","ExampleBot OK"),("current","你 test")]
        precondition(G.receipt([],baseline:old,text:"test")==nil)
        precondition(G.receipt(old,baseline:old,text:"test")==nil)
        precondition(G.receipt(new,baseline:old,text:"test")=="current")
        precondition(G.receipt(rows,baseline:old,text:"test")=="current")
        precondition(G.receipt(rows,baseline:old,text:"other")==nil)
        precondition(G.receipt([("new","ExampleBot test")],baseline:old,text:"test")==nil)
        precondition(G.answer(rows,receipt:"current",text:"test",name:"ExampleBot")=="OK")
        precondition(G.answer(rows,receipt:"prior",text:"test",name:"ExampleBot")==nil)
        precondition(G.answer(rows,receipt:"current",text:"different",name:"ExampleBot")==nil)
        precondition(G.answer(rows,receipt:"current",text:"test",name:"unrelated")==nil)
        precondition(G.initial(existing:"",text:"test",recovered:false) == .write)
        precondition(G.initial(existing:"test",text:"test",recovered:false) == .refuse)
        precondition(G.initial(existing:"different",text:"test",recovered:true) == .refuse)
        precondition(G.initial(existing:"",text:"test",recovered:true) == .refuse)
        precondition(G.initial(existing:"test",text:"test",recovered:true) == .resume)
        precondition(!CodexReply.idle("not-a-thread"))
        print("PASS  missing, stale, duplicate, mismatched and delayed receipts, draft recovery, changed target")
    }
}
