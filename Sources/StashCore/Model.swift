import Foundation

public enum ClipKind: String, Codable {
    case text, rich, url, image, files
}

public struct ImageInfo: Codable, Equatable {
    public var width: Int
    public var height: Int
    public var bytes: Int
    public init(width: Int, height: Int, bytes: Int) { self.width = width; self.height = height; self.bytes = bytes }
}

/// One history entry. Images keep only their metadata here; the PNG lives in
/// its own sealed blob (`HistoryStore.imageData(for:)`).
public struct ClipItem: Codable, Identifiable, Equatable {
    public var id: UUID
    public var kind: ClipKind
    /// Plain text, the URL string, or newline-joined file paths. Empty for images.
    public var text: String
    /// The original rich representation (RTF or HTML) for `.rich`.
    public var rich: Data?
    public var richType: String?
    public var files: [String]?
    public var image: ImageInfo?
    /// SHA-256 of the visible content; equal digests are the same item.
    public var digest: String
    public var firstCopied: Date
    public var lastCopied: Date
    public var copies: Int
    public var sourceBundle: String?
    public var sourceName: String?
    public var pinned: Bool
    /// A password-manager copy. Lives only in `HistoryStore.secrets`, never in the sealed index.
    public var secret: Bool?

    public var isSecret: Bool { secret == true }

    public init(id: UUID, kind: ClipKind, text: String, rich: Data? = nil, richType: String? = nil, files: [String]? = nil,
                image: ImageInfo? = nil, digest: String, firstCopied: Date, lastCopied: Date, copies: Int,
                sourceBundle: String? = nil, sourceName: String? = nil, pinned: Bool, secret: Bool? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.rich = rich; self.richType = richType; self.files = files
        self.image = image; self.digest = digest; self.firstCopied = firstCopied; self.lastCopied = lastCopied
        self.copies = copies; self.sourceBundle = sourceBundle; self.sourceName = sourceName; self.pinned = pinned
        self.secret = secret
    }
}

/// What a pasteboard read produced, before it becomes a `ClipItem`.
public struct Captured {
    public var kind: ClipKind
    public var text: String
    public var rich: Data?
    public var richType: String?
    public var files: [String]?
    public var png: Data?
    public var image: ImageInfo?
    public var digest: String
    public var sourceBundle: String?

    public init(kind: ClipKind, text: String, rich: Data? = nil, richType: String? = nil, files: [String]? = nil,
                png: Data? = nil, image: ImageInfo? = nil, digest: String, sourceBundle: String? = nil) {
        self.kind = kind; self.text = text; self.rich = rich; self.richType = richType; self.files = files
        self.png = png; self.image = image; self.digest = digest; self.sourceBundle = sourceBundle
    }
}

public struct SourceApp: Equatable {
    public var bundleID: String
    public var name: String?
    public init(bundleID: String, name: String?) { self.bundleID = bundleID; self.name = name }
}
