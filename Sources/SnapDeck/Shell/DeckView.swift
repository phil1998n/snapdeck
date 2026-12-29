import SwiftUI

struct DeckView: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var store: DeckStore
    let wide: Bool
    var interactive = true
    @LocalState private var hovered: UUID?
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Group {
            if wide { fan.environment(\.colorScheme, .dark) }
            else if let top = store.deck.first { pile(top) }
        }
    }

    private func glass(radius: CGFloat) -> some View {
        DeckGlass(radius: radius, live: interactive, reduceTransparency: reduceTransparency,
                  strong: contrast == .increased)
    }

    private func pile(_ item: Shot) -> some View {
        let color = scheme == .dark ? Color.sdDark : .white
        return ZStack(alignment: .bottom) {
            ForEach([2,1],id: \.self) { i in
                if store.deck.count > i {
                    // Keep the backs out of the live glass behind the preview and controls.
                    RoundedRectangle(cornerRadius: 16)
                        .fill(color.opacity(reduceTransparency ? 1 : 0.80))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.42)))
                        .frame(width: 290-CGFloat(i)*32, height: 40)
                        .shadow(color: .black.opacity(0.20), radius: 7, y: 2)
                        .frame(height: 258, alignment: .top)
                        .offset(y: -CGFloat(i)*19)
                }
            }
            VStack(spacing: 8) {
                preview(item).frame(height: 206)
                actions(item)
            }.padding(8).frame(width: 290)
                .background {
                    glass(radius: 17)
                        .shadow(color: .black.opacity(0.19), radius: 8, y: 2)
                }
                .overlay(alignment: .topTrailing) {
                    if store.deck.count > 1 {
                        Button { app.showDeck(true) } label: {
                            Text(String(store.deck.count)).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.sdInk)
                                .frame(width: 26,height: 26).background(Color.sdYellow,in: Circle())
                                .overlay(Circle().stroke(color,lineWidth: 3))
                        }.buttonStyle(.plain).offset(x: 4,y: -5).accessibilityLabel(tr("Deck auffächern","Expand Deck")).help(tr("Deck auffächern","Expand Deck"))
                    }
                }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom,10)
    }

    private var fan: some View {
        VStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "square.stack.3d.up")
                Text(String(store.deck.count)).fontWeight(.semibold)
                    .accessibilityLabel(String(store.deck.count) + tr(" im Deck"," in Deck"))
                Spacer(minLength: 0)
                ActionChip(symbol: "doc.on.doc", title: tr("Alle kopieren","Copy All")) { app.copyAll() }
                ActionChip(symbol: "rectangle.split.1x2", title: tr("Zusammenfügen","Combine")) { app.combine() }
                ActionChip(symbol: "tray.and.arrow.down", title: tr("Alle sichern","Save All")) { app.save(store.deck) }
                ActionChip(symbol: "trash", title: tr("Leeren","Clear")) { app.clearVisibleDeck() }
                ActionChip(symbol: "chevron.down", title: tr("Einklappen","Collapse")) { app.showDeck(false) }
            }.frame(height: 32)
            if interactive {
                // Keep one scroll container throughout expansion. Anchor the latest
                // capture at the bottom, also on displays too short for every card.
                ScrollView(.vertical,showsIndicators: false) { cards }
                    .scrollIndicators(.never,axes: .vertical)
                    .scrollBounceBehavior(.basedOnSize,axes: .vertical)
                    .defaultScrollAnchor(.bottom)
            } else {
                // ImageRenderer cannot render an AppKit scroll view.
                cards.fixedSize(horizontal: false,vertical: true)
            }
        }.padding(12).frame(maxWidth: .infinity,maxHeight: .infinity,alignment: .bottom)
            .background { glass(radius: 20) }
            .clipped()
    }

    private var cards: some View {
        VStack(spacing: DeckLayout.gap) {
            ForEach(Array(store.deck.reversed())) { item in card(item) }
        }
    }

    private func card(_ item: Shot) -> some View {
        let selected = (hovered ?? store.deck.first?.id) == item.id
        let color = selected ? Color.sdYellow : Color.white.opacity(contrast == .increased ? 0.55 : 0.23)
        let outline = RoundedRectangle(cornerRadius: 13).strokeBorder(color,lineWidth: selected ? 2 : 1)
        return VStack(spacing: 4) {
            preview(item).frame(maxWidth: .infinity).frame(height: 138)
                .overlay(alignment: .topLeading) {
                    Text(item.title).font(.system(size: 11,weight: .medium)).lineLimit(1)
                        .padding(.horizontal,8).padding(.vertical,4)
                        .foregroundStyle(.white)
                        .background(Color.sdInk.opacity(reduceTransparency ? 1 : 0.85),in: Capsule()).padding(6)
                        .allowsHitTesting(false)
                }
            actions(item)
        }
        .padding(5).frame(height: DeckLayout.rowHeight)
        .background(Color.sdInk.opacity(reduceTransparency || contrast == .increased ? 1 : 0.55),
                    in: RoundedRectangle(cornerRadius: 13))
        .overlay(outline.allowsHitTesting(false))
        .onHover { over in if over { hovered = item.id } }
    }

    private func preview(_ item: Shot) -> some View {
        Thumbnail(item: item)
            .overlay {
                if interactive { DragHandle(itemID: item.id,source: { try store.render(item) }, click: { app.edit(item) }, failure: app.error) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.edit(item) }
            .accessibilityAction(named: Text(tr("Kopieren","Copy"))) { app.copy(item) }
            .accessibilityAction(named: Text(tr("Sichern","Save"))) { app.save([item]) }
            .help(tr("Zum Bearbeiten klicken oder als PNG ziehen", "Click to edit or drag as PNG"))
            .overlay(alignment: .top) {
                if let note = app.note { Text(note).padding(6).background(.regularMaterial,in: Capsule()).padding(8) }
            }
    }

    private func actions(_ item: Shot) -> some View {
        HStack(spacing: 4) {
            ActionChip(symbol: "doc.on.doc", title: tr("Kopieren","Copy"), text: true, yellow: true) { app.copy(item) }
            Spacer(minLength: 0)
            ActionChip(symbol: "pencil",title: tr("Bearbeiten","Edit")) { app.edit(item) }
            ActionChip(symbol: app.pins[item.id] == nil ? "pin" : "pin.fill",title: tr("Anheften / lösen","Pin / Unpin")) { app.pin(item) }
            ActionChip(symbol: "tray.and.arrow.down",title: tr("Sichern","Save")) { app.save([item]) }
            ActionChip(symbol: "xmark", title: store.cache ? tr("Ausblenden","Dismiss") : tr("Entfernen","Remove")) { store.dismiss(item) }
        }
    }
}

// One backdrop per panel. The scrolling cards use flat tints so they never
// sample one another or require a separate blur for each screenshot.
struct DeckGlass: View {
    let radius: CGFloat
    let live: Bool
    let reduceTransparency: Bool
    let strong: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint: Color = scheme == .dark ? .sdDark : .white
        ZStack {
            if reduceTransparency {
                shape.fill(tint)
            } else if live {
                backdrop(shape)
                shape.fill(tint.opacity(strong ? 0.66 : 0.24))
            } else {
                // A detached ImageRenderer has no desktop for the material to sample.
                shape.fill(tint.opacity(strong ? 0.96 : 0.86))
            }
            shape.fill(LinearGradient(colors: [.white.opacity(0.12), .clear, .white.opacity(0.04)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            if strong {
                shape.strokeBorder(Color.primary.opacity(0.68), lineWidth: 1.5)
            } else {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.68), .white.opacity(0.14),
                                                          .white.opacity(0.36)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func backdrop(_ shape: RoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
        #else
        shape.fill(.regularMaterial)
        #endif
    }
}

@MainActor struct DeckBatch {
    let shots: [Shot]
    private let revisions: [UInt64]

    init(_ store: DeckStore) {
        shots = store.deck
        revisions = shots.map { $0.doc.revision }
    }

    func current(in store: DeckStore) -> Bool {
        !shots.isEmpty && shots.map(\.id) == store.deck.map(\.id) &&
        revisions == shots.map { $0.doc.revision } &&
        shots.allSatisfy { store.isLive($0) && $0.doc.pendingRegion == nil }
    }

    func combined(in store: DeckStore) throws -> CaptureResult {
        guard shots.allSatisfy({ $0.doc.pendingRegion == nil }) else { throw CanvasError.pendingRegion }
        guard current(in: store) else { throw DeckFailure.expired }
        let sizes = shots.map { $0.doc.outputSize }
        let width = Int(sizes.map(\.width).max() ?? 0)
        let height = Int(sizes.reduce(0) { $0 + $1.height })
        try ImageIOService.validateSize(width: width,height: height)
        guard let c = CGContext(data: nil,width: width,height: height,bitsPerComponent: 8,bytesPerRow: width*4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw DeckFailure.unavailable }
        var y = 0
        for item in shots {
            let frame = try store.render(item)
            c.draw(frame,in: CGRect(x: 0,y: y,width: frame.width,height: frame.height))
            y += frame.height
        }
        guard let out = c.makeImage(), current(in: store) else { throw DeckFailure.expired }
        return .init(image: out,mode: .region,containsRedactions: shots.contains { $0.doc.hasRedactions })
    }
}

extension Coordinator {
    func confirmRemoval(_ count: Int) -> Bool {
        let alert = NSAlert()
        alert.messageText = tr("Aufnahmen endgültig entfernen?", "Permanently remove shots?") + " (\(count))"
        alert.informativeText = tr("Ungesicherte Änderungen gehen verloren.", "Unsaved edits will be lost.")
        alert.addButton(withTitle: tr("Abbrechen","Cancel"))
        alert.addButton(withTitle: tr("Entfernen","Remove"))
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }

    func clearVisibleDeck() {
        let ids = store.deck.map(\.id)
        guard store.cache || confirmRemoval(ids.count), store.deck.map(\.id) == ids else { return }
        store.clearDeck()
    }

    func copyAll() {
        guard !suspended, !store.deck.isEmpty else { return }
        guard !copying else { error(DeckFailure.busy); return }
        let batch = DeckBatch(store)
        guard batch.shots.allSatisfy({ $0.doc.pendingRegion == nil }) else { error(CanvasError.pendingRegion); return }
        guard batch.shots.reduce(0, { $0 + $1.doc.outputSize.width * $1.doc.outputSize.height }) <= 48_000_000
        else { error(DeckFailure.tooLarge); return }
        let pb = NSPasteboard.general
        let revision = pb.changeCount
        let token = UUID()
        copyToken = token
        copying = true
        Task {
            defer { copying = false }
            do {
                var items = [NSPasteboardItem]()
                for shot in batch.shots {
                    guard !suspended, copyToken == token, revision == pb.changeCount, batch.current(in: store) else { return }
                    let frame = try store.render(shot)
                    let png = try await Task.detached(priority: .userInitiated) { try ImageIOService.clipboardPNG(frame) }.value
                    let item = NSPasteboardItem()
                    guard item.setData(png.bytes,forType: .png) else { throw MediaIssue.clipboard }
                    items.append(item)
                }
                guard !suspended, copyToken == token, revision == pb.changeCount, batch.current(in: store) else { return }
                pb.prepareForNewContents(with: .currentHostOnly)
                guard pb.writeObjects(items) else { throw MediaIssue.clipboard }
                notify(tr("Alle kopiert","All copied"))
            } catch { self.error(error) }
        }
    }

    func combine() {
        guard !suspended else { return }
        do { accept(try DeckBatch(store).combined(in: store),open: true) }
        catch { self.error(error) }
    }
}
