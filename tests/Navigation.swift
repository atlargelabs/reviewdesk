import SwiftUI
import PDFKit
@main struct Check {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let d = Desk()
        let path = URL(fileURLWithPath:"examples/quickstart.pdf")
        let paper = try Paper(path)
        d.paper = paper; d.viewer.document = paper.pdf
        d.questions = Dictionary(uniqueKeysWithValues:paper.questions.map { ($0.id,$0) })
        d.order = paper.questions.map(\.id)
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
