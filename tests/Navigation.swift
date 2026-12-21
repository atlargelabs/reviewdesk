import SwiftUI
import PDFKit
@main struct Check {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath:CommandLine.arguments[1])
        precondition(FileManager.default.fileExists(atPath:folder.appendingPathComponent("test-only").path))
        let d = Desk(reviewerKeys:ReviewerKeys(root:folder))
        let path = URL(fileURLWithPath:"examples/quickstart.pdf")
        d.open(path)
        precondition(d.activeKey?.id == ReviewerKey.originalID)
        let personal = d.keyChoices.first { $0.name == "Personal" }!
        d.useReviewerKey(personal.id)
        precondition(d.vault?.root == personal.root && d.statuses["DEMO-01"] == .verified)
        d.note = "Note about the active key's evidence"
        d.useReviewerKey(nil)
        precondition(d.vault == nil && d.statuses["DEMO-01"] == .pending && d.note.isEmpty)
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
