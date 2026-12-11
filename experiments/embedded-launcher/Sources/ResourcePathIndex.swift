import Foundation

enum ResourcePathIndex {
    static func files(in root: URL) throws -> [String] {
        let fm = FileManager.default
        let physicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        // DirectoryEnumerator returns paths relative to the requested directory.
        // Do not subtract URL.path lengths: iOS can spell the same root with
        // /var or /private/var, and directory URLs can differ by a final slash.
        guard let iterator = fm.enumerator(atPath: physicalRoot.path) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey:root.path])
        }
        var paths: [String] = []
        for case let relative as String in iterator {
            let file = physicalRoot.appendingPathComponent(relative)
            if try fm.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular {
                paths.append(relative)
            }
        }
        return paths.sorted()
    }
}
