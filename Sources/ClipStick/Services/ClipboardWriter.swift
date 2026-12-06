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

    /// Copies one or more clips across Finder, browsers, chat apps, rich editors, and plain-text inputs.
    /// Returns true if at least one item was written to the pasteboard.
    @discardableResult
    func write(_ items: [ClipItem]) -> Bool {
        guard !items.isEmpty else { return false }
        if items.count == 1, let item = items.first {
            var writers: [NSPasteboardWriting] = []
            switch item.kind {
            case .text, .richText, .url:
                let s = item.text ?? item.preview
                if !s.isEmpty {
                    let pbItem = NSPasteboardItem()
                    pbItem.setString(s, forType: .string)
                    writers.append(pbItem)
                }
            case .image:
                if let w = imageWriter(for: item) { writers.append(w) }
            case .video:
                writers.append(contentsOf: videoURLs(for: item).map { $0 as NSURL })
            case .file:
                writers.append(contentsOf: existingFileURLs(for: item).map { $0 as NSURL })
            }
            return commit(writers)
        }

        let texts = items.filter { [.text, .richText, .url].contains($0.kind) }.compactMap { $0.text ?? $0.preview }
        let exported = exportFiles(for: items)

        // Multi-media/files only (no text): write pure NSURL array so Finder, WhatsApp, Slack, Discord,
        // ChatGPT, Claude, and Notes receive every selected image/video/file instead of stopping at item 0.
        if texts.isEmpty {
            return commit(exported.map { $0 as NSURL })
        }

        // Text-only or Mixed (Text + Images/Videos/Files):
        // Item 0 gets plain `.string` (for code/chat inputs) + `.rtfd` (so Notes/Mail/Pages paste text + inline images).
        let pbItem = NSPasteboardItem()
        pbItem.setString(texts.joined(separator: "\n\n"), forType: .string)
        if !exported.isEmpty, let rtfd = rtfdData(for: items) {
            pbItem.setData(rtfd, forType: .rtfd)
        }
        return commit([pbItem] + exported.map { $0 as NSURL })
    }

    func writeImage(png: Data) {
        commit([imageWriter(png: png)])
    }

    func writeText(_ text: String) {
        let pbItem = NSPasteboardItem()
        pbItem.setString(text, forType: .string)
        commit([pbItem])
    }

    /// Markdown context for pasting into Claude / ChatGPT / GitHub / Notes, plus the screenshots & videos as files.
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
                var attached = false
                if let src = item.displayBlobName {
                    let srcURL = storage.blobURL(src)
                    let dest = dir.appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath: srcURL.path),
                       (try? FileManager.default.copyItem(at: srcURL, to: dest)) != nil {
                        fileWriters.append(dest as NSURL)
                        attached = true
                    }
                }
                let size = item.pixelWidth > 0 ? ", \(item.pixelWidth)×\(item.pixelHeight)" : ""
                md += attached
                    ? "- Item \(n): [Attached Screenshot \(shot): `\(name)`\(size)\(from)]\n"
                    : "- Item \(n): [Missing Screenshot \(shot)\(size)\(from)]\n"
                if let ocr = item.ocrText, !ocr.isEmpty {
                    let excerpt = ocr.count > 1200 ? String(ocr.prefix(1200)) + "\n…" : ocr
                    md += Self.indent("Text detected in screenshot:\n" + Self.fenced(excerpt)) + "\n"
                }
            case .url:
                md += "- Item \(n) (Link\(from)): \(item.text ?? item.preview)\n"
            case .video:
                let urls = videoURLs(for: item, in: dir)
                md += "- Item \(n) (Video\(from)): " + (urls.isEmpty ? "`missing`" : urls.map { "`\($0.lastPathComponent)`" }.joined(separator: ", ")) + "\n"
                fileWriters.append(contentsOf: urls.map { $0 as NSURL })
            case .file:
                let urls = existingFileURLs(for: item)
                md += "- Item \(n) (File\(from)): " + (urls.isEmpty ? "`missing`" : urls.map { "`\($0.path)`" }.joined(separator: ", ")) + "\n"
                fileWriters.append(contentsOf: urls.map { $0 as NSURL })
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
        if !fileWriters.isEmpty, let rtfd = rtfdData(for: items, prefixText: md) {
            header.setData(rtfd, forType: .rtfd)
        }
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

    private func existingFileURLs(for item: ClipItem) -> [URL] {
        item.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func uniqueDestination(in dir: URL, base: String, ext: String) -> URL {
        let first = dir.appendingPathComponent("\(base).\(ext)")
        if !FileManager.default.fileExists(atPath: first.path) { return first }
        var n = 2
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(base)-\(n).\(ext)").path) { n += 1 }
        return dir.appendingPathComponent("\(base)-\(n).\(ext)")
    }

    /// Resolves `.video` clips to MP4 files. For ClipStick recordings (`blobName` set), exports a clean-named `.mp4` copy
    /// so apps never treat a companion `.gif` as an image or show raw UUID filenames.
    private func videoURLs(for item: ClipItem, in dir: URL? = nil) -> [URL] {
        if let blob = item.blobName {
            let src = storage.blobURL(blob)
            if FileManager.default.fileExists(atPath: src.path) {
                let d = dir ?? makeExportDirectory()
                let ext = item.blobExt ?? (src.pathExtension.isEmpty ? "mp4" : src.pathExtension)
                let dest = uniqueDestination(in: d, base: "clip-\(Self.stampFormatter.string(from: item.createdAt))", ext: ext)
                if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                    return [dest]
                }
                return [src]
            }
        }
        return existingFileURLs(for: item)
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
                let srcURL = storage.blobURL(src)
                guard FileManager.default.fileExists(atPath: srcURL.path) else { continue }
                shot += 1
                let d = dir ?? makeExportDirectory()
                dir = d
                let dest = uniqueDestination(in: d, base: "screenshot-\(shot)", ext: "png")
                if (try? FileManager.default.copyItem(at: srcURL, to: dest)) != nil { urls.append(dest) }
            case .video:
                let d = dir ?? makeExportDirectory()
                dir = d
                urls.append(contentsOf: videoURLs(for: item, in: d))
            case .file:
                urls.append(contentsOf: existingFileURLs(for: item))
            default: break
            }
        }
        return urls
    }

    // MARK: Internals

    @discardableResult
    private func commit(_ writers: [NSPasteboardWriting]) -> Bool {
        guard !writers.isEmpty else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        let ok = pb.writeObjects(writers)
        monitor.syncChangeCount()
        return ok
    }

    /// Builds an `.rtfd` rich-text payload so Notes, Mail, TextEdit, and Pages paste both text and inline screenshots in order.
    private func rtfdData(for items: [ClipItem], prefixText: String? = nil) -> Data? {
        let attr = NSMutableAttributedString()
        var shot = 0
        func appendText(_ s: String) {
            if attr.length > 0 { attr.append(NSAttributedString(string: "\n\n")) }
            attr.append(NSAttributedString(string: s))
        }
        if let prefixText { appendText(prefixText) }
        for item in items {
            switch item.kind {
            case .text, .richText, .url:
                if prefixText == nil, let s = item.text ?? item.preview as String?, !s.isEmpty {
                    appendText(s)
                }
            case .image:
                guard let name = item.displayBlobName,
                      let png = try? Data(contentsOf: storage.blobURL(name)) else { continue }
                shot += 1
                if attr.length > 0 { attr.append(NSAttributedString(string: "\n\n")) }
                let fw = FileWrapper(regularFileWithContents: png)
                fw.preferredFilename = "screenshot-\(shot).png"
                let att = NSTextAttachment(fileWrapper: fw)
                attr.append(NSAttributedString(attachment: att))
            case .video, .file:
                if prefixText == nil {
                    let names = item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")
                    if !names.isEmpty { appendText("[\(names)]") }
                }
            }
        }
        guard attr.length > 0 else { return nil }
        return try? attr.data(from: NSRange(location: 0, length: attr.length),
                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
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
