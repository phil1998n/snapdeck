import AppKit
import Darwin
import ImageIO
import UniformTypeIdentifiers

enum MediaIssue: LocalizedError {
    case unsupported, notLocal, unreadable, tooLarge, encoding, clipboard, recognition

    var errorDescription: String? {
        switch self {
        case .unsupported:
            return tr("Bitte PNG, JPEG, TIFF oder HEIC wählen.", "Please choose PNG, JPEG, TIFF or HEIC.")
        case .notLocal:
            return tr("Bitte eine lokale Datei außerhalb von iCloud wählen.", "Choose a local file outside iCloud.")
        case .unreadable:
            return tr("Das Bild konnte nicht gelesen werden.", "Could not read the image.")
        case .tooLarge:
            return tr("Das Bild überschreitet das Größenlimit.", "The image exceeds the size limit.")
        case .encoding:
            return tr("Das Bild konnte nicht kodiert werden. Bitte PNG versuchen.",
                      "Could not encode the image. Please try PNG.")
        case .clipboard:
            return tr("Kopieren fehlgeschlagen.", "Copy failed.")
        case .recognition:
            return tr("Die lokale Erkennung ist fehlgeschlagen.", "Local recognition failed.")
        }
    }
}

enum ImageIOService {
    private static let maxBytes = 128 * 1024 * 1024

    static func validateSize(width: Int, height: Int) throws {
        guard (1...32768).contains(width), (1...32768).contains(height),
              width * height <= 48_000_000 else { throw MediaIssue.tooLarge }
    }

    private static func checkLocal(_ url: URL) throws {
        guard url.isFileURL, ["", "localhost"].contains(url.host ?? "") else {
            throw MediaIssue.notLocal
        }
        let values = try url.resolvingSymlinksInPath().resourceValues(
            forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey]
        )
        guard values.volumeIsLocal == true, values.isUbiquitousItem != true else {
            throw MediaIssue.notLocal
        }
    }

    // Decode just the primary frame. Normalize orientation once, at the import boundary.
    static func read(_ url: URL) throws -> CGImage {
        guard url.isFileURL, ["", "localhost"].contains(url.host ?? "") else { throw MediaIssue.notLocal }
        try Destination.check(url.deletingLastPathComponent())
        try Destination.check(url.resolvingSymlinksInPath().deletingLastPathComponent())
        try checkLocal(url)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw MediaIssue.unreadable
        }
        guard size <= maxBytes else { throw MediaIssue.tooLarge }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetCount(source) > 0 else { throw MediaIssue.unreadable }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { throw MediaIssue.unreadable }
        try validateSize(width: width, height: height)
        let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
        let image: CGImage?
        if orientation == 1 {
            image = CGImageSourceCreateImageAtIndex(source, index, options)
        } else {
            let rotate: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height)
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, index, rotate as CFDictionary)
        }
        guard let image, CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else {
            throw MediaIssue.unreadable
        }
        return try raster(image, opaque: false)
    }

    // Never pass an imported image or a cropped provider straight to ImageIO.
    // The newly allocated bitmap has no source path, EXIF, XMP, thumbnail or ancillary frames.
    private static func raster(_ image: CGImage, opaque: Bool) throws -> CGImage {
        try validateSize(width: image.width, height: image.height)
        let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: space, bitmapInfo: alpha.rawValue) else {
            throw MediaIssue.encoding
        }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if opaque {
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(rect)
        } else {
            context.clear(rect)
        }
        context.interpolationQuality = .none
        context.draw(image, in: rect)
        guard let clean = context.makeImage() else { throw MediaIssue.encoding }
        return clean
    }

    private static func encode(_ image: CGImage, type: UTType) throws -> Data {
        let lossy = type == .jpeg || type == .heic
        let clean = try raster(image, opaque: lossy)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { throw MediaIssue.encoding }
        var options: [CFString: Any] = [kCGImageDestinationEmbedThumbnail: false]
        if lossy { options[kCGImageDestinationLossyCompressionQuality] = 0.94 }
        CGImageDestinationAddImage(destination, clean, options as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length > 0 else { throw MediaIssue.encoding }
        return type == .png ? try pngWithoutMetadata(data as Data) : data as Data
    }

    // ImageIO can synthesize an eXIf chunk for a brand new sRGB bitmap.
    // Copy complete color and raster chunks, including their original CRCs.
    private static func pngWithoutMetadata(_ data: Data) throws -> Data {
        guard data.starts(with: [137,80,78,71,13,10,26,10]) else { throw MediaIssue.encoding }
        let allowed: Set<String> = ["IHDR","IDAT","IEND","sRGB","gAMA","cHRM","iCCP","pHYs","cICP","PLTE","tRNS"]
        var result = Data(data.prefix(8))
        result.reserveCapacity(data.count)
        var i = 8
        while i + 12 <= data.count {
            let count = data[i..<(i+4)].reduce(0) { $0 * 256 + Int($1) }
            let end = i + count + 12
            guard end <= data.count else { throw MediaIssue.encoding }
            let type = String(decoding: data[(i+4)..<(i+8)], as: UTF8.self)
            if allowed.contains(type) { result.append(data[i..<end]) }
            else if data[i+4] & 32 == 0 { throw MediaIssue.encoding }
            if type == "IEND" { return result }
            i = end
        }
        throw MediaIssue.encoding
    }

    static func png(_ image: CGImage) throws -> Data {
        try encode(image, type: .png)
    }

    static func write(_ image: CGImage, to url: URL, overwrite: Bool) throws {
        let type: UTType
        switch url.pathExtension.lowercased() {
        case "png": type = .png
        case "jpg", "jpeg": type = .jpeg
        case "tif", "tiff": type = .tiff
        case "heic": type = .heic
        default: throw MediaIssue.unsupported
        }
        try publish(type: type, count: 1, to: url, overwrite: overwrite) {
            try encode(image, type: type)
        }
    }

    static func writeGIF(_ movie: DeckGIF.Export, to url: URL, overwrite: Bool) throws {
        guard url.pathExtension.lowercased() == "gif" else { throw MediaIssue.unsupported }
        try publish(type: .gif, count: movie.frameCount, to: url, overwrite: overwrite) { movie.bytes }
    }

    private static func systemError(_ code: Int32) -> Error {
        if code == EEXIST { return CocoaError(.fileWriteFileExists) }
        return POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    /// Keep a directory descriptor across encoding, stage creation and publication.
    /// No subsequent file operation follows a changed directory alias or final symlink.
    private final class OutputDirectory {
        let fd: Int32
        let requested: URL
        let canonical: URL

        init(_ folder: URL) throws {
            try Destination.check(folder)
            requested = folder
            canonical = folder.resolvingSymlinksInPath().standardizedFileURL
            try Destination.check(canonical)
            fd = try canonical.withUnsafeFileSystemRepresentation { path in
                guard let path else { throw DeckFailure.folder }
                let handle = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
                guard handle >= 0 else { throw systemError(errno) }
                return handle
            }
        }

        deinit { _ = Darwin.close(fd) }

        func validate() throws {
            let current = requested.resolvingSymlinksInPath().standardizedFileURL
            guard current.path == canonical.path else { throw DeckFailure.folder }
            try Destination.check(current)
            // Confirm the directory still occupies its approved path and that the
            // descriptor was not moved into a synchronized folder during encoding.
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            let status = buffer.withUnsafeMutableBufferPointer { ptr in
                Darwin.fcntl(fd, F_GETPATH, ptr.baseAddress!)
            }
            guard status == 0 else { throw DeckFailure.folder }
            let actual = URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
            try Destination.check(actual)
            var held = stat(), named = stat()
            guard Darwin.fstat(fd, &held) == 0,
                  Darwin.lstat(current.path, &named) == 0,
                  held.st_dev == named.st_dev, held.st_ino == named.st_ino else { throw DeckFailure.folder }
        }

        func entry(_ name: String) throws -> stat? {
            var info = stat()
            if Darwin.fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return info }
            let code = errno
            if code == ENOENT { return nil }
            throw systemError(code)
        }
    }

    private static func publish(type: UTType, count: Int, to url: URL, overwrite: Bool,
                                encode: () throws -> Data) throws {
        try Task.checkCancellation()
        let name = url.lastPathComponent
        guard !url.hasDirectoryPath, !name.isEmpty, ![".", ".."].contains(name),
              !name.contains("/"), !name.utf8.contains(0) else { throw CocoaError(.fileWriteInvalidFileName) }
        let dir = try OutputDirectory(url.deletingLastPathComponent())
        try dir.validate()
        let existing = try dir.entry(name)
        if let existing {
            guard overwrite, (existing.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
                throw CocoaError(.fileWriteFileExists)
            }
        }

        let data = try encode()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetType(source) as String? == type.identifier,
              CGImageSourceGetCount(source) == count else { throw MediaIssue.encoding }
        try Task.checkCancellation()
        try dir.validate()
        let stage = ".SnapDeck-\(UUID().uuidString).tmp"
        let fd = Darwin.openat(dir.fd, stage, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw systemError(errno) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var published = false
        defer {
            if !published { _ = Darwin.unlinkat(dir.fd, stage, 0) }
        }
        try handle.write(contentsOf: data)
        try handle.synchronize()
        var written = stat()
        guard Darwin.fstat(fd, &written) == 0 else { throw systemError(errno) }
        try handle.close()
        try Task.checkCancellation()
        try dir.validate()
        guard let staged = try dir.entry(stage), staged.st_dev == written.st_dev,
              staged.st_ino == written.st_ino, staged.st_nlink == 1 else { throw MediaIssue.encoding }
        if let existing {
            guard let current = try dir.entry(name), existing.st_dev == current.st_dev,
                  existing.st_ino == current.st_ino, existing.st_size == current.st_size,
                  existing.st_ctimespec.tv_sec == current.st_ctimespec.tv_sec,
                  existing.st_ctimespec.tv_nsec == current.st_ctimespec.tv_nsec else {
                throw CocoaError(.fileWriteFileExists)
            }
        }
        // An initially absent name is always exclusive, including Save As.
        let flags: UInt32 = existing == nil ? UInt32(RENAME_EXCL) : 0
        guard Darwin.renameatx_np(dir.fd, stage, dir.fd, name, flags) == 0 else { throw systemError(errno) }
        published = true
    }

    @MainActor static func pasteboardItem(_ image: CGImage) throws -> NSPasteboardItem {
        let item = NSPasteboardItem()
        guard item.setData(try png(image), forType: .png) else { throw MediaIssue.clipboard }
        return item
    }

    /// Hand off sanitized PNG bytes from the encoding job without allowing the
    /// clipboard entry point to accept arbitrary source data or file references.
    struct ClipboardPNG: Sendable {
        let bytes: Data
        fileprivate init(_ bytes: Data) { self.bytes = bytes }
    }

    static func clipboardPNG(_ image: CGImage) throws -> ClipboardPNG {
        try ClipboardPNG(png(image))
    }

    @MainActor static func copyPNG(_ data: ClipboardPNG) throws {
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.setData(data.bytes, forType: .png) else { throw MediaIssue.clipboard }
    }

    @MainActor static func copy(_ image: CGImage) throws {
        try copyPNG(clipboardPNG(image))
    }
}
