import AppKit

/// Orchestrates "Take Screenshot" (⌥S) and "Snap Text (OCR)" (⌥T):
/// Area drag selection → captures screen via ScreenCaptureKit → copies image or extracted OCR text to clipboard.
@MainActor
final class ScreenshotController {
    enum CaptureMode { case image, textOCR }

    private let writer: ClipboardWriter
    private let ingest: IngestService
    private var selecting = false

    var onCaptured: (() -> Void)?
    var onMessage: ((String) -> Void)?

    init(writer: ClipboardWriter, ingest: IngestService) {
        self.writer = writer
        self.ingest = ingest
    }

    func capture(mode: CaptureMode = .image) {
        guard !selecting else { return }
        guard ScreenRecorder.ensureScreenPermission(onMessage: onMessage) else { return }
        selecting = true
        RegionSelector.select { [weak self] selection in
            guard let self else { return }
            self.selecting = false
            guard let (screen, rect) = selection, rect.width >= 4, rect.height >= 4 else { return }
            Task { await self.process(screen: screen, rect: rect, mode: mode) }
        }
    }

    private func process(screen: NSScreen, rect: CGRect, mode: CaptureMode) async {
        do {
            let cgImage = try await ScreenRecorder.captureScreenshot(screen: screen, rect: rect)

            if mode == .textOCR {
                let text = await Task.detached(priority: .userInitiated) { OCRService.recognize(cgImage) }.value
                let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !trimmed.isEmpty, let extracted = text else {
                    NSSound(named: "Basso")?.play()
                    onMessage?("No readable text found in selected area")
                    return
                }
                writer.writeText(extracted)
                NSSound(named: "Tink")?.play()
                ingest.ingest(CaptureDraft(payload: .text(extracted), title: nil, sourceApp: "ClipStick (OCR)"))
                onMessage?("Copied extracted text to clipboard! (⌘V)")
                onCaptured?()
                return
            }

            guard let png = ImageProcessingService.pngData(cgImage) else { return }
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let title = "Screenshot \(f.string(from: Date()))"

            if Preferences.autoCopyScreenshotText {
                let text = await Task.detached(priority: .userInitiated) { OCRService.recognize(cgImage) }.value
                let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !trimmed.isEmpty, let extracted = text {
                    writer.writeText(extracted)
                    NSSound(named: "Tink")?.play()
                    ingest.ingest(CaptureDraft(payload: .imageData(png), title: title, sourceApp: "ClipStick"))
                    onMessage?("Screenshot saved & text copied! (⌘V)")
                    onCaptured?()
                    return
                }
                // Smart fallback: no text detected → keep the image on the clipboard instead of wiping it.
                writer.writeImage(png: png)
                NSSound(named: "Tink")?.play()
                ingest.ingest(CaptureDraft(payload: .imageData(png), title: title, sourceApp: "ClipStick"))
                onMessage?("No text found — screenshot copied as image! (⌘V)")
                onCaptured?()
                return
            }

            writer.writeImage(png: png)
            NSSound(named: "Tink")?.play()
            ingest.ingest(CaptureDraft(payload: .imageData(png), title: title, sourceApp: "ClipStick"))
            onMessage?("Screenshot copied to clipboard! (⌘V)")
            onCaptured?()
        } catch {
            ScreenRecorder.presentErrorAlert(
                title: mode == .textOCR ? "Couldn't extract text" : "Couldn't take screenshot",
                error: error
            )
        }
    }
}
