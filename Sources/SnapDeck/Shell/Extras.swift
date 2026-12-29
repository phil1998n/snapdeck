import SwiftUI
import UniformTypeIdentifiers

extension Coordinator {
    func cutout(_ item: Shot) {
        guard !item.doc.hasRedactions, !suspended else { return }
        guard !cutting else { error(DeckFailure.busy); return }
        let generation = sessionGeneration
        let revision = item.doc.revision
        do {
            let frame = try store.render(item)
            cutting = true
            Task {
                defer { cutting = false }
                do {
                    let result = try await Task.detached(priority: .userInitiated) { try Cutout.removeBorder(frame) }.value
                    guard generation == sessionGeneration, !suspended, item.doc.revision == revision, item.doc.pendingRegion == nil,
                          store.isLive(item) else { return }
                    accept(.init(image: result,mode: item.mode == .text ? .region : item.mode),open: true)
                } catch { self.error(error) }
            }
        } catch { self.error(error) }
    }

    func showGIF() {
        if let movieWindow { NSApp.activate(); movieWindow.makeKeyAndOrderFront(nil); return }
        let w = window(tr("GIF erstellen","Create GIF"),size: CGSize(width: 720,height: 540),
                       view: GIFComposer(app: self,store: store))
        w.contentMinSize = CGSize(width: 540,height: 420)
        w.onClose = { [weak self] in self?.movieWindow = nil }
        movieWindow = w
    }
}

struct GIFComposer: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var store: DeckStore
    @LocalState private var ids = [UUID]()
    @LocalState private var seconds = 0.75
    @LocalState private var exporting = false
    private var selected: [Shot] {
        ids.compactMap { id in store.all.first { $0.id == id } }
    }
    private var pixels: CGFloat {
        selected.reduce(0) { $0 + $1.doc.outputSize.width * $1.doc.outputSize.height }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(tr("Bilder in der gewünschten Reihenfolge anklicken.","Click images in playback order.")).font(.headline)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 146),spacing: 12)], spacing: 16) {
                    ForEach(store.all.reversed()) { item in
                        let index = ids.firstIndex(of: item.id)
                        Button {
                            if let index { ids.remove(at: index) }
                            else if ids.count < 24 { ids.append(item.id) }
                        } label: {
                            VStack(alignment: .leading) {
                                Thumbnail(item: item).frame(height: 106)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(index == nil ? .clear : Color.sdYellow,lineWidth: 3))
                                    .overlay(alignment: .topLeading) {
                                        if let index {
                                            Text(String(index+1)).bold().foregroundStyle(Color.sdInk)
                                                .frame(width: 26,height: 26).background(Color.sdYellow,in: Circle()).padding(6)
                                        }
                                    }
                                Text(item.title).font(.caption)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(4)
            }
            HStack {
                Text(tr("Sekunden pro Bild","Seconds per frame"))
                Slider(value: $seconds,in: 0.1...5,step: 0.05)
                Text(seconds.formatted(.number.precision(.fractionLength(2)))).monospacedDigit()
            }
            Text(tr("Endlosschleife · weißer Hintergrund · maximal 1536 px · 2 bis 24 Bilder",
                    "Loop forever · white background · up to 1536 px · 2 to 24 frames")).foregroundStyle(.secondary)
            HStack {
                Button(tr("Auswahl aufheben","Clear Selection")) { ids.removeAll() }
                Spacer()
                if exporting { ProgressView().controlSize(.small) }
                if pixels > 64_000_000 { Text(tr("Über 64 MP","Over 64 MP")).foregroundStyle(.red) }
                ActionChip(symbol: "tray.and.arrow.down",title: tr("GIF sichern …","Save GIF…"),text: true,yellow: true) { save() }
                    .disabled(selected.count < 2 || pixels > 64_000_000)
            }
        }.disabled(exporting).padding(22).padding(.top,30)
            .onChange(of: store.all.map(\.id)) { _,live in ids.removeAll { !live.contains($0) } }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = Destination.filename("gif")
        panel.directoryURL = app.folder
        let generation = app.sessionGeneration
        let owner = app.movieWindow
        let expected = ids
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let shots = selected
        guard expected == shots.map(\.id) else { app.error(DeckFailure.expired); return }
        let revisions = shots.map { $0.doc.revision }
        let interval = seconds
        let output: ImageIOService.ApprovedOutput
        do { output = try .init(url,allowReplacement: true) }
        catch { app.error(error); return }
        exporting = true
        app.movieExports += 1
        Task {
            defer { exporting = false; app.movieExports -= 1; app.finishPendingQuit() }
            do {
                try Destination.check(url.deletingLastPathComponent())
                let frames = try shots.map { try store.render($0) }
                let data = try await Task.detached(priority: .userInitiated) {
                    try DeckGIF.export(frames, seconds: interval)
                }.value
                guard generation == app.sessionGeneration, !app.suspended, owner === app.movieWindow, owner?.isVisible == true, expected == selected.map(\.id),
                      revisions == shots.map({ $0.doc.revision }), shots.allSatisfy({ store.isLive($0) && $0.doc.pendingRegion == nil })
                else { throw DeckFailure.expired }
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try ImageIOService.prepare(data,for: output)
                }.value
                try prepared.commit {
                    generation == app.sessionGeneration && !app.suspended && owner === app.movieWindow &&
                    owner?.isVisible == true && expected == selected.map(\.id) &&
                    revisions == shots.map({ $0.doc.revision }) &&
                    shots.allSatisfy { store.isLive($0) && $0.doc.pendingRegion == nil }
                }
                owner?.close()
                app.notify(tr("GIF gesichert","GIF saved"))
            } catch { app.error(error) }
        }
    }
}
