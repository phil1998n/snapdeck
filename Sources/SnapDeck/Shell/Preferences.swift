import SwiftUI

struct PreferencesView: View {
    @ObservedObject var app: Coordinator
    @ObservedObject var keys: Hotkeys
    @AppStorage("language") var language = "system"
    @AppStorage("cache") var cache = false
    @AppStorage("cursor") var cursor = false
    @AppStorage("delay") var delay = 0
    @AppStorage("limit") var limit = 10
    @AppStorage("autoEdit") var autoEdit = false
    @AppStorage("left") var left = false
    @AppStorage("hover") var hover = true
    @AppStorage("format") var format = "png"
    @LocalState private var tab = 0
    @LocalState private var privacyScrollToken: UUID?
    @LocalState private var recording: Int?
    @LocalState private var limitBlocked = false
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(spacing: 0) {
            SettingsNavigation(tab: $tab) { recording = nil }
            Divider()
            ScrollView {
                VStack(alignment: .leading,spacing: 20) {
                    switch tab {
                    case 0: general
                    case 1: capture
                    case 2: deck
                    case 3: shortcuts
                    case SettingsNavigation.permissions: permissions
                    default: about
                    }
                }.padding(26).frame(maxWidth: .infinity,alignment: .leading)
            }
            .id(tab)
            .id(privacyScrollToken)
            .background(scheme == .dark ? Color.sdInk : Color(red: 235/255,green: 234/255,blue: 238/255))
        }.background(scheme == .dark ? Color.sdDark : Color.sdLight)
            .onChange(of: app.privacyRequest,initial: true) { _,request in
                // A failed capture can create the window or reuse a scrolled tab.
                guard let request else { return }
                recording = nil
                tab = SettingsNavigation.permissions
                privacyScrollToken = request
                app.privacyRequest = nil
            }
            .onChange(of: cache) { _,_ in app.store.settingsChanged() }
            .onChange(of: limit) { old,value in
                if app.store.settingsChanged() {
                    if value < old { limitBlocked = false }
                } else {
                    limitBlocked = true
                    if old != value { limit = old }
                }
            }
            .onChange(of: left) { _,_ in app.deckChanged() }
            .onChange(of: language) { _,_ in app.setupMenus(); app.deckChanged(); app.objectWillChange.send() }
            .onChange(of: recording) { _,new in if new != nil { keys.unregister() } else { keys.reload() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                if recording != nil { recording = nil; keys.reload() }
            }
            .onDisappear { keys.reload() }
    }

    private func block<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading,spacing: 10) {
            Text(title).font(.system(size: 15,weight: .bold))
            VStack(spacing: 0) { content() }
                .padding(.horizontal,16).padding(.vertical,5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { SettingsSurface() }
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.2)))
        }
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ control: () -> V) -> some View {
        HStack { Text(title); Spacer(); control() }.frame(minHeight: 44)
    }

    private var general: some View {
        Group {
            HStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76,height: 76)
                VStack(alignment: .leading,spacing: 6) {
                    Text("SnapDeck").font(.title.bold())
                    Text(tr("In der Menüleiste bereit. Alle Bilder bleiben lokal.","Ready in the menu bar. All images stay local.")).foregroundStyle(.secondary)
                }
            }
            block(tr("Loslegen","Get Started")) {
                row(tr("Bild bearbeiten","Edit an image")) {
                    ActionChip(symbol: "photo",title: tr("Öffnen …","Open…"),text: true) { app.openImages() }
                }
                Divider()
                row(tr("Bildschirmaufnahme","Screen Recording")) {
                    ActionChip(symbol: "viewfinder",title: tr("Bereich wählen","Select Area"),text: true,yellow: true) { app.begin(.region) }
                }
            }
            block(tr("Autostart","Launch at Login")) {
                LoginSettings()
            }
            block(tr("Sprache","Language")) {
                SettingsChoices(title: tr("Sprache","Language"),selection: $language,options: SettingsOptions.languages).padding(.vertical,12)
            }
            Text(tr("Bei der ersten Aufnahme fragt SnapDeck nach der Freigabe. Unter „Berechtigungen“ kannst du sie prüfen. Nutze die Vorschau zum Kopieren oder Sichern.",
                    "SnapDeck asks for screen recording access on first capture. Check access under Permissions. Use the preview to copy or save.")).foregroundStyle(.secondary)
        }
    }

    private var permissions: some View {
        block(tr("Berechtigungen","Permissions")) {
            PrivacySection(status: app.privacyStatus) { app.openPrivacy($0) }
        }
    }

    private var capture: some View {
        block(tr("Aufnahme","Capture")) {
            row(tr("Mauszeiger einblenden","Include pointer")) { SettingsSwitch(title: tr("Mauszeiger einblenden","Include pointer"),isOn: $cursor) }
            Divider()
            row(tr("Verzögerung","Delay")) {
                SettingsChoices(title: tr("Verzögerung","Delay"),selection: $delay,options: SettingsOptions.delays).frame(width: 280)
            }
            Divider()
            Text(tr("Das Ziel steht ab Start der Aufnahme fest. Bei mehreren Anzeigen gibt es im Menü „Anzeige wählen“. Fenster werden bei Bestätigung neu erfasst. Beim Scrollen bleibt der Zeiger ausgeblendet.",
                    "The target is fixed when capture starts. Use Choose Display in the menu for multiple displays. Windows are captured on confirmation. Scrolling excludes the pointer."))
                .foregroundStyle(.secondary).padding(.vertical,12)
        }
    }

    private var deck: some View {
        Group {
            block(tr("Nach der Aufnahme","After Capture")) {
                row(tr("Zusätzlich im Editor öffnen","Also open the editor")) { SettingsSwitch(title: tr("Zusätzlich im Editor öffnen","Also open the editor"),isOn: $autoEdit) }
                Divider()
                row(tr("RAM-Cache für eine Stunde","One-hour memory cache")) { SettingsSwitch(title: tr("RAM-Cache für eine Stunde","One-hour memory cache"),isOn: $cache) }
                Text(cache ? tr("X blendet aus. Nach 1 Stunde ab Aufnahme werden auch Editor und Pins geschlossen. Speichere vorher. Maximal 30 Bilder, bei Platzbedarf weniger.",
                                "X hides a shot. After 1 hour from capture the editor and pins also close. Save before then. Up to 30 images, fewer under memory pressure.") :
                        tr("X entfernt die Aufnahme sofort. Bei vollem Deck wird die älteste Aufnahme entfernt.", "X removes the shot immediately. When the deck is full, the oldest shot is removed."))
                    .font(.callout).foregroundStyle(.secondary).padding(.bottom,10)
            }
            block(tr("Verhalten","Behavior")) {
                row(tr("Position","Position")) {
                    SettingsChoices(title: tr("Position","Position"),selection: $left,options: [(true,tr("Links unten","Bottom left")), (false,tr("Rechts unten","Bottom right"))]).frame(width: 280)
                }
                Divider()
                row(tr("Auffächern","Expand")) {
                    SettingsChoices(title: tr("Auffächern","Expand"),selection: $hover,options: [(true,tr("Beim Überfahren","On hover")), (false,tr("Per Klick","On click"))]).frame(width: 280)
                }
                Divider()
                row(tr("Aufnahmen im Deck","Shots in Deck")) {
                    SettingsChoices(title: tr("Aufnahmen im Deck","Shots in Deck"),selection: $limit,options: SettingsOptions.limits).frame(width: 280)
                }
                if limitBlocked {
                    Text(tr("Deck zu voll. Bearbeitete Aufnahmen sichern und entfernen oder Pins lösen.", "Deck too full. Save and remove edited shots or unpin them."))
                        .foregroundStyle(.orange).padding(.bottom,8)
                }
            }
            block(tr("Dateiausgabe","File Output")) {
                row(tr("Ordner","Folder")) {
                    ActionChip(symbol: app.folder == nil ? "folder" : "folder.fill",
                               title: app.folder?.lastPathComponent ?? tr("Wählen …","Choose…"),
                               text: true,yellow: app.folder != nil) { _ = app.chooseFolder() }
                        .frame(maxWidth: 280,alignment: .trailing)
                        .help(app.folder?.path ?? tr("Ordner wählen","Choose Folder"))
                }
                Divider()
                row(tr("Format","Format")) {
                    SettingsChoices(title: tr("Format","Format"),selection: $format,options: SettingsOptions.formats).frame(width: 280)
                }
                Text(tr("Schwärzungen und Datei-Drag verwenden PNG. Nur nicht synchronisierte lokale Ordner wählen.",
                        "Redacted images and file drags use PNG. Choose only local folders without sync."))
                    .font(.callout).foregroundStyle(.secondary).padding(.bottom,8)
            }
        }
    }

    var shortcuts: some View {
        Group {
            ForEach(0..<3,id: \.self) { group in
                block([tr("Aufnehmen","Capture"),tr("Werkzeuge","Tools"),"Deck"][group]) {
                    ForEach([0..<4,4..<7,7..<9][group],id: \.self) { i in
                        if keys.keys.indices.contains(i) {
                            row(keys.label(i)) {
                                if keys.conflicts.contains(i) { Text(tr("Belegt","Conflict")).foregroundStyle(.red) }
                                if recording == i {
                                    KeyInput { key in
                                        if let key { keys.set(i,key) }
                                        recording = nil
                                    }.frame(width: 140,height: 30)
                                } else {
                                    Button { recording = i } label: {
                                        if let key = keys.keys[i] { KeyCaps(key: key) }
                                        else { Text(tr("Festlegen …","Set…")) }
                                    }.buttonStyle(.plain)
                                    .accessibilityLabel(keys.label(i) + " " + (keys.keys[i]?.label ?? tr("Festlegen","Set")))
                                    Button { keys.set(i,nil) } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
                                        .accessibilityLabel(tr("Entfernen","Remove") + " · " + keys.label(i))
                                }
                            }
                        }
                    }
                }
            }
            Text(tr("Zwei oder mehr Sondertasten und eine Zahl oder einen Buchstaben drücken. Esc bricht ab. Nach einem Tastaturlayoutwechsel bitte neu zuweisen.", "Press two or more modifiers and a number or letter. Esc cancels. Reassign after changing keyboard layouts.")).foregroundStyle(.secondary)
            Button(tr("Standard wiederherstellen","Restore Defaults")) {
                recording = nil
                UserDefaults.standard.removeObject(forKey: "shortcuts")
                keys.reload()
            }
        }
    }

    private var about: some View {
        AboutSettings(icon: Image(nsImage: NSApp.applicationIconImage))
    }
}

struct AboutSettings: View {
    let icon: Image
    static let links = [
        URL(string: "https://pniebler.de")!,
        URL(string: "https://github.com/phil1998n/snapdeck")!
    ]

    var body: some View {
        VStack(alignment: .leading,spacing: 16) {
            icon.resizable().scaledToFit().frame(width: 112,height: 112)
            Text("SnapDeck 0.3.0 · Build 10 · Apple Silicon").font(.title2.bold())
            Text(tr("Private Testversion · macOS 14 oder neuer","Private test build · macOS 14 or newer"))
            Text(tr("Lokale Verarbeitung, keine Accounts und keine Telemetrie. Beenden löscht alle ungesicherten Aufnahmen.",
                    "Local processing, no accounts or telemetry. Quitting discards all unsaved shots."))
                .fixedSize(horizontal: false,vertical: true)
            Divider()
            Text(tr("Externe Links","External Links")).font(.headline)
            ForEach(Self.links,id: \.self) { url in
                Link(destination: url) {
                    HStack {
                        Text(verbatim: url.absoluteString).underline()
                        Image(systemName: "arrow.up.right.square").accessibilityHidden(true)
                    }
                    .foregroundStyle(Color.primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct KeyCaps: View {
    let key: KeyChord
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(key.label.filter { !$0.isWhitespace }.enumerated()),id: \.offset) { _,glyph in
                Text(String(glyph)).font(.system(size: 13, weight: .medium))
                    .frame(width: 25,height: 24).background(Color.primary.opacity(0.06),in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.28)))
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(key.label)
    }
}

struct KeyInput: NSViewRepresentable {
    let finish: (KeyChord?) -> Void
    func makeNSView(context: Context) -> Field {
        let v = Field(labelWithString: tr("Tasten drücken …","Press keys…"))
        v.finish = finish
        v.alignment = .center
        v.drawsBackground = true
        v.backgroundColor = NSColor.systemYellow
        v.textColor = .black
        return v
    }
    func updateNSView(_ nsView: Field, context: Context) {}
    class Field: NSTextField {
        var finish: ((KeyChord?) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) }
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder === self { keyDown(with: event); return true }
            return false
        }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { finish?(nil) }
            else if let key = KeyChord.parse(event) { finish?(key) }
            else { NSSound.beep() }
        }
    }
}

struct SettingsNavigation: View {
    @Binding var tab: Int
    var onSelect: () -> Void
    @FocusState private var focusedTab: Int?

    static let tile = CGSize(width: 98, height: 52)
    static let compactWidth: CGFloat = 92
    static let spacing: CGFloat = 3
    static let hitShape = Rectangle()
    static let permissions = 4
    static let symbols = ["gearshape","viewfinder","square.stack.3d.up","keyboard","lock.shield","info.circle"]
    private var titles: [String] {
        [tr("Allgemein","General"),tr("Aufnahme","Capture"),"Deck",tr("Kurzbefehle","Shortcuts"),
         tr("Berechtigungen","Permissions"),tr("Über","About")]
    }

    // Only the focused button handles these keys. Preserve modified arrows
    // for VoiceOver and leave Space to the native button action.
    static func destination(from index: Int, key: KeyEquivalent, modifiers: EventModifiers) -> Int? {
        guard symbols.indices.contains(index),
              modifiers.intersection([.command,.option,.control,.shift]).isEmpty else { return nil }
        switch key {
        case .leftArrow: return (index + symbols.count - 1) % symbols.count
        case .rightArrow: return (index + 1) % symbols.count
        case .return: return index
        default: return nil
        }
    }

    func select(_ index: Int) {
        guard Self.symbols.indices.contains(index) else { return }
        tab = index
        onSelect()
    }

    var body: some View {
        let labels = titles
        VStack(spacing: 0) {
            Text(labels[tab]).font(.system(size: 14,weight: .semibold)).padding(.top,12)
                .accessibilityAddTraits(.isHeader)
            GeometryReader { proxy in
                let fullWidth = CGFloat(Self.symbols.count) * (Self.tile.width + Self.spacing) - Self.spacing
                let width = proxy.size.width >= fullWidth ? Self.tile.width : Self.compactWidth
                HStack(spacing: Self.spacing) {
                    ForEach(Self.symbols.indices,id: \.self) { i in
                        Button {
                            select(i)
                            focusedTab = i
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: Self.symbols[i]).font(.system(size: 19))
                                    .accessibilityHidden(true)
                                Text(labels[i]).font(.system(size: 12,weight: .medium))
                                    .lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal,3)
                            }
                            .frame(width: width,height: Self.tile.height)
                            .foregroundStyle(i == tab ? Color.sdInk : .primary)
                            .background(i == tab ? Color.sdYellow : .clear,in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                if focusedTab == i {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(i == tab ? Color.sdInk : .primary,lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                            }
                            // A plain button otherwise ignores transparent label padding.
                            .contentShape(.interaction, Self.hitShape)
                        }
                        .buttonStyle(.plain)
                        .focused($focusedTab, equals: i)
                        .accessibilityLabel(labels[i])
                        .accessibilityAddTraits(i == tab ? .isSelected : [])
                        .onKeyPress(keys: [.leftArrow,.rightArrow,.return],phases: .down) { press in
                            guard let next = Self.destination(from: i,key: press.key,modifiers: press.modifiers)
                            else { return .ignored }
                            select(next)
                            focusedTab = next
                            return .handled
                        }
                    }
                }.frame(maxWidth: .infinity)
            }.frame(height: Self.tile.height).padding(.vertical,10)
        }
    }
}

private struct SettingsSurface: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        RoundedRectangle(cornerRadius: 14).fill(scheme == .dark ? Color.sdDark : Color.white)
    }
}

enum SettingsOptions {
    static let languages = [("system","System"),("de","Deutsch"),("en","English")]
    static let delays = [0,3,5,10].map { ($0,"\($0) s") }
    static let limits = [3,5,10,15,20].map { ($0,String($0)) }
    static let formats = [("png","PNG"),("jpg","JPEG"),("heic","HEIC"),("tiff","TIFF")]
}

/// The actual binding determines the checkmark and color even when focus moves elsewhere.
struct SettingsChoices<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value,String)]
    @FocusState private var focused: Int?

    func select(_ index: Int) {
        guard options.indices.contains(index) else { return }
        selection = options[index].0
    }

    private func option(_ index: Int) -> some View {
        let (value,label) = options[index]
        let active = selection == value
        let shape = RoundedRectangle(cornerRadius: 7)
        return Button {
            select(index)
            focused = index
        } label: {
            HStack(spacing: 4) {
                if active {
                    Image(systemName: "checkmark").font(.system(size: 10,weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(label).font(.system(size: 12,weight: active ? .semibold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.9)
            }
            .foregroundStyle(active ? Color.sdInk : Color.primary)
            .frame(maxWidth: .infinity,minHeight: 28)
            .background(active ? Color.sdYellow : Color.clear,in: shape)
            .overlay {
                if focused == index {
                    shape.strokeBorder(active ? Color.sdInk : Color.primary,lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.interaction, Rectangle())
        }.buttonStyle(.plain)
            .focused($focused,equals: index)
            .accessibilityLabel(title + " · " + label)
            .accessibilityAddTraits(active ? .isSelected : [])
            .onKeyPress(keys: [.leftArrow,.rightArrow,.return],phases: .down) { key in
                guard key.modifiers.intersection([.command,.option,.control,.shift]).isEmpty else { return .ignored }
                let delta = key.key == .leftArrow ? -1 : (key.key == .rightArrow ? 1 : 0)
                let next = (index + delta + options.count) % options.count
                select(next)
                focused = next
                return .handled
            }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices,id: \.self) { index in option(index) }
        }
        .padding(3)
        .background(Color.primary.opacity(0.07),in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.26)))
        .accessibilityElement(children: .contain)
    }
}

struct SettingsSwitch: View {
    let title: String
    @Binding var isOn: Bool
    var stateLabels = (on: tr("Ein","On"), off: tr("Aus","Off"))
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 8) {
                Text(isOn ? stateLabels.on : stateLabels.off)
                    .font(.system(size: 12,weight: .medium))
                Capsule().fill(isOn ? Color.sdYellow : Color.secondary.opacity(0.3))
                    .frame(width: 38,height: 22)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? Color.sdInk : Color.primary)
                            .frame(width: 16,height: 16).padding(3)
                    }
            }.frame(minHeight: 32).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityRepresentation { Toggle(title,isOn: $isOn).toggleStyle(.switch) }
    }
}
