// Test executable only: a disposable local directory and a synthetic SSH key.
import Foundation
import PDFKit

@main struct Checks {
    static func main() throws {
        let args = CommandLine.arguments
        let folder = URL(fileURLWithPath:args[1])
        guard FileManager.default.fileExists(atPath:folder.appendingPathComponent("test-only").path),
              folder != Vault.standard else { throw ReviewError("Use scripts/check.sh") }
        let paper = try Paper(URL(fileURLWithPath:args[2]))
        precondition(paper.document == "org.atlargelabs.reviewdesk-demo")
        precondition(paper.questions.map(\.id) == ["DEMO-01","DEMO-02","DEMO-03"])
        let q = paper.questions[0]
        precondition(q.prompt == "How many minutes are in two hours?")
        precondition(q.block == "Two hours contain $2\\times 60=120$ minutes.")
        precondition(!paper.questions[2].answered)
        for item in paper.questions {
            precondition(paper.audit(item.id,item.answered ? .pending : .open) != .claim)
            if item.answered { precondition(paper.audit(item.id,.verified) == .verified) }
        }
        print("Demo: three clickable IDs, exact formula and open question passed.")
        if args.count > 3 {
            let legacy = try Paper(URL(fileURLWithPath:args[3]))
            precondition(legacy.document == nil && !legacy.questions.isEmpty)
            for item in legacy.questions {
                precondition(legacy.audit(item.id,item.answered ? .pending : .open) != .claim)
            }
            print("Legacy FDL: \(legacy.questions.count) questions passed.")
        }
        let store = try Vault(root:folder,document:"test.review")
        let test = Question(document:"test.review",id:"TEST-99",prompt:"Test only?",block:"Yes.",answered:true)
        let changed = Question(document:"test.review",id:test.id,prompt:test.prompt,block:"No.",answered:true)
        let open = Question(document:"test.review",id:"TEST-01",prompt:"Unanswered?",block:"",answered:false)
        func expect(_ q: Question?, _ expected:Status) throws {
            let s = try store.status(q?.id ?? test.id,q)
            precondition(s == expected,"expected \(expected), got \(s)")
        }
        try expect(open,.open); try expect(test,.pending)
        do { try store.sign(open); fatalError("signed an open question") } catch is ReviewError {}
        try store.sign(test); try expect(test,.verified); try expect(nil,.removed)
        do { try store.sign(test); fatalError("replaced active receipt") } catch is ReviewError {}
        try expect(changed,.changed)
        // Same ID and answer in a different project must not inherit approval,
        // even if a receipt is manually copied across the two directories.
        let other = try Vault(root:folder, document:"test.other")
        var copied = test; copied.document = other.document
        let before = try other.status(copied.id,copied); precondition(before == .pending)
        try FileManager.default.createDirectory(at:other.active,withIntermediateDirectories:true)
        try FileManager.default.copyItem(at:store.sig(test.id),to:other.sig(test.id))
        let after = try other.status(copied.id,copied); precondition(after == .invalid)
        do { try store.sign(copied); fatalError("signed across scopes") } catch is ReviewError {}
        try Data("broken".utf8).write(to:store.sig(test.id)); try expect(test,.invalid)
        try store.withdraw(test.id,report:"Synthetic issue"); try expect(test,.withdrawn)
        let ids = try store.ids(); precondition(ids.isEmpty)
        try store.sign(test); try expect(test,.verified)
        let legacy = try Vault(root:folder)
        let item = Question(id:"TEST-99",prompt:"Is this a synthetic fixture?",block:"\\ResearchQuestion{TEST-99}{Is this a synthetic fixture?}{%\nYes, only for testing.\n}% TEST-99",answered:true)
        try legacy.sign(item)
        let status = try legacy.status(item.id,item); precondition(status == .verified)
        print("Disposable approval, audit, isolation, withdrawal and legacy checks passed.")
    }
}
