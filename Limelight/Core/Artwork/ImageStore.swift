//
//  ImageStore.swift
//  Starlight
//
//  Images from files and the web, cached in memory and on disk, for every platform.
//

import Foundation
import Combine
import UIKit
import CryptoKit

/// Every image Starlight shows goes through here: artwork files already on the device, and images from the web
/// (Steam's artwork, trailers' posters, screenshots, achievement icons, SteamGridDB thumbnails). Decoded images
/// stay in memory (up to 150 MB, NSCache lets them go under memory pressure); web images are also kept on disk in
/// Caches/StarlightImages (up to 300 MB, the least recently used go first), so they show at once next time and
/// without a connection. iOS may clear Caches when space is short, and Reset Starlight empties it.
final class ImageStore {
    static let shared = ImageStore()

    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 150 * 1024 * 1024
        return cache
    }()
    private let folder: URL
    private let diskLimit = 300 * 1024 * 1024
    private let queue = DispatchQueue(label: "starlight.images", qos: .utility)
    /// Callbacks waiting for a download already under way (main thread only)
    private var waiting: [URL: [(UIImage?) -> Void]] = [:]
    private var writesSinceTrim = 0

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("StarlightImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        queue.async { [weak self] in self?.trim() }
    }

    private func cost(_ image: UIImage) -> Int {
        Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    /// Decoded once, here, rather than while the screen draws (smoother scrolling)
    private func decoded(_ image: UIImage) -> UIImage {
        image.preparingForDisplay() ?? image
    }

    // MARK: Files on the device

    func image(atPath path: String?) -> UIImage? {
        guard let path = path else { return nil }
        if let cached = memory.object(forKey: path as NSString) { return cached }
        guard let file = UIImage(contentsOfFile: path) else { return nil }
        let image = decoded(file)
        memory.setObject(image, forKey: path as NSString, cost: cost(image))
        return image
    }

    func remove(paths: [String?]) {
        for case let path? in paths { memory.removeObject(forKey: path as NSString) }
        ArtworkRevision.shared.bump()
    }

    // MARK: Images from the web

    func cachedImage(for url: URL) -> UIImage? {
        memory.object(forKey: url.absoluteString as NSString)
    }

    private func diskURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(digest)
    }

    /// Memory, then disk, then the network. The completion runs on the main thread.
    func load(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let image = cachedImage(for: url) { completion(image); return }
        if waiting[url] != nil { waiting[url]?.append(completion); return }
        waiting[url] = [completion]
        let file = diskURL(for: url)
        queue.async { [weak self] in
            guard let self = self else { return }
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
                // Least recently used: a read counts as a use
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                self.finish(url, self.decoded(image))
                return
            }
            URLSession.shared.dataTask(with: url) { data, response, _ in
                guard let data = data, (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                      let image = UIImage(data: data) else {
                    self.finish(url, nil)
                    return
                }
                self.queue.async {
                    try? data.write(to: file, options: .atomic)
                    self.writesSinceTrim += 1
                    if self.writesSinceTrim >= 50 { self.trim() }
                    self.finish(url, self.decoded(image))
                }
            }.resume()
        }
    }

    private func finish(_ url: URL, _ image: UIImage?) {
        if let image = image {
            memory.setObject(image, forKey: url.absoluteString as NSString, cost: cost(image))
        }
        DispatchQueue.main.async { [weak self] in
            let callbacks = self?.waiting.removeValue(forKey: url) ?? []
            callbacks.forEach { $0(image) }
        }
    }

    /// Keeps the disk cache under its limit, least recently used first (on `queue`)
    private func trim() {
        writesSinceTrim = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { file -> (URL, Int, Date)? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > diskLimit else { return }
        entries.sort { $0.2 < $1.2 }
        for (file, size, _) in entries where total > diskLimit {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }
}

/// Moves on whenever artwork on the device is replaced (Edit Artwork, new downloads). Artwork views observe it, so
/// they draw the new file even though its path is the same (SwiftUI would otherwise keep showing the old image)
final class ArtworkRevision: ObservableObject {
    static let shared = ArtworkRevision()
    @Published private(set) var value = 0

    func bump() {
        if Thread.isMainThread { value += 1 } else { DispatchQueue.main.async { self.value += 1 } }
    }
}
