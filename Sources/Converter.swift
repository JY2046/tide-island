import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Format: String, CaseIterable, Identifiable {
    case jpg = "JPG", png = "PNG", heic = "HEIC", tiff = "TIFF", pdf = "PDF"
    var id: String { rawValue }
    var type: UTType {
        switch self {
        case .jpg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .tiff: return .tiff
        case .pdf: return .pdf
        }
    }
}

enum ConversionError: String, LocalizedError {
    case unreadable = "无法读取原图"
    case large = "超过 6000 万像素"
    case animated = "多帧图片仅可中转"
    case encode = "编码失败，请换格式"
    var errorDescription: String? { rawValue }
}

enum Converter {
    static func preview(_ url: URL) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = thumbnail(src, 128) else { return nil }
        return NSImage(cgImage: img, size: .zero)
    }
    static func thumbnail(_ src: CGImageSource, _ maxSize: Int) -> CGImage? {
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                        kCGImageSourceCreateThumbnailWithTransform:true,
                                        kCGImageSourceThumbnailMaxPixelSize:maxSize]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
    }
    static func convert(_ url: URL, to format: Format, in folder: URL) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw ConversionError.unreadable }
        guard CGImageSourceGetCount(src) == 1 else { throw ConversionError.animated }
        guard w <= 60_000_000 / h else { throw ConversionError.large }
        guard var image = thumbnail(src, max(w,h)) else { throw ConversionError.unreadable }
        let rect = CGRect(x:0, y:0, width:image.width, height:image.height)
        let data = NSMutableData()
        if format == .pdf {
            var media = rect
            guard let sink = CGDataConsumer(data: data), let pdf = CGContext(consumer:sink, mediaBox:&media, nil) else { throw ConversionError.encode }
            pdf.beginPDFPage(nil)
            pdf.draw(image, in:rect)
            pdf.endPDFPage()
            pdf.closePDF()
        } else {
            if format == .jpg || format == .heic {
                guard let ctx = CGContext(data:nil, width:image.width, height:image.height, bitsPerComponent:8,
                                          bytesPerRow:0, space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ConversionError.encode }
                ctx.setFillColor(CGColor(gray:1, alpha:1))
                ctx.fill(rect)
                ctx.draw(image, in:rect)
                guard let opaque = ctx.makeImage() else { throw ConversionError.encode }
                image = opaque
            }
            guard let dest = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else { throw ConversionError.encode }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality:0.92] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw ConversionError.encode }
        }
        guard data.length > 0 else { throw ConversionError.encode }
        try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
        let stem = url.deletingPathExtension().lastPathComponent
        for i in 1...10000 {
            let name = stem + (i == 1 ? "" : " \(i)") + "." + format.rawValue.lowercased()
            let result = folder.appendingPathComponent(name)
            do {
                try (data as Data).write(to:result, options:.withoutOverwriting)
                return result
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

struct TrayItem: Identifiable {
    let id = UUID()
    let url: URL
    var result: URL?
    var problem: String?
    var preview: NSImage?
    var shown: URL { result ?? url }
    var convertible: Bool {
        ["png","jpg","jpeg","heic","heif","bmp","tif","tiff","webp","gif","avif"].contains(url.pathExtension.lowercased()) && !url.hasDirectoryPath
    }
    func size(_ file: URL) -> String {
        guard let bytes = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize else { return "" }
        return ByteCountFormatter.string(fromByteCount:Int64(bytes), countStyle:.file)
    }
}

final class Tray: ObservableObject {
    @Published private(set) var items = [TrayItem]()
    @Published var format: Format = .jpg
    @Published private(set) var running = false
    @Published private(set) var progress = 0
    @Published var message = ""
    let folder: URL
    private let worker = DispatchQueue(label:"local.tide.images", qos:.userInitiated)
    init(folder: URL) { self.folder = folder }
    var candidates: [TrayItem] { items.filter(\.convertible) }
    func accept(_ board: NSPasteboard) -> Bool {
        let urls = board.readObjects(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return add(urls)
    }
    @discardableResult func add(_ urls: [URL]) -> Bool {
        guard !running else { return false }
        var additions = [TrayItem]()
        var existing = Set(items.map(\.url))
        message = ""
        for url in urls where url.isFileURL {
            let file = url.standardizedFileURL
            guard existing.insert(file).inserted else { continue }
            guard additions.count + items.count < 60 else { message = "中转区已满，最多 60 项"; break }
            let item = TrayItem(url:file)
            additions.append(item)
            if item.convertible {
                worker.async { [self] in
                    let thumb = autoreleasepool { Converter.preview(file) }
                    DispatchQueue.main.async { [weak self] in
                        if let i = self?.items.firstIndex(where: { $0.id == item.id }) { self?.items[i].preview = thumb }
                    }
                }
            }
        }
        items.insert(contentsOf:additions, at:0)
        return !urls.isEmpty
    }
    func clear() { if !running { items.removeAll(); message = "" } }
    func remove(_ item: TrayItem) { if !running { items.removeAll { $0.id == item.id }; message = "" } }
    func convert() {
        let jobs = candidates.map { ($0.id, $0.url) }
        guard !jobs.isEmpty, !running else { return }
        running = true
        progress = 0
        message = ""
        for i in items.indices { items[i].result = nil; items[i].problem = nil }
        let target = format
        let output = folder
        worker.async { [self] in
            for (id,url) in jobs {
                let result = autoreleasepool { Result { try Converter.convert(url, to:target, in:output) } }
                DispatchQueue.main.async { [weak self] in
                    guard let self, let i = self.items.firstIndex(where: { $0.id == id }) else { return }
                    switch result {
                    case .success(let out): self.items[i].result = out
                    case .failure(let e): self.items[i].problem = e.localizedDescription
                    }
                    self.progress += 1
                    if self.progress == jobs.count {
                        self.running = false
                        let count = self.items.filter { $0.result != nil }.count
                        self.message = count == jobs.count ? "已导出 \(count) 张" : "已导出 \(count) 张，\(jobs.count-count) 张失败"
                    }
                }
            }
        }
    }
}
