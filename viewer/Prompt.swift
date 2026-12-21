// SSH_ASKPASS for dedicated review keys only. OpenSSH reads the response
// from an anonymous pipe. Key creation also receives its input by pipe.
// Never put passphrases in arguments, environment variables, files or the clipboard.
import AppKit

@main struct ReviewPrompt {
    @MainActor static func main() {
        var parent = [CChar](repeating:0,count:4096)
        guard proc_pidpath(getppid(), &parent, UInt32(parent.count)) > 0,
              String(cString:parent) == "/usr/bin/ssh-keygen",
              isatty(STDOUT_FILENO) == 0 else { exit(1) }
        if ProcessInfo.processInfo.environment["REVIEWDESK_KEYGEN_PIPE"] == "1" {
            // Don't buffer beyond this line: ssh-keygen launches a second
            // helper with the same stdin to read the confirmation line.
            var line = Data(), byte: UInt8 = 0
            while line.count <= 255, read(STDIN_FILENO,&byte,1) == 1 {
                line.append(byte)
                if byte == 10, line.count > 1 {
                    FileHandle.standardOutput.write(line)
                    return
                }
            }
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let prompt = NSAlert()
        prompt.messageText = "Unlock your ReviewDesk key"
        prompt.informativeText = "Only continue if you just confirmed a section in ReviewDesk. Use your dedicated review passphrase, not your Mac password."
        let input = NSSecureTextField(frame:NSRect(x:0,y:0,width:320,height:26))
        prompt.accessoryView = input
        prompt.addButton(withTitle:"Sign"); prompt.addButton(withTitle:"Cancel")
        prompt.window.initialFirstResponder = input
        app.activate(ignoringOtherApps:true)
        guard prompt.runModal() == .alertFirstButtonReturn, !input.stringValue.isEmpty else { exit(1) }
        FileHandle.standardOutput.write(Data((input.stringValue+"\n").utf8))
    }
}
