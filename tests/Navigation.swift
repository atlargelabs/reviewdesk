import SwiftUI
import PDFKit
@main struct Check {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath:CommandLine.arguments[1])
        precondition(FileManager.default.fileExists(atPath:folder.appendingPathComponent("test-only").path))
        let suite = "reviewdesk-test-" + UUID().uuidString
        let settings = UserDefaults(suiteName:suite)!
        defer { settings.removePersistentDomain(forName:suite) }
        let d = Desk(reviewerKeys:ReviewerKeys(root:folder),settings:settings)
        // Use a copy: by default receipts belong next to the PDF.
        let work = folder.appendingPathComponent("desk"), shared = work.appendingPathComponent("receipts")
        try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
        let path = work.appendingPathComponent("quickstart.pdf")
        try FileManager.default.copyItem(at:URL(fileURLWithPath:"examples/quickstart.pdf"),to:path)
        d.open(path)
        precondition(d.activeKey?.id == ReviewerKey.originalID)
        let personal = d.keyChoices.first { $0.name == "Personal" }!
        d.useReviewerKey(personal.id)
        precondition(d.receiptLocation == .besidePDF && d.vault?.active.path == shared.standardizedFileURL.path)
        precondition(d.statuses["DEMO-01"] == .pending && !FileManager.default.fileExists(atPath:shared.path))
        let elsewhere = folder.appendingPathComponent("chosen receipts")
        d.useReceipts(.folder(elsewhere))
        precondition(d.vault?.active.path == elsewhere.standardizedFileURL.path && d.statuses["DEMO-01"] == .pending)
        // The approval signed earlier with this key is in its private folder.
        d.useReceipts(.privateFolder)
        precondition(d.receiptLocation == .privateFolder && d.statuses["DEMO-01"] == .verified)
        precondition(d.vault?.root == personal.root)
        d.note = "Note about the active key's evidence"
        d.useReviewerKey(nil)
        precondition(d.vault == nil && d.statuses["DEMO-01"] == .pending && d.note.isEmpty)
        // The key form's fields must be wide enough to see and type in.
        let form = Desk.keyForm()
        form.alert.layout()
        for field in [form.name,form.passphrase,form.confirm] {
            precondition(field.frame.width >= 240 && field.frame.height >= 18,"collapsed field: \(field.frame)")
        }
        precondition(form.alert.buttons.map(\.title) == ["Create Key","Cancel"])
        precondition(form.alert.window.initialFirstResponder === form.name)
        let paper = d.paper!
        let view = NSHostingView(rootView:DeskView(desk:d)); view.frame = NSRect(x:0,y:0,width:1150,height:840)
        view.layoutSubtreeIfNeeded()
        let links = paper.pdf.page(at:0)!.annotations.compactMap{$0.action as? PDFActionURL}
        precondition(links.count == 3)
        for (i,a) in links.enumerated() {
            d.viewer.perform(a); precondition(d.selected == d.order[i])
            print("Badge selected via PDFKit: \(d.selected)")
        }
        d.viewer.perform(PDFActionURL(url:URL(string:"https://example.invalid/")!))
        precondition(d.message.hasPrefix("External link not opened") && d.selected == "DEMO-03")
        precondition(d.vault == nil)
    }
}
