import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ClipImage {
    enum Format: String, CaseIterable {
        case png, jpg, webp, avif, heic
        var type: String { UTType(filenameExtension: rawValue)?.identifier ?? "" }
        var label: String { self == .jpg ? "JPEG" : self == .webp ? "WebP" : rawValue.uppercased() }
        static var supported: [Format] {
            let available = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
            return allCases.filter { available.contains($0.type) }
        }
    }

    private static func source(_ item: ShelfItem) -> CGImageSource? {
        let src: CGImageSource?
        if let image = item.clipboardImage {
            src = CGImageSourceCreateWithData(image.data as CFData, nil)
        } else if let file = item.url, file.isFileURL {
            src = CGImageSourceCreateWithURL(file as CFURL, nil)
        } else { src = nil }
        return src
    }

    static func dimensions(_ item: ShelfItem) -> (width: Int, height: Int)? {
        guard let src = source(item),
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (info[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? (height, width) : (width, height)
    }

    static func load(_ item: ShelfItem, maxPixels: Int? = nil) throws -> CGImage {
        guard let src = source(item), let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, maxPixels != nil || width <= 48_000_000 / height,
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(maxPixels ?? Int.max, max(width, height))
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }

    static func mosaic(_ image: CGImage) -> CGImage? {
        let step = max(2, max(image.width, image.height) / 48)
        let w = max(1, image.width / step), h = max(1, image.height / step)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    static func render(_ image: CGImage, format: Format, percent: Double, strokes: [InkStroke],
                       crop: CGRect? = nil) throws -> Data {
        let scale = min(100, max(10, percent)) / 100
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        let size = CGSize(width: width, height: height)
        let rect = CGRect(origin: .zero, size: size)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        if format == .jpg {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(rect)
        }
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let pixels = strokes.contains { $0.tool == .mosaic } ? mosaic(image) : nil
        for stroke in strokes { stroke.draw(in: context, size: size, mosaic: pixels) }
        let bytes = NSMutableData()
        guard var result = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(bytes, format.type as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        if let crop {
            let area = crop.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
            guard let cropped = result.cropping(to: area) else { throw CocoaError(.fileWriteUnknown) }
            result = cropped
        }
        CGImageDestinationAddImage(destination, result, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return bytes as Data
    }

    static func text(in item: ShelfItem) async -> String {
        await Task.detached(priority: .utility) {
            guard let image = try? load(item, maxPixels: 3072) else { return "" }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ja-JP", "en-US"]
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: image).perform([request])
            return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
        }.value
    }
}

extension ShelfSession {
    func indexHistory() async {
        guard UserDefaults.standard.object(forKey: "cc.ocr") as? Bool != false else { return }
        for item in history.items.reversed() where item.clipboardImage != nil && item.recognizedText == nil {
            if Task.isCancelled { return }
            let result = await ClipImage.text(in: item)
            if Task.isCancelled { return }
            history.index(result, for: item.id)
        }
    }

    func sampleColor() {
        close()
        isChoosing = true
        colorSampler.show { [weak self] color in
            Task { @MainActor in
                guard let self else { return }
                self.isChoosing = false
                if let color = color?.usingColorSpace(.sRGB) {
                    let value = ClipColor(color.redComponent * 255, color.greenComponent * 255, color.blueComponent * 255)
                    self.showHistory(.text(value.string(.hex)))
                }
                self.present()
            }
        }
    }

    func captureText() {
        close()
        isChoosing = true
        Task {
            defer { isChoosing = false; present() }
            do {
                let data = try await Task.detached(priority: .userInitiated) { () -> Data? in
                    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                            attributes: [.posixPermissions: 0o700])
                    defer { try? FileManager.default.removeItem(at: dir) }
                    let url = dir.appendingPathComponent("region.png")
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-i", "-x", "-t", "png", url.path]
                    try capture.run()
                    capture.waitUntilExit()
                    guard capture.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) else { return nil }
                    return try Data(contentsOf: url)
                }.value
                guard let data else { announce("範囲選択を中止しました。必要なら画面収録の許可を確認してください。"); return }
                let text = await ClipImage.text(in: ShelfItem(clipboard: .picture(data, "png")))
                if text.isEmpty { announce("文字を認識できませんでした") }
                else { showHistory(.text(text)) }
            } catch { announce(error.localizedDescription) }
        }
    }
}
