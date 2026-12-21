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
        // A shared folder beside the PDF: same key, signature and audit, but
        // the receipts are plain files that can be committed with the source.
        let beside = folder.appendingPathComponent("project/receipts")
        let open2 = try Vault(root:folder,document:"test.shared",receipts:beside)
        var portable = test; portable.document = "test.shared"
        let none0 = try open2.ids(); precondition(none0.isEmpty)
        try open2.sign(portable)
        let published = try String(contentsOf:beside.appendingPathComponent("TEST-99.pub"),encoding:.utf8)
        precondition(published == "ssh-ed25519 \(open2.encoded)\n" && open2.otherSigner(portable.id) == nil)
        precondition(FileManager.default.fileExists(atPath:beside.appendingPathComponent("TEST-99.sig").path))
        let packet = try Data(contentsOf:beside.appendingPathComponent("TEST-99.packet")); precondition(packet == portable.packet)
        let sharedStatus = try open2.status(portable.id,portable); precondition(sharedStatus == .verified)
        let privately = try Vault(root:folder,document:"test.shared")
        let privateStatus = try privately.status(portable.id,portable); precondition(privateStatus == .pending)
        // Another document using the same folder doesn't inherit or list it.
        let neighbour = try Vault(root:folder,document:"test.neighbour",receipts:beside)
        let listed = try neighbour.ids(); precondition(listed.isEmpty)
        var same = test; same.document = "test.neighbour"
        let borrowed = try neighbour.status(same.id,same); precondition(borrowed == .changed)
        do { try neighbour.sign(same); fatalError("replaced another document's receipt") } catch is ReviewError {}
        try open2.withdraw(portable.id,report:"Synthetic issue")
        let gone = try FileManager.default.contentsOfDirectory(atPath:beside.path); precondition(gone.isEmpty)
        let withdrawn = try open2.status(portable.id,portable); precondition(withdrawn == .withdrawn)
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
        // A collaborator's receipt in a shared folder: checked with the public
        // key saved beside it, reported with that key's fingerprint, never as
        // this reviewer's own approval.
        let team = folder.appendingPathComponent("team/receipts")
        let author = try Vault(root:personal.root,document:paper.document,receipts:team)
        let reader = try Vault(root:work.root,document:paper.document,receipts:team)
        try author.sign(q)
        let mine = try author.status(q.id,q); precondition(mine == .verified)
        let theirs = try reader.status(q.id,q); precondition(theirs == .other)
        precondition(reader.otherSigner(q.id)?.fingerprint == author.fingerprint)
        precondition(paper.audit(q.id,.other) == .other)
        do { try reader.sign(q); fatalError("replaced a collaborator's receipt") } catch is ReviewError {}
        do { try reader.withdraw(q.id,report:"Synthetic"); fatalError("withdrew a collaborator's receipt") } catch is ReviewError {}
        var edited = q; edited = Question(document:q.document,id:q.id,prompt:q.prompt,block:"Edited.",answered:true)
        let stale = try reader.status(q.id,edited); precondition(stale == .changed)
        // A public key that didn't make the signature proves nothing.
        let saved = try Data(contentsOf:author.pub(q.id))
        for forged in ["ssh-ed25519 \(reader.encoded)\n","ssh-ed25519 \(store.encoded)\n","not a key\n"] {
            try Data(forged.utf8).write(to:author.pub(q.id))
            let s = try reader.status(q.id,q); precondition(s == .invalid,"accepted \(forged)")
        }
        try FileManager.default.removeItem(at:author.pub(q.id))
        let missing = try reader.status(q.id,q); precondition(missing == .invalid)
        try saved.write(to:author.pub(q.id))
        let restored = try reader.status(q.id,q); precondition(restored == .other)
        print("Published signer keys and collaborator receipts passed.")
        print("Encrypted key creation, activation, pinned identities and isolated approvals passed.")
    }
}
