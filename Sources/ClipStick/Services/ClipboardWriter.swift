import AppKit

/// Writes clips (and derived content) back to the system pasteboard, and exports files for drag & drop.
@MainActor
final class ClipboardWriter {
    let storage: StorageService
    private unowned let monitor: PasteboardMonitor

    init(storage: StorageService, monitor: PasteboardMonitor) {
        self.storage = storage
        self.monitor = monitor
    }

    // MARK: Pasteboard

    /// Copies one or more clips. Several text clips are joined into one string; images and files become separate items.
    func write(_ items: [ClipItem]) {
        var writers: [NSPasteboardWriting] = []
        let texts = items.filter { [.text, .richText, .url].contains($0.kind) }.compactMap { $0.text ?? $0.preview }
        if !texts.isEmpty {
            let pbItem = NSPasteboardItem()
            pbItem.setString(texts.joined(separator: "\n\n"), forType: .string)
            writers.append(pbItem)
        }
        for item in items {
            switch item.kind {
            case .image:
                if let w = imageWriter(for: item) { writers.append(w) }
            case .video:
                writers.append(contentsOf: videoURLs(for: item).map { $0 as NSURL })
            case .file:
                writers.append(contentsOf: item.fileURLs.map { $0 as NSURL })
            default: break
            }
        }
        commit(writers)
    }

    func writeImage(png: Data) {
        commit([imageWriter(png: png)])
    }

    func writeText(_ text: String) {
        let pbItem = NSPasteboardItem()
        pbItem.setString(text, forType: .string)
        commit([pbItem])
    }

    /// Markdown context for pasting into Claude / ChatGPT / GitHub, plus the screenshots as files.
    /// Returns the markdown that was written.
    @discardableResult
    func writeAIBundle(_ items: [ClipItem]) -> String {
        let dir = makeExportDirectory()
        var shot = 0
        var fileWriters: [NSPasteboardWriting] = []
        var md = "### Bug Analysis Context\n\n"

        for (index, item) in items.enumerated() {
            let n = index + 1
            let from = item.sourceApp.map { ", from \($0)" } ?? ""
            switch item.kind {
            case .image:
                shot += 1
                let name = "screenshot-\(shot).png"
                if let src = item.displayBlobName {
                    let dest = dir.appendingPathComponent(name)
                    try? FileManager.default.copyItem(at: storage.blobURL(src), to: dest)
                    fileWriters.append(dest as NSURL)
                }
                let size = item.pixelWidth > 0 ? ", \(item.pixelWidth)×\(item.pixelHeight)" : ""
                md += "- Item \(n): [Attached Screenshot \(shot): `\(name)`\(size)\(from)]\n"
                if let ocr = item.ocrText, !ocr.isEmpty {
                    let excerpt = ocr.count > 1200 ? String(ocr.prefix(1200)) + "\n…" : ocr
                    md += Self.indent("Text detected in screenshot:\n" + Self.fenced(excerpt)) + "\n"
                }
            case .url:
                md += "- Item \(n) (Link\(from)): \(item.text ?? item.preview)\n"
            case .video:
                let urls = videoURLs(for: item)
                md += "- Item \(n) (Video\(from)): " + urls.map { "`\($0.lastPathComponent)`" }.joined(separator: ", ") + "\n"
                fileWriters.append(contentsOf: urls.map { $0 as NSURL })
            case .file:
                md += "- Item \(n) (File\(from)): " + item.fileURLs.map { "`\($0.path)`" }.joined(separator: ", ") + "\n"
                fileWriters.append(contentsOf: item.fileURLs.map { $0 as NSURL })
            default:
                let text = (item.text ?? item.preview).trimmingCharacters(in: .newlines)
                if !text.contains("\n"), text.count <= 160, !text.contains("`") {
                    md += "- Item \(n) (Text\(from)): `\(text)`\n"
                } else {
                    md += "- Item \(n) (Text\(from)):\n" + Self.indent(Self.fenced(text)) + "\n"
                }
            }
        }
        let header = NSPasteboardItem()
        header.setString(md, forType: .string)
        commit([header] + fileWriters)
        return md
    }

    /// Copies the animated GIF companion of a recorded clip (when available).
    func writeGIF(for item: ClipItem) {
        guard let gifName = item.renderedBlobName else { return }
        let src = storage.blobURL(gifName)
        guard FileManager.default.fileExists(atPath: src.path) else { return }
        let dest = makeExportDirectory().appendingPathComponent("clip-\(Self.stampFormatter.string(from: item.createdAt)).gif")
        try? FileManager.default.copyItem(at: src, to: dest)
        commit([dest as NSURL])
    }

    /// `![bug](bug-….gif)` for GitHub issues, plus a nicely named copy of the file so it can be dropped/pasted into the issue.
    func writeMarkdownEmbed(for item: ClipItem) {
        let src: URL? = {
            if let gif = item.renderedBlobName {
                let u = storage.blobURL(gif)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
            if let mp4 = item.blobName {
                let u = storage.blobURL(mp4)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
            return item.fileURLs.first(where: { FileManager.default.fileExists(atPath: $0.path) })
        }()
        guard let src else { return }
        let stamp = Self.stampFormatter.string(from: item.createdAt)
        let name = "bug-\(stamp).\(src.pathExtension)"
        let dest = makeExportDirectory().appendingPathComponent(name)
        try? FileManager.default.copyItem(at: src, to: dest)
        let md = NSPasteboardItem()
        md.setString("![bug](\(name))", forType: .string)
        commit([md, dest as NSURL])
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f
    }()

    /// Resolves `.video` clips to MP4 files. For ClipStick recordings (`blobName` set), exports a clean-named `.mp4` copy
    /// so apps never treat a companion `.gif` as an image or show raw UUID filenames.
    private func videoURLs(for item: ClipItem, in dir: URL? = nil) -> [URL] {
        if let blob = item.blobName {
            let src = storage.blobURL(blob)
            if FileManager.default.fileExists(atPath: src.path) {
                let d = dir ?? makeExportDirectory()
                let ext = item.blobExt ?? (src.pathExtension.isEmpty ? "mp4" : src.pathExtension)
                let dest = d.appendingPathComponent("clip-\(Self.stampFormatter.string(from: item.createdAt)).\(ext)")
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                    return [dest]
                }
                return [src]
            }
        }
        return item.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Export (drag & drop)

    func makeExportDirectory() -> URL {
        let dir = storage.exportsURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Real files for the given clips: annotated PNG copies for images, MP4 videos, and original paths for files.
    func exportFiles(for items: [ClipItem]) -> [URL] {
        var urls: [URL] = []
        var dir: URL?
        var shot = 0
        for item in items {
            switch item.kind {
            case .image:
                guard let src = item.displayBlobName else { continue }
                shot += 1
                let d = dir ?? makeExportDirectory()
                dir = d
                let dest = d.appendingPathComponent("screenshot-\(shot).png")
                if (try? FileManager.default.copyItem(at: storage.blobURL(src), to: dest)) != nil { urls.append(dest) }
            case .video:
                let d = dir ?? makeExportDirectory()
                dir = d
                urls.append(contentsOf: videoURLs(for: item, in: d))
            case .file:
                urls.append(contentsOf: item.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) })
            default: break
            }
        }
        return urls
    }

    // MARK: Internals

    private func commit(_ writers: [NSPasteboardWriting]) {
        guard !writers.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(writers)
        monitor.syncChangeCount()
    }

    private func imageWriter(for item: ClipItem) -> NSPasteboardItem? {
        guard let name = item.displayBlobName, let png = try? Data(contentsOf: storage.blobURL(name)) else { return nil }
        return imageWriter(png: png)
    }

    private func imageWriter(png: Data) -> NSPasteboardItem {
        let pbItem = NSPasteboardItem()
        pbItem.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation { pbItem.setData(tiff, forType: .tiff) }
        return pbItem
    }

    private static func fenced(_ text: String) -> String {
        let fence = text.contains("```") ? "````" : "```"
        return "\(fence)\n\(text)\n\(fence)"
    }

    private static func indent(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n")
    }
}
