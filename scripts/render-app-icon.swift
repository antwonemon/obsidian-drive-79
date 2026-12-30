// Export the canonical app artwork; retained for compatibility with older commands.
import Foundation
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appendingPathComponent("docs/media/logo.png")
guard CommandLine.arguments.count == 2 else {
    print("Usage: swift scripts/render-app-icon.swift <output.png>")
    exit(1)
}
try Data(contentsOf: source).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
