import AppKit

let args = CommandLine.arguments
if let iconIdx = args.firstIndex(of: "--icon"), iconIdx + 1 < args.count {
    let outputPath = args[iconIdx + 1]
    exit(IconRenderer.renderPNG(to: outputPath) ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = CueBarAppDelegate()
app.delegate = delegate
app.run()
