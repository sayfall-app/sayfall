// Deploy just the build produced by build.sh to /Applications. Retain the prior bundle outside Launch Services.
import AppKit
import Darwin

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
let staged = try String(contentsOf: root.appendingPathComponent(".build/latest"), encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines)
let source = root.appendingPathComponent(staged).standardizedFileURL
let app = URL(fileURLWithPath: "/Applications/Sayfall.app", isDirectory: true)
let id = "com.sayfall.app"
guard source.path.hasPrefix(root.path + "/.build/stage."), source.lastPathComponent == app.lastPathComponent,
      Bundle(url: source)?.bundleIdentifier == id else { print("Run ./build.sh first"); exit(1) }
let current = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.bundleURL?.path == app.path }
for instance in current {
    guard instance.terminate() else { print("Could not request normal exit"); exit(1) }
}
let limit = Date(timeIntervalSinceNow: 12)
while current.contains(where: { !$0.isTerminated }), Date() < limit {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
}
guard current.allSatisfy({ $0.isTerminated }) else { print("App still running, left unchanged"); exit(1) }
if fm.fileExists(atPath: app.path) {
    guard Bundle(url: app)?.bundleIdentifier == id else { print("Unrelated app, stopped"); exit(1) }
    let backup = source.deletingLastPathComponent().appendingPathComponent("previous.bundle-backup")
    guard renamex_np(source.path, app.path, UInt32(RENAME_SWAP)) == 0 else { perror("swap"); exit(1) }
    try fm.moveItem(at: source, to: backup)
    print("Previous version", backup.path)
} else {
    try fm.moveItem(at: source, to: app)
}
print("Installed", app.path)
