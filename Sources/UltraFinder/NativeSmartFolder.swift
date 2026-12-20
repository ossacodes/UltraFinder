import AppKit
import UniformTypeIdentifiers

struct NativeSmartFolder: Codable, Equatable {
    var query: String
    var scopes: [String]

    static func read(_ url: URL) throws -> Self {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any],
              let query = plist["RawQuery"] as? String, !query.isEmpty else {
            throw FileSystemError.generic("This saved search has no supported Spotlight query.")
        }
        let criteria = plist["SearchCriteria"] as? [String:Any]
        let paths = (criteria?["FXScopeArrayOfPaths"] as? [String]) ?? (plist["SearchScopes"] as? [String]) ?? []
        let scopes = paths.compactMap { path -> String? in
            if path.hasPrefix("/") { return path }
            if let url = URL(string: path), url.isFileURL { return url.path }
            return nil
        }
        return Self(query: query, scopes: scopes)
    }

    static func make(_ search: FolderSearch) -> Self {
        if let native = search.native { return native }
        func quoted(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        func contains(_ key: String, _ value: String) -> String {
            key + " == " + quoted("*" + value + "*") + "cd"
        }
        var terms = [String]()
        if !search.text.isEmpty {
            let name = contains("kMDItemFSName", search.text)
            terms.append(search.rules.contents ? "(" + name + " || " + contains("kMDItemTextContent", search.text) + ")" : name)
        }
        if !search.rules.tag.isEmpty { terms.append("kMDItemUserTags == " + quoted(search.rules.tag) + "cd") }
        let criteria = search.rules.criteria.compactMap { rule -> String? in
            guard !rule.value.isEmpty else { return nil }
            let keys: [SearchRules.Field:String] = [.name:"kMDItemFSName", .tag:"kMDItemUserTags",
                .author:"kMDItemAuthors", .width:"kMDItemPixelWidth", .height:"kMDItemPixelHeight", .duration:"kMDItemDurationSeconds"]
            guard let key = keys[rule.field] else { return nil }
            if [.width, .height, .duration].contains(rule.field) {
                guard let number = Double(rule.value), number.isFinite, number >= 0 else { return nil }
                return key + " >= " + String(number)
            }
            return contains(key, rule.value)
        }
        if !criteria.isEmpty {
            let joined = "(" + criteria.joined(separator: search.rules.match == .all ? " && " : " || ") + ")"
            terms.append(search.rules.match == .none ? "!" + joined : joined)
        }
        if search.rules.days > 0 {
            let key = search.rules.dateField == .modified ? "kMDItemFSContentChangeDate" :
                search.rules.dateField == .created ? "kMDItemFSCreationDate" : "kMDItemLastUsedDate"
            terms.append(key + " >= $time.now(-" + String(search.rules.days * 86400) + ")")
        }
        if search.rules.minimumMB > 0 { terms.append("kMDItemFSSize >= " + String(search.rules.minimumMB * 1_000_000)) }
        if search.recent { terms.append("kMDItemLastUsedDate == *") }
        let types: [FileKind:String] = [.image:"public.image", .video:"public.movie", .audio:"public.audio",
            .pdf:"com.adobe.pdf", .folder:"public.folder", .text:"public.text", .application:"com.apple.application-bundle",
            .archive:"public.archive", .code:"public.source-code", .font:"public.font"]
        if let kind = search.kind, let type = types[kind] { terms.append("kMDItemContentTypeTree == " + quoted(type)) }
        return Self(query: terms.isEmpty ? "kMDItemFSName == \"*\"" : terms.map { "(" + $0 + ")" }.joined(separator: " && "),
                    scopes: search.directory.map { [$0.path] } ?? [])
    }

    func write(to url: URL) throws {
        let paths = scopes.isEmpty ? ["/"] : scopes
        let plist: [String:Any] = [
            "CompatibleVersion": 1, "RawQuery": query,
            "RawQueryDict": ["RawQuery": query, "SearchScopes": paths, "FinderFilesOnly": true, "UserFilesOnly": true],
            "SearchScopes": paths,
            "SearchCriteria": ["CurrentFolderPath": paths, "FXScopeArrayOfPaths": paths],
            "ViewSettings": ["GroupBy": "None"]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: url, options: .withoutOverwriting)
    }

    @MainActor static func export(_ search: FolderSearch) throws {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "savedSearch") { panel.allowedContentTypes = [type] }
        panel.nameFieldStringValue = search.name + ".savedSearch"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try make(search).write(to: url)
    }

    func results(hidden: Bool) throws -> [FileItem] {
        var found = [FileItem]()
        var seen = Set<String>()
        let roots: [String?] = scopes.isEmpty ? [nil] : scopes.map(Optional.some)
        for root in roots {
            try Task.checkCancellation()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            process.arguments = ["-0"] + (root.map { ["-onlyin", $0] } ?? []) + [query]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            var buffer = Data()
            while found.count < 1000 {
                let chunk = pipe.fileHandleForReading.readData(ofLength: 65536)
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 0) {
                    let path = String(decoding: buffer[..<end], as: UTF8.self)
                    buffer.removeSubrange(...end)
                    guard seen.insert(path).inserted, hidden || !path.contains("/.") else { continue }
                    if let item = FileSystemService.makeItem(url: URL(fileURLWithPath: path), includeHidden: hidden, countFolder: false),
                       hidden || !item.isHidden { found.append(item) }
                    if found.count == 1000 { break }
                }
            }
            if found.count == 1000 && process.isRunning { process.terminate() }
            pipe.fileHandleForReading.closeFile()
            process.waitUntilExit()
            if process.terminationStatus != 0 && found.count < 1000 {
                throw FileSystemError.generic("Spotlight couldn’t run this saved search.")
            }
            if found.count == 1000 { break }
        }
        return found
    }
}
