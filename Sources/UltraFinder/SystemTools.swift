import AppKit

@MainActor
enum SystemTools {
    static func openDiskUtility() -> Bool {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app"))
    }
    static func openDevices() -> Bool {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/Computer.app"))
    }
    static func mountImage(_ url: URL) -> Bool {
        guard url.isFileURL, ["dmg", "iso", "sparseimage", "sparsebundle"].contains(url.pathExtension.lowercased()) else { return false }
        return NSWorkspace.shared.open(url)
    }
}
