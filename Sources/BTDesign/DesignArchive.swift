import Foundation

/// The saved form of a design: a small JSON envelope with a format number for later migrations.
public enum DesignArchive {
    public static let format = 9
    struct Envelope: Codable { let format: Int; let saved: Date; let design: VehicleDesign }

    public static func encode(_ design: VehicleDesign,saved: Date = Date()) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted,.sortedKeys]; e.dateEncodingStrategy = .iso8601
        return try e.encode(Envelope(format:format,saved:saved,design:design))
    }
    public static func decode(_ data: Data) throws -> VehicleDesign {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let envelope = try d.decode(Envelope.self,from:data)
        guard envelope.format <= format else { throw ArchiveError.newerFormat(envelope.format) }
        return envelope.design
    }
    /// A file name that keeps the design's name readable and is safe on any file system.
    public static func fileName(for name: String) -> String {
        let banned = CharacterSet(charactersIn:"/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        var base = name.components(separatedBy:banned).joined(separator:"-").trimmingCharacters(in:.whitespaces)
        while base.hasPrefix(".") { base.removeFirst() }
        if base.isEmpty { base = "Untitled design" }
        return String(base.prefix(80))+".json"
    }
    public enum ArchiveError: LocalizedError {
        case newerFormat(Int)
        public var errorDescription: String? {
            switch self { case .newerFormat(let f): return "This design was saved by a newer version (format \(f))." }
        }
    }
}

/// The folder of saved designs.
public struct DesignLibrary {
    public struct Entry: Identifiable, Equatable {
        public let url: URL, name: String, description: String, modified: Date
        public var id: URL { url }
    }
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    /// ~/Library/Application Support/Breakthrough 2/Designs
    public static var standard: DesignLibrary {
        let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first
            ?? URL(fileURLWithPath:NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return DesignLibrary(directory:support.appendingPathComponent("Breakthrough 2/Designs",isDirectory:true))
    }

    public func url(for design: VehicleDesign) -> URL { directory.appendingPathComponent(DesignArchive.fileName(for:design.name)) }

    @discardableResult
    public func save(_ design: VehicleDesign) throws -> URL {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let url = url(for:design)
        try DesignArchive.encode(design).write(to:url,options:.atomic)
        return url
    }
    public func load(_ url: URL) throws -> VehicleDesign { try DesignArchive.decode(Data(contentsOf:url)) }

    /// Saved designs, most recently changed first. Files that are not designs are skipped.
    public func entries() -> [Entry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:keys,options:[.skipsHiddenFiles]) else { return [] }
        return urls.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let design = try? load(url) else { return nil }
            let modified = (try? url.resourceValues(forKeys:Set(keys)).contentModificationDate) ?? .distantPast
            return Entry(url:url,name:design.name,description:design.description,modified:modified)
        }.sorted { $0.modified > $1.modified }
    }
    public func delete(_ entry: Entry) throws { try FileManager.default.trashItem(at:entry.url,resultingItemURL:nil) }
}
