import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// Only same-document destinations and URL callbacks are needed. Ignore remote
// file links, launch actions and other document-supplied commands.
final class ReviewPDFView: PDFView {
    override func perform(_ action: PDFAction) {
        if action is PDFActionGoTo || action is PDFActionURL { super.perform(action) }
    }
}

@MainActor final class Desk: NSObject, ObservableObject, @preconcurrency PDFViewDelegate {
    let viewer = ReviewPDFView()
    @Published var paper: Paper?
    @Published var statuses = [String:Status]()
    @Published var selected = ""
    @Published var filter = "All"
    @Published var note = ""
    @Published var message = ""
    @Published var error: String?
    @Published private(set) var keyChoices = [ReviewerKey]()
    @Published private(set) var activeKey: ReviewerKey?
    @Published private(set) var receiptLocation = ReceiptLocation.besidePDF
    private let reviewerKeys: ReviewerKeys
    private let receiptLocations: ReceiptLocations
    var vault: Vault?
    var stored = Set<String>()
    var questions = [String:Question]()
    var order = [String]()
    var current: Question? { questions[selected] }
    var problems: [String] { order.filter { statuses[$0]?.problem == true } }
    init(reviewerKeys: ReviewerKeys = ReviewerKeys(root:Vault.standard), settings: UserDefaults = .standard) {
        self.reviewerKeys = reviewerKeys
        receiptLocations = ReceiptLocations(defaults:settings)
        super.init()
        // Require the URL callback, not an unrelated Swift method with similar labels.
        precondition(responds(to:#selector(PDFViewDelegate.pdfViewWillClick(onLink:with:))))
        viewer.delegate = self
        viewer.autoScales = true
        viewer.displayMode = .singlePageContinuous
        refresh()
    }
    func open(_ url: URL) {
        do {
            let doc = try Paper(url)
            paper = doc; viewer.document = doc.pdf
            questions = Dictionary(uniqueKeysWithValues:doc.questions.map { ($0.id,$0) })
            selected = ""; note = ""; message = ""; filter = "All"
            refresh()
            if let first = problems.first ?? order.first(where:{statuses[$0] == .pending}) ?? order.first {
                select(first)
            }
        } catch { self.error = error.localizedDescription }
    }
    func refresh() {
        vault = nil; stored = []; activeKey = nil
        // A withdrawn or other key's leftover receipt can drop out of the list.
        defer { if !order.contains(selected) { selected = ""; note = "" } }
        let items = paper?.questions ?? []
        order = items.map(\.id)
        statuses = Dictionary(uniqueKeysWithValues:items.map { q in
            (q.id,paper?.audit(q.id,q.answered ? .pending : .open) ?? .open)
        })
        receiptLocation = paper?.document.map(receiptLocations.location) ?? .privateFolder
        do {
            keyChoices = try reviewerKeys.list()
            activeKey = try reviewerKeys.active(in:keyChoices)
            guard let activeKey, let paper else { return }
            let store = try Vault(root:activeKey.root,document:paper.document,receipts:receiptLocations.folder(for:paper))
            let files = try store.ids()
            let ids = order + files.filter { questions[$0] == nil }
            var audit = [String:Status]()
            for id in ids { audit[id] = paper.audit(id,try store.status(id,questions[id])) }
            vault = store; statuses = audit; stored = Set(files); order = ids
        } catch { self.error = "Cannot load reviewer state. " + error.localizedDescription }
    }
    func useReviewerKey(_ id: String?) {
        do {
            try reviewerKeys.select(id)
            if activeKey?.id != id { note = "" }
            message = ""; filter = "All"
            refresh()
            if !order.contains(selected) { select(problems.first ?? order.first ?? "") }
        } catch { self.error = error.localizedDescription }
    }
    func useReceipts(_ location: ReceiptLocation) {
        guard let document = paper?.document else { return }
        receiptLocations.set(location,for:document)
        note = ""; message = ""; filter = "All"
        refresh()
        if !order.contains(selected) { select(problems.first ?? order.first ?? "") }
    }
    func chooseReceiptsFolder() {
        guard paper?.document != nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.message = "Choose the folder for this document's receipts."
        panel.prompt = "Use Folder"
        if panel.runModal() == .OK, let url = panel.url { useReceipts(.folder(url)) }
    }
    func showReceipts() {
        guard let folder = vault?.active, FileManager.default.fileExists(atPath:folder.path) else {
            message = "No receipts have been saved for this document yet."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
    func createReviewerKey() {
        let fm = FileManager.default
        if reviewerKeys.root == Vault.standard, !fm.fileExists(atPath:reviewerKeys.root.path),
           fm.fileExists(atPath:fm.homeDirectoryForCurrentUser.appendingPathComponent(".fdl-review").path) {
            error = "An original FDL identity exists. Follow the Upgrading instructions in the ReviewDesk README before creating another key."
            return
        }
        let (alert,name,passphrase,confirm) = Self.keyForm()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let secret = passphrase.stringValue, repeated = confirm.stringValue
        passphrase.stringValue = ""; confirm.stringValue = ""
        guard secret == repeated else { error = "The passphrases don't match. No key was added."; return }
        do {
            let key = try reviewerKeys.create(name:name.stringValue,passphrase:secret)
            useReviewerKey(key.id)
            if activeKey == key { showReviewerFingerprint() }
            else { refresh(); error = "The key was created but couldn't be activated. Choose it from the Reviewer Keys menu." }
        } catch { self.error = error.localizedDescription }
    }
    // An accessory view is laid out by its frame. Stack alignment can't size
    // these fields, so pin each width or they collapse to nothing.
    static func keyForm() -> (alert: NSAlert, name: NSTextField, passphrase: NSSecureTextField, confirm: NSSecureTextField) {
        let alert = NSAlert()
        alert.messageText = "Create a reviewer key"
        alert.informativeText = "Choose a new, nonempty passphrase for this dedicated key. Don't use your Mac password or Git credentials."
        let name = NSTextField(), passphrase = NSSecureTextField(), confirm = NSSecureTextField()
        name.placeholderString = "Key name (e.g. Personal)"
        passphrase.placeholderString = "New passphrase"
        confirm.placeholderString = "Repeat passphrase"
        name.setAccessibilityLabel("Reviewer key name")
        passphrase.setAccessibilityLabel("New passphrase")
        confirm.setAccessibilityLabel("Repeat passphrase")
        let fields = NSStackView(views:[name,passphrase,confirm])
        fields.orientation = .vertical; fields.alignment = .leading; fields.spacing = 8
        for field in [name,passphrase,confirm] {
            field.widthAnchor.constraint(equalToConstant:320).isActive = true
        }
        fields.setFrameSize(fields.fittingSize)
        alert.accessoryView = fields
        alert.addButton(withTitle:"Create Key"); alert.addButton(withTitle:"Cancel")
        name.nextKeyView = passphrase; passphrase.nextKeyView = confirm; confirm.nextKeyView = name
        alert.window.initialFirstResponder = name
        return (alert,name,passphrase,confirm)
    }
    func showReviewerFingerprint() {
        guard let activeKey else { return }
        do {
            let fingerprint = try Vault(root:activeKey.root).fingerprint
            let alert = NSAlert()
            alert.messageText = "Reviewer key: \(activeKey.name)"
            alert.informativeText = "\(fingerprint)\n\nKeep a separate record of this public fingerprint and securely back up your private ~/.reviewdesk/ folder."
            alert.addButton(withTitle:"Done"); alert.addButton(withTitle:"Copy Fingerprint")
            if alert.runModal() == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(fingerprint,forType:.string)
            }
        } catch { self.error = error.localizedDescription }
    }
    func select(_ id: String) {
        guard order.contains(id) else { return }
        if selected != id { note = ""; message = "" }
        selected = id
        if let paper, let i = paper.pages[id], let page = paper.pdf.page(at:i),
           let badge = page.annotations.first(where: { ($0.action as? PDFActionURL)?.url?.absoluteString == paper.linkPrefix+id }) {
            viewer.go(to:badge.bounds.insetBy(dx:-12,dy:-30), on:page)
        }
    }
    // The PDF can navigate to a question, never sign, withdraw, open a site or run code.
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        let link = url.absoluteString
        if let prefix = paper?.linkPrefix, link.hasPrefix(prefix) { filter = "All"; select(String(link.dropFirst(prefix.count))) }
        else { message = "External link not opened. Use Preview for external references." }
    }
    func issue(_ id:String) -> String {
        let hash = questions[id].map { digest($0.packet) } ?? "not in this PDF"
        let file = vault.map { $0.sig(id) }
        let receipt = file.flatMap { try? Data(contentsOf:$0) }.map(digest) ?? "none"
        return """
        ReviewDesk issue: \(paper?.title ?? "unknown") / \(id) · \(statuses[id]?.rawValue ?? "unchecked")
        Page: \(paper?.pages[id].map { String($0+1) } ?? "not present")
        PDF SHA256: \(paper?.hash ?? "unknown")
        Current block packet SHA256: \(hash)
        Receipt SHA256: \(receipt)
        \(selected == id && !note.isEmpty ? note : "Please check this section and its approval history.")
        """
    }
    func copy(_ ids: [String]) {
        let report = ids.map(issue).joined(separator:"\n\n")
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(report,forType:.string)
        message = "Copied \(ids.count) issue(s). Paste into the project conversation. Nothing was sent."
    }
    func confirm(_ title:String, _ detail:String, _ action:String) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = detail
        a.addButton(withTitle:"Cancel"); a.addButton(withTitle:action)
        return a.runModal() == .alertSecondButtonReturn
    }
    func approve() {
        guard let q = current, let vault, let paper else { return }
        guard confirm("Approve \(q.id)?", "Sign only the displayed source packet, not the PDF or external evidence.\n\nPacket SHA256: \(digest(q.packet))\n\nReceipt folder: \(vault.active.path)\n\nKey: \(activeKey?.name ?? "Reviewer key")\n\(vault.fingerprint)","Sign answer") else { return }
        guard self.paper?.hash == paper.hash, selected == q.id, self.vault?.active == vault.active,
              self.vault?.root == vault.root, self.vault?.fingerprint == vault.fingerprint else { return }
        do {
            try vault.sign(q); refresh()
            if statuses[q.id] == .verified { message = "Signature saved and verified for \(q.id)." }
        } catch { self.error = error.localizedDescription; refresh() }
    }
    func withdraw() {
        let id = selected, original = paper?.hash
        guard let vault, confirm("Withdraw \(id) locally?", "Move the receipt, original packet and issue report to private history. Copies elsewhere are not revoked. The issue is copied for you to share.","Withdraw & copy") else { return }
        guard selected == id, let qhash = paper?.hash, qhash == original, self.vault?.active == vault.active,
              self.vault?.root == vault.root, self.vault?.fingerprint == vault.fingerprint else { return }
        do {
            let report = "Reviewer withdrew this approval locally. Do not rely on previous copies.\n" + issue(id)
            try vault.withdraw(id,report:report)
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(report,forType:.string)
            refresh(); message = "Archived \(id) locally. Issue copied; notify anyone holding an earlier approval."
        } catch { self.error = error.localizedDescription; refresh() }
    }
}

struct Reader: NSViewRepresentable {
    let viewer: PDFView
    func makeNSView(context:Context) -> PDFView { viewer }
    func updateNSView(_ view:PDFView,context:Context) {}
}

struct DeskView: View {
    @ObservedObject var desk: Desk
    func choose() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK, let url = panel.url { desk.open(url) }
    }
    var paperTitle: String { desk.paper?.title ?? "ReviewDesk" }
    var visible: [String] {
        desk.order.filter { id in
            let state = desk.statuses[id]
            switch desk.filter {
            case "Issues": return state?.problem == true
            case "Review": return state == .pending || state == .withdrawn
            case "Verified": return state == .verified
            default: return true
            }
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Button("Open PDF…", action:choose).keyboardShortcut("o")
                if let paper = desk.paper {
                    Text("\(paper.questions.count) questions · \(desk.statuses.values.filter{$0 == .verified}.count) verified · \(desk.problems.count) issues")
                    Spacer()
                    Button("−") { desk.viewer.zoomOut(nil) }
                    Button("+") { desk.viewer.zoomIn(nil) }
                    Button("Audit") {
                        desk.refresh(); desk.filter = "Issues"
                        if let first = desk.problems.first { desk.select(first) }
                        else if desk.vault != nil { desk.message = "No conflicts detected. Review the Verified list for accidental approvals." }
                    }
                    Button("Copy issues") { desk.copy(desk.problems) }.disabled(desk.problems.isEmpty)
                }
            }.padding(12)
            Divider()
            if desk.paper == nil {
                Spacer()
                Image(systemName:"doc.text.magnifyingglass").font(.system(size:48)).foregroundStyle(.teal)
                Text("ReviewDesk").font(.largeTitle.bold())
                Text("Open a ReviewDesk PDF. Select an ID, read the exact source and choose whether to sign.").padding()
                Button("Choose report…",action:choose).buttonStyle(.borderedProminent)
                Spacer()
            } else {
                HSplitView {
                    Reader(viewer:desk.viewer).frame(minWidth:420,idealWidth:680)
                    VStack(alignment:.leading,spacing:10) {
                        Text(paperTitle).font(.headline).textSelection(.enabled)
                        if let key = desk.activeKey, desk.vault != nil {
                            Text("Reviewer key: \(key.name)").foregroundStyle(.secondary)
                            if let folder = desk.vault?.active {
                                Text("Receipts: \((folder.path as NSString).abbreviatingWithTildeInPath)")
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        } else {
                            Text("Read-only · choose or create a key in Reviewer Keys").foregroundStyle(.secondary)
                        }
                        Picker("Filter",selection:$desk.filter) {
                            ForEach(["All","Review","Verified","Issues"],id:\.self) { Text($0) }
                        }.labelsHidden().pickerStyle(.segmented)
                        if visible.isEmpty { Text("No matching items.").foregroundStyle(.secondary) }
                        else {
                            Menu("Jump to question (\(visible.count))") {
                                ForEach(visible,id:\.self) { id in
                                    Button("\(id) · \(desk.statuses[id]?.rawValue ?? "Unchecked")") { desk.select(id) }
                                }
                            }
                        }
                        if !desk.selected.isEmpty {
                            detail.id(desk.selected)
                        }
                        Spacer(minLength:0)
                        if !desk.message.isEmpty { Text(desk.message).font(.callout).foregroundStyle(.secondary) }
                    }.padding().frame(minWidth:340,idealWidth:420,maxWidth:650)
                }
            }
        }.frame(minWidth:880,minHeight:610)
        .onOpenURL { url in if url.isFileURL { desk.open(url) } }
        .alert("ReviewDesk",isPresented:Binding(get:{desk.error != nil},set:{if !$0 {desk.error=nil}})) {
            Button("OK") { desk.error=nil }
        } message: { Text(desk.error ?? "") }
    }
    @ViewBuilder var detail: some View {
        let id = desk.selected
        let state = desk.statuses[id]
        let q = desk.current
        HStack {
            Text(id).font(.title2.bold())
            Spacer()
            Text(state?.rawValue ?? "Unchecked").bold().foregroundStyle(state?.problem == true ? Color.red : Color.teal)
        }
        if state == .changed { Text("A valid receipt matches an older packet, not this one.") }
        if state == .invalid { Text("Missing, invalid or mismatched receipt. Check your key and the original report.") }
        if state == .claim { Text("The printed badge does not match the local evidence or could not be read. Compare the PDF with the source before proceeding.") }
        if state == .other {
            Text("A valid signature for this exact packet by another key:\n\(desk.vault?.otherSigner(id)?.fingerprint ?? "unknown")\nThat key was read from the receipts folder and is not authenticated. Compare the fingerprint with the reviewer's own record before relying on it.")
                .textSelection(.enabled)
        }
        if state == .removed { Text("A local receipt has no corresponding ID in this PDF.") }
        Text(q?.answered == true ? "Exact text for signature · compare to the PDF" : "No signable answer in this PDF").font(.headline)
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                if let q {
                    Text(verbatim:q.answered ? String(decoding:q.packet,as:UTF8.self) : q.prompt)
                }
                if state?.problem == true, let store = desk.vault,
                    let old = try? String(contentsOf:store.snapshot(id),encoding:.utf8) {
                    Text("Previous local packet").font(.headline)
                    Text(verbatim:old)
                }
            }.font(.system(.body,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)
        }.background(Color(nsColor:.textBackgroundColor)).cornerRadius(6)
        if desk.vault != nil && q?.answered == true && (state == .pending || state == .withdrawn) {
            Button("Review & sign \(id)…") { desk.approve() }.buttonStyle(.borderedProminent)
        }
        Divider()
        TextField("What looks wrong? (optional)",text:$desk.note,axis:.vertical).lineLimit(1...4)
        HStack {
            Button("Copy issue") { desk.copy([id]) }
            // Only the signer withdraws an approval; don't archive a collaborator's.
            if desk.stored.contains(id), state != .other {
                Button("Withdraw & copy…") { desk.withdraw() }
            }
        }
        Text("Local only. A valid signature can still be a mistake. Copy an issue or withdraw it here.").font(.caption).foregroundStyle(.secondary)
    }
}

// Toggles give native menu checkmarks. An SF Symbol in a menu item's label
// isn't drawn, which left the active key unmarked.
struct ReviewerKeyCommands: View {
    @ObservedObject var desk: Desk
    var body: some View {
        Button("Create Reviewer Key…") { desk.createReviewerKey() }
        Menu("Active Reviewer Key") {
            Toggle("Read Only",isOn:Binding(get:{ desk.activeKey == nil },set:{ _ in desk.useReviewerKey(nil) }))
            if !desk.keyChoices.isEmpty { Divider() }
            ForEach(desk.keyChoices) { key in
                Toggle(isOn:Binding(get:{ key.id == desk.activeKey?.id },set:{ _ in desk.useReviewerKey(key.id) })) {
                    Text(verbatim:key.name)
                }
            }
        }
        Button("Show Active Key Fingerprint…") { desk.showReviewerFingerprint() }
            .disabled(desk.activeKey == nil)
    }
}

struct ReceiptCommands: View {
    @ObservedObject var desk: Desk
    var custom: URL? { if case .folder(let url) = desk.receiptLocation { return url } else { return nil } }
    var body: some View {
        Group {
            Toggle("Next to the PDF",isOn:Binding(get:{ desk.receiptLocation == .besidePDF },set:{ _ in desk.useReceipts(.besidePDF) }))
            Toggle("Private Key Folder",isOn:Binding(get:{ desk.receiptLocation == .privateFolder },set:{ _ in desk.useReceipts(.privateFolder) }))
            if let custom {
                Toggle(isOn:Binding(get:{ true },set:{ _ in })) { Text(verbatim:custom.lastPathComponent) }
            }
            Button("Choose Folder…") { desk.chooseReceiptsFolder() }
        }.disabled(desk.paper?.document == nil)
        Divider()
        Button("Show Receipts in Finder") { desk.showReceipts() }.disabled(desk.vault == nil)
    }
}

#if !REVIEWDESK_TEST
@main struct ReviewDeskApp: App {
    @StateObject private var desk = Desk()
    var body: some Scene {
        Window("ReviewDesk",id:"review") { DeskView(desk:desk) }.defaultSize(width:1150,height:840)
            .commands {
                CommandMenu("Reviewer Keys") { ReviewerKeyCommands(desk:desk) }
                CommandMenu("Receipts") { ReceiptCommands(desk:desk) }
            }
    }
}
#endif
