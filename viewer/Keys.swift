import Foundation

struct ReviewerKey: Identifiable, Equatable {
    // IDs are internal, never derived from a PDF, a key label or its contents.
    static let originalID = "original"
    static let originalName = "Original reviewer key"
    let id: String
    let name: String
    let root: URL
}

struct ReviewerKeys {
    let root: URL
    private let fm = FileManager.default
    private var directory: URL { root.appendingPathComponent("keys") }
    private var selection: URL { root.appendingPathComponent("active-key") }
    private static let readOnly = "read-only"

    func list() throws -> [ReviewerKey] {
        var keys = [ReviewerKey]()
        if ["reviewer", "reviewer.pub", "fingerprint"].contains(where: {
            fm.fileExists(atPath:root.appendingPathComponent($0).path)
        }) {
            keys.append(ReviewerKey(id:ReviewerKey.originalID,name:ReviewerKey.originalName,root:root))
        }
        if fm.fileExists(atPath:directory.path) {
            let folders = try fm.contentsOfDirectory(at:directory, includingPropertiesForKeys:[.isDirectoryKey, .isSymbolicLinkKey])
            for folder in folders {
                let id = folder.lastPathComponent
                guard UUID(uuidString:id)?.uuidString == id else { continue }
                let info = try folder.resourceValues(forKeys:[.isDirectoryKey, .isSymbolicLinkKey])
                guard info.isDirectory == true, info.isSymbolicLink != true else { continue }
                let name = try? String(contentsOf:folder.appendingPathComponent("name"),encoding:.utf8)
                keys.append(ReviewerKey(id:id,name:name.flatMap(Self.validName) ?? id,
                                        root:directory.appendingPathComponent(id,isDirectory:true)))
            }
        }
        return keys.sorted {
            $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func active(in keys: [ReviewerKey]) throws -> ReviewerKey? {
        guard fm.fileExists(atPath:selection.path) else {
            return keys.first { $0.id == ReviewerKey.originalID }
        }
        let id = try String(contentsOf:selection,encoding:.utf8).trimmingCharacters(in:.newlines)
        if id == Self.readOnly { return nil }
        guard let key = keys.first(where: { $0.id == id }) else {
            throw ReviewError("The selected reviewer key is unavailable. Choose a key or Read Only from the Reviewer Keys menu.")
        }
        return key
    }

    func select(_ id: String?) throws {
        if let id {
            guard let key = try list().first(where: { $0.id == id }) else {
                throw ReviewError("Reviewer key not found.")
            }
            _ = try Vault(root:key.root)
        } else if !fm.fileExists(atPath:root.path) {
            return // The default for a fresh install is already read-only.
        }
        try Data(((id ?? Self.readOnly) + "\n").utf8).write(to:selection,options:.atomic)
    }

    private static func validName(_ input: String) -> String? {
        let name = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 80,
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format
              }) else { return nil }
        return name
    }

    func create(name input: String, passphrase: String) throws -> ReviewerKey {
        guard let name = Self.validName(input) else {
            throw ReviewError("Enter a key name of 1–80 UTF-8 bytes without control characters.")
        }
        guard 1...255 ~= passphrase.utf8.count,
              !passphrase.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              !passphrase.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else {
            throw ReviewError("Use a nonempty passphrase of up to 255 UTF-8 bytes without control characters.")
        }
        let names = try list().map(\.name) + [ReviewerKey.originalName]
        guard !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw ReviewError("Choose a different name. A reviewer key already uses that name.")
        }
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let id = UUID().uuidString
        let staging = directory.appendingPathComponent(".creating-" + id)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:staging) }
        let key = staging.appendingPathComponent("reviewer")

        // OpenSSH asks for the passphrase twice. The helper takes one line per
        // invocation from this anonymous pipe, not argv, the environment or disk.
        let pipe = Pipe()
        let input = pipe.fileHandleForReading
        defer { try? input.close() }
        try pipe.fileHandleForWriting.write(contentsOf:Data((passphrase + "\n" + passphrase + "\n").utf8))
        try pipe.fileHandleForWriting.close()
        guard try ReviewSSH.run(["-q","-t","ed25519","-C","ReviewDesk approval","-f",key.path],
                                prompt:.create, input:input),
              fm.fileExists(atPath:key.path),
              try !ReviewSSH.run(["-y","-P","","-f",key.path]) else {
            throw ReviewError("Couldn't create an encrypted reviewer key. No key was added.")
        }
        let fingerprint = try Vault.readPublicKey(staging).fingerprint
        try Data((fingerprint + "\n").utf8).write(to:staging.appendingPathComponent("fingerprint"))
        try Data(name.utf8).write(to:staging.appendingPathComponent("name"))
        let folder = directory.appendingPathComponent(id,isDirectory:true)
        try fm.moveItem(at:staging,to:folder)
        return ReviewerKey(id:id,name:name,root:folder)
    }
}
