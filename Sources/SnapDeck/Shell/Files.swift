import SwiftUI
import UniformTypeIdentifiers

enum DeckFailure: LocalizedError {
    case unavailable, tooLarge, full, folder, expired, wrongType, busy
    var errorDescription: String? {
        switch self {
        case .unavailable: return tr("Das Bild konnte nicht erstellt werden.", "Could not create the image.")
        case .tooLarge: return tr("Das Bild überschreitet das Speicherlimit.", "The image exceeds the memory limit.")
        case .full: return tr("Deck voll. Bitte bearbeitete Aufnahmen sichern und entfernen oder Pins lösen. Das neue Bild wurde nicht übernommen.", "Deck full. Save and remove edited shots or unpin images. The new image was not added.")
        case .folder: return tr("Bitte wähle einen verfügbaren lokalen Ordner außerhalb von Cloud-Speichern.", "Choose an available local folder outside cloud storage.")
        case .wrongType: return tr("Die Dateiendung passt nicht zum Ausgabeformat. Wähle den Dateinamen erneut.", "The file extension does not match the output format. Choose a new filename.")
        case .busy: return tr("Eine Bildverarbeitung läuft bereits. Bitte warte kurz.", "An image operation is already in progress. Please wait.")
        case .expired: return tr("Die Aufnahme ist abgelaufen.", "This shot has expired.")
        }
    }
}

enum Destination {
    static func format(_ preferred: String?, masked: Bool = false) -> String {
        guard !masked, let preferred, ["png","jpg","heic","tiff"].contains(preferred) else { return "png" }
        return preferred
    }

    static func matches(_ url: URL, format: String) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == format || (ext == "jpeg" && format == "jpg") || (ext == "tif" && format == "tiff")
    }

    static func identity(_ folder: URL) throws -> String {
        try check(folder)
        var info = stat()
        guard Darwin.lstat(folder.resolvingSymlinksInPath().path,&info) == 0,
              info.st_mode & S_IFMT == S_IFDIR else { throw DeckFailure.folder }
        return String(info.st_dev) + "-" + String(info.st_ino)
    }

    static func check(_ folder: URL) throws {
        guard folder.isFileURL, ["", "localhost"].contains(folder.host ?? "") else { throw DeckFailure.folder }
        let url = folder.resolvingSymlinksInPath()
        let info = try url.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey, .isUbiquitousItemKey])
        let paths = (folder.pathComponents + url.pathComponents).map { $0.lowercased() }
        let providers = ["mobile documents", "cloudstorage", "nextcloud", "dropbox", "icloud drive",
                         "onedrive", "google drive", "googledrive", "owncloud", "synologydrive"]
        guard info.isDirectory == true, info.volumeIsLocal == true, info.isUbiquitousItem != true,
              !paths.contains(where: { name in providers.contains { provider in
                  name == provider || name.hasPrefix(provider + " ") || name.hasPrefix(provider + "-") || name.hasPrefix(provider + "_")
              } })
        else { throw DeckFailure.folder }
    }

    static func filename(_ ext: String, date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "SnapDeck " + f.string(from: date) + " " + UUID().uuidString.prefix(6) + "." + ext
    }

    static func save(_ image: CGImage, to url: URL, overwrite: Bool = false) throws {
        try check(url.deletingLastPathComponent())
        try ImageIOService.write(image, to: url, overwrite: overwrite)
    }
}

// AppKit retains the promise until the receiver finishes. No staging files or source URLs.
final class ShotPromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    private let image: CGImage
    private let name = Destination.filename("png")
    init(image: CGImage) {
        self.image = image
        super.init()
        fileType = UTType.png.identifier
        delegate = self
    }
    required init?(coder: NSCoder) { nil }
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        guard Destination.matches(url, format: "png") else { completionHandler(DeckFailure.wrongType); return }
        do { try Destination.save(image, to: url); completionHandler(nil) }
        catch { completionHandler(error) }
    }
    private static let writes: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        return q
    }()
    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { Self.writes }
}

struct DragHandle: NSViewRepresentable {
    let itemID: UUID
    let source: () throws -> CGImage
    let click: () -> Void
    let failure: (Error) -> Void
    func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateNSView(_ view: Surface, context: Context) { view.control = self }

    final class Surface: NSView, NSDraggingSource {
        override var mouseDownCanMoveWindow: Bool { false }
        var control: DragHandle? {
            didSet { if oldValue?.itemID != control?.itemID { start = nil } }
        }
        var start: NSPoint?
        private weak var dragPanel: DeckPanel?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
        override func mouseUp(with event: NSEvent) {
            if start != nil { control?.click() }
            start = nil
        }
        override func mouseDragged(with event: NSEvent) {
            guard let p = start, let control,
                  hypot(event.locationInWindow.x-p.x, event.locationInWindow.y-p.y) > 4 else { return }
            start = nil
            do {
                let image = try control.source()
                let drag = NSDraggingItem(pasteboardWriter: ShotPromise(image: image))
                let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
                let size = CGSize(width: CGFloat(image.width)*scale, height: CGFloat(image.height)*scale)
                let rect = CGRect(x: bounds.midX-size.width/2, y: bounds.midY-size.height/2, width: size.width, height: size.height)
                drag.setDraggingFrame(rect, contents: NSImage(cgImage: image, size: size))
                dragPanel = window as? DeckPanel
                dragPanel?.dragChanged(true)
                beginDraggingSession(with: [drag], event: event, source: self)
            } catch { control.failure(error) }
        }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            dragPanel?.dragChanged(false)
            dragPanel = nil
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    }
}
