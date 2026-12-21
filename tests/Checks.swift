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

        let keys = ReviewerKeys(root:folder)
        let original = try keys.active(in:keys.list())
        precondition(original?.id == ReviewerKey.originalID && original?.root == folder)
        let fresh = ReviewerKeys(root:folder.appendingPathComponent("fresh"))
        let freshActive = try fresh.active(in:fresh.list()); precondition(freshActive == nil)
        try fresh.select(nil)
        precondition(!FileManager.default.fileExists(atPath:fresh.root.path))
        let first = try fresh.create(name:"First",passphrase:"disposable-test-only")
        try fresh.select(first.id)
        let firstActive = try fresh.active(in:fresh.list()); precondition(firstActive == first)
        do {
            _ = try keys.create(name:"Empty passphrase",passphrase:"")
            fatalError("created a key with an empty passphrase")
        } catch is ReviewError {}
        let personal = try keys.create(name:"Personal",passphrase:"disposable-test-only")
        let work = try keys.create(name:"Work",passphrase:"disposable-test-only")
        let list = try keys.list()
        precondition(list.count == 3 && list.contains(personal) && list.contains(work), "Listed \(list), created \(personal) and \(work)")
        do {
            _ = try keys.create(name:" personal ",passphrase:"disposable-test-only")
            fatalError("accepted an ambiguous key name")
        } catch is ReviewError {}
        let own = try Vault(root:personal.root,document:paper.document)
        let separate = try Vault(root:work.root,document:paper.document)
        precondition(own.fingerprint != separate.fingerprint && own.fingerprint != store.fingerprint)
        let permissions = try FileManager.default.attributesOfItem(atPath:personal.root.path)[.posixPermissions] as? NSNumber
        precondition(permissions?.intValue == 0o700)
        do {
            try keys.select("../reviewer")
            fatalError("selected an arbitrary path")
        } catch is ReviewError {}
        let invalid = work.root.appendingPathComponent("fingerprint")
        try Data("invalid".utf8).write(to:invalid)
        do {
            try keys.select(work.id)
            fatalError("selected a key with a mismatched fingerprint")
        } catch is ReviewError {}
        try Data(separate.fingerprint.utf8).write(to:invalid)
        try keys.select(personal.id)
        let personalActive = try ReviewerKeys(root:folder).active(in:list); precondition(personalActive == personal)
        try own.sign(q)
        let ownStatus = try own.status(q.id,q); precondition(ownStatus == .verified)
        try keys.select(work.id)
        let workActive = try keys.active(in:list); precondition(workActive == work)
        let workStatus = try separate.status(q.id,q); precondition(workStatus == .pending)
        let legacyStatus = try legacy.status(item.id,item); precondition(legacyStatus == .verified)
        try keys.select(nil)
        let none = try keys.active(in:list); precondition(none == nil)
        try keys.select(ReviewerKey.originalID)
        let originalAgain = try keys.active(in:list); precondition(originalAgain == original)
        print("Encrypted key creation, activation, pinned identities and isolated approvals passed.")
    }
}
