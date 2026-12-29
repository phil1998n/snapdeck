import SwiftUI

struct EditorShell: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var store: DeckStore
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(spacing: 0) {
            if let current = app.active {
                EditorHeader(app: app, item: current, doc: current.doc).frame(height: 54)
                Divider()
                HStack(spacing: 0) {
                    VStack(spacing: 10) {
                        HStack { Text("Deck").bold(); Spacer(); Text(String(store.deck.count)).foregroundStyle(.secondary) }
                        ScrollView {
                            VStack(spacing: 10) {
                                ForEach(store.deck) { item in
                                    Button { app.edit(item) } label: {
                                        Thumbnail(item: item).frame(width: 86,height: 61)
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(item === current ? Color.sdYellow : .secondary.opacity(0.25),lineWidth: item === current ? 3 : 1))
                                    }.buttonStyle(.plain).accessibilityLabel(item.title).help(item.title)
                                }
                                Button { app.openImages() } label: {
                                    Image(systemName: "plus").frame(width: 86,height: 60)
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.secondary,style: StrokeStyle(dash: [4,3])))
                                }.buttonStyle(.plain).accessibilityLabel(tr("Bild importieren","Import Image")).help(tr("Bild importieren","Import Image"))
                            }.padding(4)
                        }
                    }.frame(width: 94).padding(12)
                    Divider()
                    EditorView(document: current.doc).id(ObjectIdentifier(current.doc))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }.background(scheme == .dark ? Color.sdDark : Color.sdLight)
    }
}

struct EditorHeader: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var item: Shot
    @ObservedObject var doc: CanvasDocument
    var body: some View {
        HStack(spacing: 7) {
            Text(tr("Aufnahme ","Shot ") + item.time).font(.system(size: 14,weight: .semibold))
            Text("\(Int(doc.outputSize.width)) × \(Int(doc.outputSize.height))").foregroundStyle(.secondary)
            Spacer()
            if let note = app.note { Text(note).foregroundStyle(.secondary) }
            ActionChip(symbol: "arrow.uturn.backward", title: tr("Rückgängig","Undo")) { doc.undo() }.disabled(!doc.canUndo)
            ActionChip(symbol: "arrow.uturn.forward", title: tr("Wiederholen","Redo")) { doc.redo() }.disabled(!doc.canRedo)
            Divider().frame(height: 20)
            ActionChip(symbol: "text.viewfinder", title: CaptureMode.text.command) { app.recognize(item) }
            ActionChip(symbol: "scissors", title: tr("Gleichfarbigen Rand freistellen · neue Kopie", "Remove solid border · new copy")) {
                app.cutout(item)
            }.disabled(doc.hasRedactions)
            ActionChip(symbol: "photo", title: tr("Bild einfügen","Insert Image")) { app.openImages(overlay: item) }.disabled(doc.pendingRegion != nil)
            ActionChip(symbol: app.pins[item.id] == nil ? "pin" : "pin.fill", title: tr("Anheften / lösen","Pin / Unpin")) { app.pin(item) }
            ActionChip(symbol: "square.and.arrow.up", title: tr("Sichern unter …","Save As…")) { app.save([item], as: true) }
            ActionChip(symbol: "tray.and.arrow.down", title: tr("Sichern","Save"), text: true) { app.save([item]) }
            ActionChip(symbol: "doc.on.doc", title: tr("Kopieren","Copy"), text: true, yellow: true) { app.copy(item) }
        }.padding(.leading, 86).padding(.trailing, 14).lineLimit(1)
            .onChange(of: doc.revision) { _,_ in if app.readingID == item.id { app.stopReading() } }
    }
}

struct LibraryView: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var store: DeckStore
    @LocalState private var filter = "all"
    @LocalState private var query = ""
    @LocalState private var matches = Set<UUID>()
    @LocalState private var looking = false
    @LocalState private var confirm = false
    static func heading(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return tr("Heute","Today") }
        if Calendar.current.isDateInYesterday(day) { return tr("Gestern","Yesterday") }
        return day.formatted(date: .abbreviated,time: .omitted)
    }

    private var results: [Shot] {
        store.all.filter { item in
            (filter == "all" || filter == item.mode.rawValue || (filter == "pins" && app.pins[item.id] != nil))
                && (query.isEmpty || item.title.localizedCaseInsensitiveContains(query) || matches.contains(item.id))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tr("Bibliothek","Library")).font(.headline).fixedSize()
                Spacer()
                HStack {
                    if looking { ProgressView().controlSize(.small) } else { Image(systemName: "magnifyingglass") }
                    TextField(tr("Nach Text in deinen Aufnahmen suchen","Search text in your shots"),text: $query).textFieldStyle(.plain)
                }.padding(8).frame(maxWidth: 420).background(.background, in: RoundedRectangle(cornerRadius: 9))
                Spacer()
                ActionChip(symbol: "viewfinder",title: tr("Neue Aufnahme","New Capture"),text: true,yellow: true) { app.begin(.region) }
            }.padding(.leading,84).padding(.trailing,18).frame(height: 58).background(.bar)
            Divider()
            HStack(spacing: 7) {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(["all","region","window","display","scroll","text","pins"], id: \.self) { tag in
                            Button { filter = tag } label: {
                                Text(CaptureMode(rawValue: tag)?.label ?? (tag == "pins" ? tr("Angeheftet","Pinned") : tr("Alle","All")))
                                    .fontWeight(.semibold).padding(.horizontal,13).frame(height: 30)
                                    .foregroundStyle(filter == tag ? Color.white : .primary)
                                    .background(filter == tag ? Color.sdInk : Color.secondary.opacity(0.12), in: Capsule())
                            }.buttonStyle(.plain).accessibilityAddTraits(filter == tag ? .isSelected : [])
                        }
                    }
                }.scrollIndicators(.hidden)
                Spacer(minLength: 0)
                ActionChip(symbol: "film",title: tr("GIF erstellen","Create GIF")) { app.showGIF() }
                ActionChip(symbol: "trash",title: tr("Bibliothek leeren","Clear Library")) { confirm = true }
            }.padding(20)
            if results.isEmpty {
                ContentUnavailableView(tr("Keine Aufnahmen","No shots"),systemImage: "square.stack",
                                       description: Text(store.all.isEmpty
                                        ? tr("Importiere ein Bild oder starte eine Aufnahme.","Import an image or start a capture.")
                                        : tr("Ändere den Filter oder die Suche.","Try another filter or search.")))
            } else {
                ScrollView {
                    let groups = Dictionary(grouping: results, by: { Calendar.current.startOfDay(for: $0.date) })
                    ForEach(groups.keys.sorted(by: >),id: \.self) { day in
                        VStack(alignment: .leading,spacing: 12) {
                            Text(Self.heading(day)).font(.title3.bold())
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 248),spacing: 18)],spacing: 18) {
                                ForEach(groups[day] ?? []) { item in
                                    LibraryCard(app: app,store: store,item: item)
                                }
                            }
                        }.padding(.horizontal,22).padding(.bottom,16)
                    }
                }
            }
            HStack {
                Text(store.cache ? tr("RAM-Cache · maximal 1 Stunde ab Aufnahme", "Memory cache · up to 1 hour from capture") :
                    tr("Cache aus · nur offene Aufnahmen", "Cache off · open shots only"))
                Spacer()
                Text(String(store.all.count) + " · " + ByteCountFormatter.string(fromByteCount: Int64(store.residentRasterBytes),countStyle: .memory))
                    .monospacedDigit().help(tr("Quellbilder, Vorschauen, Bildebenen und geschätzte Effektraster", "Source images, previews, overlays and estimated effect rasters"))
            }.foregroundStyle(.secondary).padding(16)
        }
        .confirmationDialog(tr("Alle Aufnahmen aus dem Speicher entfernen?", "Remove all shots from memory?"),isPresented: $confirm) {
            Button(tr("Alle löschen","Delete All"),role: .destructive) { store.clearAll() }
        }
        .task(id: query + String(store.searchGeneration) + store.all.map { $0.id.uuidString }.joined()) {
            matches = []
            looking = !query.isEmpty
            guard looking else { return }
            do {
                try await Task.sleep(for: .milliseconds(500))
                for item in store.all {
                    try Task.checkCancellation()
                    guard let image = try? store.render(item) else { continue }
                    let text = try? await Recognition.search(image)
                    try Task.checkCancellation()
                    if text?.localizedCaseInsensitiveContains(query) == true { matches.insert(item.id) }
                }
                looking = false
            } catch {}
        }
    }
}

struct LibraryCard: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var store: DeckStore
    @ObservedObject var item: Shot
    var interactive = true
    @FocusState private var focused: Bool
    @LocalState private var confirm = false

    var body: some View {
        VStack(spacing: 5) {
            Thumbnail(item: item).frame(height: 140)
                .overlay {
                    if interactive {
                        DragHandle(itemID: item.id,source: { try store.render(item) },click: { app.edit(item) },failure: app.error)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? Color.sdYellow : Color.secondary.opacity(0.24),lineWidth: focused ? 3 : 1))
                .focusable()
                .focused($focused)
                .onKeyPress(.return) { app.edit(item); return .handled }
                .onKeyPress(.space) { app.edit(item); return .handled }
                .onKeyPress(.delete) { confirm = true; return .handled }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Bearbeiten","Edit") + " · " + item.title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { app.edit(item) }
                .overlay(alignment: .topTrailing) {
                    ActionChip(symbol: "pin",title: tr("Anheften / lösen","Pin / Unpin"),yellow: app.pins[item.id] != nil) { app.pin(item) }
                        .background(.regularMaterial,in: RoundedRectangle(cornerRadius: 9)).padding(8)
                }
            HStack(spacing: 4) {
                VStack(alignment: .leading,spacing: 2) {
                    Text(item.mode.label).bold()
                    HStack(spacing: 5) {
                        Text(item.time)
                        if store.cache {
                            TimelineView(.periodic(from: .now,by: 30)) { _ in
                                if let minutes = store.minutesLeft(item) {
                                    Label("\(minutes) min",systemImage: "timer")
                                        .foregroundStyle(minutes <= 5 ? .orange : .secondary)
                                        .help(tr("Verbleibende Zeit im Cache","Time left in cache"))
                                }
                            }
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
                ActionChip(symbol: "doc.on.doc",title: tr("Kopieren","Copy")) { app.copy(item) }
                ActionChip(symbol: "tray.and.arrow.down",title: tr("Sichern","Save")) { app.save([item]) }
                ActionChip(symbol: "trash",title: tr("Löschen","Delete")) { confirm = true }
            }
        }
        .confirmationDialog(tr("Aufnahme aus dem Speicher entfernen?", "Remove this shot from memory?"),isPresented: $confirm) {
            Button(tr("Löschen","Delete"),role: .destructive) { store.delete(item) }
        }
    }
}
