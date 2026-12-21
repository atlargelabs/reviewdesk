// Portable review data lives in the PDF, never the signing authority.
import Foundation
import PDFKit
import CryptoKit

struct ReviewError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func digest(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}

// Legacy FDL PDFs use the original protocol, key, and receipt paths. New
// documents bind a stable document slug to every signed question.
struct Question: Decodable, Identifiable {
    var document: String? = nil
    enum CodingKeys: String, CodingKey { case id, prompt, block, answered }
    let id, prompt, block: String
    let answered: Bool
    static let legacyPrefix = "https://github.com/atlargelabs/fdl/blob/main/docs/report-review.md#review-"
    static let prefix = "https://github.com/atlargelabs/reviewdesk/blob/main/README.md#review-"
    static func validDocument(_ slug: String) -> Bool {
        slug.range(of: #"\A[a-z0-9][a-z0-9.-]{0,62}\z"#, options:.regularExpression) != nil
    }
    static func validID(_ id: String) -> Bool {
        id.utf8.count < 64 && id.range(of: #"\A[A-Z]+-[0-9]{2,}\z"#, options: .regularExpression) != nil
    }
    // Do not infer what is signed from the PDF's layout or its apparent badges.
    // Only accept the same restricted source convention as the Python author tool.
    func validate() throws {
        if let document {
            guard Self.validDocument(document), Self.validID(id), !prompt.isEmpty,
                  answered == !block.isEmpty, !prompt.contains("\n"),
                  !(prompt+block).unicodeScalars.contains(where: {
                       CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
                  }) else { throw ReviewError("Invalid question or document ID.") }
            return
        }
        let header = "\\ResearchQuestion{\(id)}{\(prompt)}{"
        let lines = block.components(separatedBy: "\n")
        let visible = !block.unicodeScalars.contains { scalar in
            scalar.value != 10 && (CharacterSet.controlCharacters.contains(scalar)
                || scalar.properties.generalCategory == .format)
        }
        let body = lines.dropFirst().dropLast()
        guard Self.validID(id), !prompt.isEmpty, !prompt.contains("\n"), !prompt.contains("}{"),
              !prompt.contains("\\ResearchQuestion"), visible,
              answered ? (lines.first == header+"%" && lines.last == "}% "+id &&
                 !body.contains(where: { $0.hasPrefix("}% ") || $0.contains("\\ResearchQuestion") }) &&
                 body.contains(where: { let t = $0.trimmingCharacters(in: .whitespaces); return !t.isEmpty && !t.hasPrefix("%") }))
                : block == header+"}" else { throw ReviewError("Invalid review block in this PDF.") }
    }
    var packet: Data {
        if let document {
            return Data(("ReviewDesk / answer approval v1\nDocument: \(document)\nID: \(id)\n" +
                         "Question (\(prompt.utf8.count) UTF-8 bytes):\n\(prompt)\n\n" +
                         "I approve the answer (\(block.utf8.count) UTF-8 bytes):\n\(block)\n").utf8)
        }
        return Data(("FDL / Ternary neural networks / answer approval v1\n" +
              "I approve the following question and answer: \(id)\n\n" + block + "\n").utf8)
    }
}

struct Paper {
    let url: URL
    let pdf: PDFDocument
    let document: String?
    let linkPrefix: String
    var title: String { document ?? "FDL / Ternary neural networks" }
    let questions: [Question]
    let hash: String
    let pages: [String:Int]
    let badges: [String:String]
    // A PDF label is never evidence of approval. A public REVIEW label next
    // to a valid private receipt is normal; the reverse merits an alert.
    func audit(_ id: String, _ state: Status) -> Status {
        guard !state.problem, let label = badges[id] else { return state }
        switch label {
        case "VERIFIED "+id: return state == .verified || state == .other ? state : .claim
        case "OPEN "+id: return state == .open || state == .withdrawn ? state : .claim
        case "REVIEW "+id: return state == .open ? .claim : state
        default: return .claim
        }
    }
    init(_ url: URL) throws {
        guard url.isFileURL else { throw ReviewError("Choose a local PDF.") }
        self.url = url.standardizedFileURL
        let bytes = try Data(contentsOf: url)
        guard let doc = PDFDocument(data: bytes), let info = doc.documentRef?.info else {
            throw ReviewError("Cannot read this PDF.")
        }
        func field(_ name: String) throws -> String {
            var ref: CGPDFStringRef?
            guard CGPDFDictionaryGetString(info, name, &ref), let s = ref,
                  CGPDFStringGetLength(s) <= 16000, let p = CGPDFStringGetBytePtr(s) else {
                throw ReviewError("No complete review data. Download the original reviewable PDF, not a printed copy.")
            }
            return String(decoding: UnsafeBufferPointer(start:p, count:CGPDFStringGetLength(s)), as: UTF8.self)
        }
        func has(_ name: String) -> Bool {
            var value: CGPDFObjectRef?
            return CGPDFDictionaryGetObject(info, name, &value)
        }
        guard has("ReviewDeskV1") != has("FDLReviewV1") else {
            throw ReviewError("Expected one ReviewDesk manifest. Open an original, not a printed copy.")
        }
        let prefix = has("ReviewDeskV1") ? Question.prefix : Question.legacyPrefix
        linkPrefix = prefix
        var locations = [String:Int](), labels = [String:String]()
        for i in 0..<doc.pageCount {
            for annotation in doc.page(at:i)?.annotations ?? [] {
                guard let link = (annotation.action as? PDFActionURL)?.url?.absoluteString,
                      link.hasPrefix(prefix) else { continue }
                let id = String(link.dropFirst(prefix.count))
                guard locations[id] == nil else { throw ReviewError("Duplicate badge: \(id)") }
                locations[id] = i
                let label = doc.page(at:i)?.selection(for:annotation.bounds)?.string ?? ""
                labels[id] = label.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
            }
        }
        if has("ReviewDeskV1") {
            let slug = try field("ReviewDeskV1")
            guard Question.validDocument(slug), (1...2048).contains(locations.count) else {
                throw ReviewError("Invalid document ID or badge count.")
            }
            document = slug
            // UTF-8 as uppercase hexadecimal lets TeX write PDF Info strings
            // without relying on engine-specific string quoting conventions.
            var budget = 8_000_000
            func readText(_ key: String) throws -> String {
                guard let size = Int(try field(key)), (0...128000).contains(size),
                      size.isMultiple(of:2), size <= budget else { throw ReviewError("Bad review text length.") }
                budget -= size
                var data = Data()
                for start in stride(from:0, to:size, by:8000) {
                    let chunk = try field(key+"x"+String(start+1))
                    guard chunk.utf8.count == min(8000,size-start) else { throw ReviewError("Incomplete review text.") }
                    var byte: UInt8 = 0
                    for (i,c) in chunk.utf8.enumerated() {
                        let digit: UInt8
                        switch c {
                        case 48...57: digit = c-48
                        case 65...70: digit = c-55
                        default: throw ReviewError("Invalid review encoding.")
                        }
                        if i.isMultiple(of:2) { byte = digit << 4 } else { data.append(byte | digit) }
                    }
                }
                guard let text = String(data:data,encoding:.utf8) else { throw ReviewError("Invalid UTF-8.") }
                return text
            }
            var items = [Question]()
            for i in 1...locations.count {
                let key = "RD\(i)"
                let id = try field(key+"ID")
                let prompt = try readText(key+"Q"), answer = try readText(key+"A")
                items.append(Question(document:slug, id:id, prompt:prompt, block:answer, answered:!answer.isEmpty))
            }
            guard !has("RD\(locations.count+1)ID") else { throw ReviewError("Missing review badge.") }
            questions = items
        } else {
            document = nil
            guard let n = Int(try field("FDLReviewV1")), (1...256).contains(n),
                  let data = Data(base64Encoded: try (0..<n).map { try field("FDLReview\($0)") }.joined()) else {
                throw ReviewError("Invalid embedded review data.")
            }
            questions = try JSONDecoder().decode([Question].self, from: data)
        }
        var seen = Set<String>()
        for q in questions {
            try q.validate()
            guard seen.insert(q.id).inserted else { throw ReviewError("Duplicate ID: \(q.id)") }
        }
        guard !seen.isEmpty, Set(locations.keys) == seen else {
            throw ReviewError("Badge IDs don't match the embedded review blocks. Request a fresh build.")
        }
        pages = locations; badges = labels
        hash = digest(bytes)
        pdf = doc
    }
}

// Where a document's active receipts live. Signing keys, withdrawal markers
// and history always stay in the private key folder.
enum ReceiptLocation: Equatable {
    case besidePDF, privateFolder, folder(URL)
}

// A per-document preference, never taken from the PDF itself.
struct ReceiptLocations {
    let defaults: UserDefaults
    private static let key = "ReceiptFolders"
    func location(for document: String) -> ReceiptLocation {
        guard let value = (defaults.dictionary(forKey:Self.key) as? [String:String])?[document] else { return .besidePDF }
        return value.hasPrefix("/") ? .folder(URL(fileURLWithPath:value,isDirectory:true)) : .privateFolder
    }
    func set(_ location: ReceiptLocation, for document: String) {
        var all = defaults.dictionary(forKey:Self.key) as? [String:String] ?? [:]
        switch location {
        case .besidePDF: all[document] = nil
        case .privateFolder: all[document] = "private"
        case .folder(let url): all[document] = url.standardizedFileURL.path
        }
        defaults.set(all,forKey:Self.key)
    }
    // nil keeps receipts in the active key's private folder.
    func folder(for paper: Paper) -> URL? {
        guard let document = paper.document else { return nil }
        switch location(for:document) {
        case .besidePDF: return paper.url.deletingLastPathComponent().appendingPathComponent("receipts",isDirectory:true)
        case .privateFolder: return nil
        case .folder(let url): return url
        }
    }
}

enum Status: String {
    case open = "Open", pending = "Review", verified = "Verified", changed = "Changed"
    case invalid = "Invalid", removed = "Removed", withdrawn = "Withdrawn", claim = "Check badge"
    // A valid signature by the key saved beside a shared receipt, not the active one.
    case other = "Signed by another key"
    var problem: Bool { self == .invalid || self == .removed || self == .changed || self == .claim }
}

// Call stock OpenSSH directly. No shell, key search, forwarded agent or
// document-supplied arguments. AskPass runs only for explicit local key actions.
enum ReviewSSH {
    enum Prompt { case sign, create }
    static func run(_ args: [String], prompt: Prompt? = nil, input: FileHandle = .nullDevice) throws -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/ssh-keygen")
        p.arguments = args
        var env = ["PATH":"/usr/bin:/bin", "SSH_ASKPASS_REQUIRE":"never"]
        if let prompt {
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env["SSH_ASKPASS"] = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ReviewPrompt").path
            if prompt == .create { env["REVIEWDESK_KEYGEN_PIPE"] = "1" }
        }
        p.environment = env
        p.standardInput = input
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        return p.terminationStatus == 0
    }
}

struct Vault {
    let root: URL
    let document: String?
    let storage: URL
    let fingerprint: String
    let encoded: String
    let allowed: Data
    let fm = FileManager.default
    var identity: String { document == nil ? "fdl-reviewer" : "reviewdesk-reviewer" }
    var namespace: String { document == nil ? "fdl-tnn-answer-v1" : "reviewdesk-answer-v1" }
    static let standard = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".reviewdesk")
    // Active receipts. May be a shared folder, e.g. one committed beside the
    // document's source. Nothing in it is trusted without a valid signature.
    let active: URL
    let shared: Bool
    var history: URL { storage.appendingPathComponent("history") }
    func sig(_ id: String) -> URL { active.appendingPathComponent(id+".sig") }
    func snapshot(_ id: String) -> URL { active.appendingPathComponent(id+".packet") }
    func pub(_ id: String) -> URL { active.appendingPathComponent(id+".pub") }
    func flag(_ id: String) -> URL { storage.appendingPathComponent(id+".withdrawn") }
    init(root: URL, document:String? = nil, receipts: URL? = nil) throws {
        self.root = root
        self.document = document
        if let document {
            guard Question.validDocument(document) else { throw ReviewError("Invalid document scope.") }
            storage = root.appendingPathComponent("documents").appendingPathComponent(document)
        } else { storage = root }
        // Legacy FDL receipts keep their original path.
        shared = document != nil && receipts != nil
        active = shared ? receipts!.standardizedFileURL : storage.appendingPathComponent("receipts")
        let publicKey = try Self.readPublicKey(root)
        fingerprint = publicKey.fingerprint
        encoded = publicKey.encoded
        let pin = try String(contentsOf: root.appendingPathComponent("fingerprint"), encoding:.utf8)
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard fingerprint == pin else { throw ReviewError("Reviewer key changed. Check your independent fingerprint record.") }
        let signer = document == nil ? "fdl-reviewer" : "reviewdesk-reviewer"
        allowed = Data("\(signer) ssh-ed25519 \(publicKey.encoded)\n".utf8)
    }
    static func readPublicKey(_ root: URL) throws -> (encoded: String, fingerprint: String) {
        try parsePublicKey(String(contentsOf:root.appendingPathComponent("reviewer.pub"),encoding:.utf8))
    }
    static func parsePublicKey(_ text: String) throws -> (encoded: String, fingerprint: String) {
        let fields = text.split(whereSeparator: { $0.isWhitespace })
        guard fields.count >= 2, fields[0] == "ssh-ed25519", let raw = Data(base64Encoded:String(fields[1])) else {
            throw ReviewError("Expected a dedicated Ed25519 review key.")
        }
        let fingerprint = "SHA256:" + Data(SHA256.hash(data:raw)).base64EncodedString().replacingOccurrences(of:"=",with:"")
        return (String(fields[1]), fingerprint)
    }
    func ids() throws -> [String] {
        if !fm.fileExists(atPath:active.path) {
            // A document without any decisions has no folder yet. Do not skip
            // an existing folder whose receipt entries cannot be enumerated.
            let parent = active.deletingLastPathComponent()
            if !fm.fileExists(atPath:parent.path) { return [] }
            let existing = try fm.contentsOfDirectory(atPath:parent.path)
            if !existing.contains(active.lastPathComponent) { return [] }
        }
        var all = Set<String>()
        for file in try fm.contentsOfDirectory(at:active, includingPropertiesForKeys:nil)
            where ["sig", "packet"].contains(file.pathExtension) {
            let id = file.deletingPathExtension().lastPathComponent
            guard Question.validID(id) else { throw ReviewError("Unexpected receipt filename. Check the receipts folder.") }
            all.insert(id)
        }
        return all.filter { !foreign($0) }.sorted()
    }
    // A shared folder, such as Downloads/receipts, can hold another document's
    // receipts. Don't report those as removed from this one.
    private func foreign(_ id: String) -> Bool {
        guard shared, let document, let text = try? String(contentsOf:snapshot(id),encoding:.utf8) else { return false }
        let lines = text.split(separator:"\n",maxSplits:2,omittingEmptySubsequences:false)
        return lines.count == 3 && lines[0] == "ReviewDesk / answer approval v1"
            && lines[1].hasPrefix("Document: ") && lines[1] != "Document: " + document
    }
    // The signer's public key saved beside a shared receipt, when it isn't the
    // active identity's. It comes from the shared folder, so it identifies a
    // signer without authenticating one: compare its fingerprint independently.
    func otherSigner(_ id: String) -> (allowed: Data, fingerprint: String)? {
        guard shared, let text = try? String(contentsOf:pub(id),encoding:.utf8),
              let key = try? Self.parsePublicKey(text), key.fingerprint != fingerprint else { return nil }
        return (Data("\(identity) ssh-ed25519 \(key.encoded)\n".utf8), key.fingerprint)
    }
    private func matches(_ packet: Data, signature: URL, allowed other: Data? = nil) throws -> Bool {
        let path = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:path, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:path) }
        let key = path.appendingPathComponent("allowed_signers")
        let text = path.appendingPathComponent("packet")
        try (other ?? allowed).write(to:key); try packet.write(to:text)
        let input = try FileHandle(forReadingFrom:text)
        defer { try? input.close() }
        return try ReviewSSH.run(["-Y","verify","-f",key.path,"-I",identity,"-n",namespace,
                        "-s",signature.path], input:input)
    }
    func status(_ id: String, _ q: Question?) throws -> Status {
        guard Question.validID(id), q == nil || (q?.id == id && q?.document == document) else { throw ReviewError("Invalid ID") }
        guard let q else { return .removed }
        let old = snapshot(id), receipt = sig(id)
        if !fm.fileExists(atPath:receipt.path) {
            if fm.fileExists(atPath:old.path) { return .invalid }
            if fm.fileExists(atPath:flag(id).path) { return .withdrawn }
            return q.answered ? .pending : .open
        }
        if fm.fileExists(atPath:flag(id).path) { return .invalid }
        if fm.fileExists(atPath:old.path) {
            let previous = try Data(contentsOf:old)
            if previous != q.packet {
                if try matches(previous, signature:receipt) { return .changed }
                if let other = otherSigner(id), try matches(previous, signature:receipt, allowed:other.allowed) { return .changed }
                return .invalid
            }
        }
        guard q.answered else { return .invalid }
        if try matches(q.packet, signature:receipt) { return .verified }
        if let other = otherSigner(id), try matches(q.packet, signature:receipt, allowed:other.allowed) { return .other }
        return .invalid
    }
    // The caller must first display this exact, immutable packet and confirm.
    func sign(_ q: Question) throws {
        try q.validate()
        let state = try status(q.id,q)
        guard q.answered, state == .pending || state == .withdrawn else {
            throw ReviewError("No answer or existing receipt. Audit before signing.")
        }
        let path = root.appendingPathComponent(UUID().uuidString)
        let signed = path.appendingPathExtension("sig")
        defer { try? fm.removeItem(at:path); try? fm.removeItem(at:signed) }
        try q.packet.write(to:path, options:.withoutOverwriting)
        let key = root.appendingPathComponent("reviewer").path
        guard fm.fileExists(atPath:key), try !ReviewSSH.run(["-y","-P","","-f",key]) else {
            throw ReviewError("An encrypted, dedicated reviewer key is required.")
        }
        guard try ReviewSSH.run(["-Y","sign","-f",key,"-n",namespace,path.path], prompt:.sign),
              try matches(q.packet,signature:signed) else {
            throw ReviewError("Signing cancelled or verification failed. No approval saved.")
        }
        try fm.createDirectory(at:active,withIntermediateDirectories:true,
                               attributes:shared ? nil : [.posixPermissions:0o700])
        // Publish the signer's public key with a shared receipt, without the
        // key file's comment, so collaborators can check who signed it.
        if shared { try Data("ssh-ed25519 \(encoded)\n".utf8).write(to:pub(q.id),options:.atomic) }
        try fm.moveItem(at:path,to:snapshot(q.id))
        try fm.moveItem(at:signed,to:sig(q.id))
        if fm.fileExists(atPath:flag(q.id).path) { try fm.removeItem(at:flag(q.id)) }
    }
    func withdraw(_ id:String, report:String) throws {
        guard Question.validID(id), try ids().contains(id) else { throw ReviewError("No active record.") }
        guard otherSigner(id) == nil else { throw ReviewError("This receipt was saved with another key. Only its signer can withdraw it.") }
        let folder = history.appendingPathComponent(id+"-"+UUID().uuidString)
        try fm.createDirectory(at:folder, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        try Data(report.utf8).write(to:folder.appendingPathComponent("issue.txt"))
        try Data(folder.lastPathComponent.utf8).write(to:flag(id),options:.atomic)
        for path in [sig(id),snapshot(id),pub(id)] where fm.fileExists(atPath:path.path) {
            try fm.moveItem(at:path,to:folder.appendingPathComponent(path.lastPathComponent))
        }
    }
}
