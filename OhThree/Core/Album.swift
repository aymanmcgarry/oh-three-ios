import Foundation
import Observation

/// Photos and clips made in the app, kept as plain files on this phone.
@Observable
final class Album {
    struct Item: Identifiable, Hashable, Sendable {
        let url: URL
        var id: String { url.lastPathComponent }
        var isVideo: Bool { url.pathExtension == "mp4" }
    }

    private(set) var items: [Item] = []
    @ObservationIgnored private let folder: URL

    init(folder: URL? = nil) {
        self.folder = folder ?? URL.documentsDirectory.appending(path: "Album", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        reload()
    }

    var newest: Item? { items.first }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        items = files.filter { ["jpg", "mp4"].contains($0.pathExtension) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map(Item.init)
    }

    @discardableResult
    func add(photo data: Data) throws -> Item {
        let item = Item(url: newURL("jpg"))
        try data.write(to: item.url, options: .atomic)
        items.insert(item, at: 0)
        return item
    }

    @discardableResult
    func add(videoAt source: URL) throws -> Item {
        let item = Item(url: newURL("mp4"))
        try FileManager.default.moveItem(at: source, to: item.url)
        items.insert(item, at: 0)
        return item
    }

    func delete(_ item: Item) throws {
        try FileManager.default.removeItem(at: item.url)
        items.removeAll { $0 == item }
    }

    /// Names sort by time, newest last, so the folder needs no database.
    private func newURL(_ ext: String) -> URL {
        let stamp = Int(Date.now.timeIntervalSince1970 * 1000)
        return folder.appending(path: "\(stamp)-\(UUID().uuidString.prefix(4)).\(ext)")
    }
}
