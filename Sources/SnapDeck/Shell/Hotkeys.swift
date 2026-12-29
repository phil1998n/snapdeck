import AppKit
import Carbon.HIToolbox

struct KeyChord: Codable, Hashable {
    let code: UInt32
    let mods: UInt32
    var character: String? = nil
    static let map: [UInt32:String] = [
        18:"1",19:"2",20:"3",21:"4",23:"5",22:"6",26:"7",28:"8",25:"9",29:"0",
        0:"A",11:"B",8:"C",2:"D",14:"E",3:"F",5:"G",4:"H",34:"I",38:"J",40:"K",37:"L",
        46:"M",45:"N",31:"O",35:"P",12:"Q",15:"R",1:"S",17:"T",32:"U",9:"V",13:"W",7:"X",16:"Y",6:"Z"
    ]
    var valid: Bool {
        let known = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        guard Self.map[code] != nil, mods & ~known == 0, mods.nonzeroBitCount >= 2 else { return false }
        if mods == UInt32(shiftKey | cmdKey), [20,21,23,22,12,1,6].contains(code) { return false }
        if mods == UInt32(controlKey | cmdKey), code == 12 { return false }
        return true
    }

    var glyph: String {
        if let character, character.count == 1, Self.map.values.contains(character) { return character }
        return Self.map[code] ?? "?"
    }
    var label: String {
        [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")].reduce("") {
            $0 + (mods & UInt32($1.0) != 0 ? $1.1 : "")
        } + " " + glyph
    }
    static func parse(_ event: NSEvent) -> KeyChord? {
        let flags = event.modifierFlags
        let code = UInt32(event.keyCode)
        guard map[code] != nil else { return nil }
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        let key = KeyChord(code: code,mods: mods,character: event.characters(byApplyingModifiers: [])?.uppercased())
        return key.valid ? key : nil
    }
}

@MainActor final class Hotkeys: ObservableObject {
    static let defaults: [UInt32] = [18,19,20,21,23,22,26,2,11]
    static let signature: OSType = 0x53444B31
    var onPress: ((Int) -> Void)?
    @Published var conflicts = Set<Int>()
    @Published var keys = [KeyChord?]()
    private var refs = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var escape: EventHotKeyRef?
    private var held = Set<Int>()

    // Keep a held shortcut from initiating another capture or scroll step
    // when the first one finishes before the corresponding key is released.
    func receive(_ index: Int, pressed: Bool) {
        guard pressed else { held.remove(index); return }
        guard held.insert(index).inserted else { return }
        onPress?(index)
    }

    func reserveEscape() -> Bool {
        guard handler != nil, escape == nil else { return false }
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: Self.signature,id: 99),
                                         GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&escape)
        return status == noErr && escape != nil
    }
    func releaseEscape() {
        if let escape { UnregisterEventHotKey(escape) }
        escape = nil
        held.remove(99)
    }
    func unregister() {
        held = held.intersection([99])
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }

    static func rejected(_ keys: [KeyChord?]) -> Set<Int> {
        var seen = Set<UInt64>()
        var result = Set<Int>()
        for (i,key) in keys.enumerated() {
            guard let key else { continue }
            let identity = (UInt64(key.mods) << 32) | UInt64(key.code)
            if !key.valid || !seen.insert(identity).inserted { result.insert(i) }
        }
        return result
    }

    func reload() {
        unregister()
        if handler == nil {
            let specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            InstallEventHandler(GetApplicationEventTarget(), { _, event, opaque in
                guard let opaque, let event else { return OSStatus(eventNotHandledErr) }
                var hot = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                               nil, MemoryLayout<EventHotKeyID>.size, nil, &hot)
                guard result == noErr, hot.signature == 0x53444B31 else { return OSStatus(eventNotHandledErr) }
                let object = Unmanaged<Hotkeys>.fromOpaque(opaque).takeUnretainedValue()
                let index = Int(hot.id)
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                DispatchQueue.main.async { object.receive(index, pressed: pressed) }
                return noErr
            }, specs.count, specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let stored = UserDefaults.standard.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([KeyChord?].self, from: $0) }
        keys = stored?.count == Self.defaults.count ? stored! : Self.defaults.map { KeyChord(code: $0,mods: UInt32(optionKey | shiftKey)) }
        conflicts = Self.rejected(keys)
        for (i,key) in keys.enumerated() {
            guard let key, !conflicts.contains(i) else { continue }
            guard handler != nil else { conflicts.insert(i); continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(key.code, key.mods, EventHotKeyID(signature: Self.signature,id: UInt32(i)),
                                             GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&ref)
            if status == noErr, let ref { refs.append(ref) } else { conflicts.insert(i) }
        }
    }

    func set(_ index: Int, _ key: KeyChord?) {
        guard keys.indices.contains(index) else { return }
        keys[index] = key
        UserDefaults.standard.set(try? JSONEncoder().encode(keys),forKey: "shortcuts")
        reload()
    }
    func label(_ index: Int) -> String {
        if index < 7 { return CaptureMode.allCases[index].command }
        return index == 7 ? tr("Deck auffächern","Expand Deck") : tr("Bibliothek öffnen","Open Library")
    }
}

extension Coordinator: NSMenuDelegate {
    func performCommand(_ index: Int, trigger: CaptureTrigger = .menu) {
        closeStatusMenu()
        if index == 99 {
            if let scroll {
                if !scroll.stopped { abortCapture() }
            } else if delayed != nil || capturing || capture.waitingForComparison { abortCapture() }
            return
        }
        guard !suspended, NSApp.modalWindow == nil else { return }
        if scroll != nil && index == 3 { scroll?.next(); return }
        if (0..<7).contains(index) { begin(CaptureMode.allCases[index], trigger: trigger) }
        if index == 7 { showDeck(true) }
        if index == 8 { showLibrary() }
    }

    @objc func menuAction(_ sender: NSMenuItem) {
        if let command = sender.representedObject as? DisplayCommand {
            begin(command.mode,on: command.target)
            return
        }
        runMenuAction(sender.tag,represented: sender.representedObject)
    }

    func runMenuAction(_ tag: Int, represented: Any? = nil) {
        closeStatusMenu()
        switch tag {
        case 0...8: performCommand(tag)
        case 10: openImages()
        case 11: showSettings()
        case 12: NSApp.terminate(nil)
        case 13: begin(lastMode,on: lastTarget)
        case 14: editing?.doc.undo()
        case 15: editing?.doc.redo()
        case 16: if let item = editing { save([item]) }
        case 17: if let item = editing { copy(item) }
        case 18: abortCapture()
        case 19: openImages(stitch: true)
        case 20: if let item = editing { save([item], as: true) }
        case 21: scroll?.finish()
        case 22: showGIF()
        default:
            if let id = represented as? UUID, let item = store.all.first(where: { $0.id == id }) { edit(item) }
        }
    }

    @discardableResult private func add(_ menu: NSMenu,_ title: String, _ tag: Int, _ symbol: String? = nil, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: key)
        item.target = self
        item.tag = tag
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) }
        menu.addItem(item)
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateStatusMenu(menu,targets: DisplayTarget.connected())
    }

    func populateStatusMenu(_ menu: NSMenu, targets: [DisplayTarget]) {
        menu.removeAllItems()
        if capturing || scroll != nil {
            if scroll != nil { add(menu,tr("Scrollbild abschließen","Finish Scroll Capture"),21,"checkmark.circle") }
            add(menu,tr("Aufnahme abbrechen","Cancel Capture"),18,"xmark.circle")
            menu.addItem(.separator())
        }
        func command(_ i: Int, _ icon: String) {
            let suffix = hotkeys.keys.indices.contains(i) && !hotkeys.conflicts.contains(i) ? hotkeys.keys[i]?.label ?? "" : ""
            let title = i == 3 && scroll != nil ? tr("Nächstes Teilbild","Next Frame") : hotkeys.label(i)
            add(menu,title + (suffix.isEmpty ? "" : "      " + suffix),i,icon)
        }
        if !showingExtras {
            for (i,mode) in CaptureMode.allCases.enumerated() {
                if i == 4 { menu.addItem(.separator()) }
                command(i,mode.symbol)
            }
        }
        if targets.count > 1 {
            let item = add(menu,tr("Anzeige wählen", "Choose Display"),101,"display.2")
            let choices = NSMenu()
            item.submenu = choices
            for (i,target) in targets.enumerated() {
                choices.addItem(.sectionHeader(title: "\(i + 1) · " + target.title))
                for mode in CaptureMode.allCases {
                    let pick = add(choices,mode.command,102,mode.symbol)
                    pick.representedObject = DisplayCommand(target: target,mode: mode)
                }
            }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        add(menu,tr("Letzte Aufnahmeart wiederholen","Repeat Capture Mode"),13,"arrow.clockwise")
        add(menu,tr("Bild öffnen …","Open Image…"),10,"photo",key:"o")
        add(menu,tr("Scrollbilder verbinden …","Stitch Scroll Images…"),19,"rectangle.split.1x2")
        if showingExtras && store.all.count < 2 && store.deck.isEmpty { return }
        menu.addItem(.separator())
        if store.all.count >= 2 { add(menu,tr("GIF erstellen …","Create GIF…"),22,"film") }
        if showingExtras && store.deck.isEmpty { return }
        menu.addItem(.sectionHeader(title: tr("Im Deck","In Deck") + "   ·   \(store.deck.count)"))
        for shot in store.deck.prefix(3) where store.isLive(shot) && !suspended {
            let item = add(menu,shot.title,100)
            item.representedObject = shot.id
            if let thumb = shot.thumb {
                let ratio = min(72 / CGFloat(thumb.width), 42 / CGFloat(thumb.height))
                item.image = NSImage(cgImage: thumb,size: .init(width: CGFloat(thumb.width)*ratio, height: CGFloat(thumb.height)*ratio))
            }
        }
        if showingExtras { return }
        command(7,"square.stack.3d.up")
        command(8,"square.grid.2x2")
        menu.addItem(.separator())
        add(menu,tr("Einstellungen …","Settings…"),11,"gearshape",key:",")
        add(menu,tr("SnapDeck beenden","Quit SnapDeck"),12,"power",key:"q")
    }
    func invalidateMenu(_ id: UUID? = nil) {
        guard let menu = statusContext else { return }
        var invalidated = false
        for item in menu.items where item.tag == 100 && (id == nil || item.representedObject as? UUID == id) {
            if item.image != nil { invalidated = true }
            item.image = nil
            item.representedObject = nil
        }
        if invalidated { menu.cancelTracking() }
    }

    func menuDidClose(_ menu: NSMenu) {
        for item in menu.items where item.tag == 100 { item.image = nil }
    }

    func setupMenus() {
        closeStatusMenu()
        status.button?.target = self
        status.button?.action = #selector(toggleStatusMenu(_:))
        status.button?.sendAction(on: [.leftMouseUp,.rightMouseUp])
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let sub = NSMenu(title: title)
            main.addItem(withTitle: title, action: nil,keyEquivalent: "").submenu = sub
            return sub
        }
        let app = submenu("SnapDeck")
        add(app,tr("Einstellungen …","Settings…"),11,key:",")
        add(app,tr("SnapDeck beenden","Quit SnapDeck"),12,key:"q")
        let file = submenu(tr("Ablage","File"))
        add(file,tr("Bild öffnen …","Open Image…"),10,key:"o")
        add(file,tr("Sichern","Save"),16,key:"s")
        add(file,tr("Sichern unter …","Save As…"),20,key:"S")
        file.addItem(withTitle: tr("Schließen","Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = submenu(tr("Bearbeiten","Edit"))
        edit.addItem(withTitle: tr("Rückgängig","Undo"), action: #selector(undo(_:)), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Wiederholen","Redo"), action: #selector(redo(_:)), keyEquivalent: "Z")
        edit.addItem(withTitle: tr("Ausschneiden","Cut"), action: #selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle: tr("Kopieren","Copy"), action: #selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle: tr("Einsetzen","Paste"), action: #selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle: tr("Alles auswählen","Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent:"a")
        NSApp.mainMenu = main
    }
    @objc func undo(_ sender: Any?) { editing?.doc.undo() }
    @objc func redo(_ sender: Any?) { editing?.doc.redo() }
    @objc func copy(_ sender: Any?) { if let item = editing { copy(item) } }
}
