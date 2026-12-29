import SwiftUI

@MainActor
private final class EditorState: ObservableObject {
    @Published var viewport = CanvasViewport()
    @Published var editing: CanvasLayer?
    @Published var resizing = false
}

@MainActor
struct EditorView: View {
    @ObservedObject var document: CanvasDocument
    @Environment(\.colorScheme) private var scheme
    @StateObject private var state = EditorState()
    private var accent: Color { Color(cgColor: CanvasInk.yellow.color) }
    private var workspace: Color {
        scheme == .dark ? Color(red: 0.067, green: 0.075, blue: 0.094) : Color(red: 0.922, green: 0.918, blue: 0.933)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let crop = document.cropFrame {
                    Label(crop.pixels == crop.extent
                          ? tr("Rahmen aufziehen oder Griffe ziehen", "Draw a frame or drag its handles")
                          : tr("Innen verschieben · Griffe ziehen · ⇧ Verhältnis halten", "Drag inside to move · Drag handles to resize · ⇧ Keep ratio"),
                          systemImage: "crop")
                        .lineLimit(1).minimumScaleFactor(0.8)
                } else if let selection = document.selected {
                    selectionActions(selection)
                } else if document.tool == .color {
                    sampleMenu
                    if let hex = document.sampledHex {
                        Button {
                            let board = NSPasteboard.general
                            board.prepareForNewContents(with: .currentHostOnly)
                            if board.setString(hex,forType: .string) {
                                document.message = hex + tr(" kopiert"," copied")
                            }
                        } label: { Label("HEX",systemImage: "doc.on.doc") }
                            .help(tr("Farbwert kopieren","Copy color value"))
                    }
                } else if document.tool == .measure {
                    measurementMenu
                } else if document.tool == .select && !document.scene.layers.isEmpty {
                    layerMenu
                } else if document.tool == .redact {
                    Label(tr("Deckend im Export", "Opaque on export"), systemImage: "lock.fill")
                }
                if let message = document.message {
                    Text(message).lineLimit(1).minimumScaleFactor(0.7).textSelection(.enabled).help(message)
                }
                Spacer(minLength: 4)
                if document.cropFrame == nil {
                    effectsMenu
                    layoutMenu
                }
                zoomMenu
            }
            .font(.system(size: 13, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 40)

            CanvasBridge(document: document, viewport: $state.viewport, editing: $state.editing)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .help(tr("Leertaste und ziehen zum Verschieben. ⌘0 passt das Bild ein.",
                         "Hold Space and drag to pan. ⌘0 fits the image."))

            Group {
                if document.cropFrame != nil {
                    CropControls(document: document)
                } else {
                    EditorToolStrip(document: document)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(workspace)
        .onChange(of: document.outputSize) { _, _ in state.viewport = CanvasViewport() }
        .sheet(isPresented: $state.resizing) { ResizeDialog(document: document) }
        .sheet(item: $state.editing) { layer in
            CanvasTextEditor(layer: layer) { text in
                guard text != layer.text else { return }
                var changed = layer
                changed.text = text
                if layer.text.isEmpty { document.append(changed) }
                else { document.replace(changed) }
            }
        }
    }

    private var zoomMenu: some View {
        Menu {
            Button(tr("Einpassen", "Fit") + "   ⌘0") { state.viewport = CanvasViewport() }
            ForEach([25, 50, 75, 90, 100, 125, 150, 200, 400, 800, 1600], id: \.self) { value in
                Button("\(value) %") { state.viewport = CanvasViewport(zoom: CGFloat(value) / 100) }
            }
        } label: {
            if let zoom = state.viewport.zoom {
                Text("\(Int((zoom * 100).rounded())) %").monospacedDigit()
            } else {
                Label(tr("Einpassen", "Fit"), systemImage: "arrow.up.left.and.arrow.down.right")
            }
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(tr("Zoom und Einpassen", "Zoom and fit"))
    }

    private var sampleMenu: some View {
        Menu {
            ForEach([0, 1, 2, 5], id: \.self) { radius in
                let d = 2 * radius + 1
                Button("\(d) × \(d) px") { document.samplingRadius = radius }
            }
        } label: {
            Label(tr("Messfeld", "Sample"), systemImage: "eyedropper")
        }.menuStyle(.borderlessButton).fixedSize()
    }

    private var measurementMenu: some View {
        Menu {
            Picker(tr("Koordinaten", "Coordinates"), selection: $document.measureSource) {
                Text(tr("Ausgabepixel", "Output pixels")).tag(false)
                Text(tr("Originalpixel", "Source pixels")).tag(true)
            }
            .pickerStyle(.inline)
            Toggle(tr("An Pixelkanten einrasten", "Snap to pixel boundaries"), isOn: $document.snapToPixels)
            Divider()
            Text(tr("Umschalttaste für 45°-Schritte", "Hold Shift for 45° increments"))
        } label: {
            Label(document.measureSource ? tr("Original", "Source") : tr("Ausgabe", "Output"), systemImage: "ruler")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help(tr("Winkel im Uhrzeigersinn ab der Horizontalen. Mit ⇧ in 45°-Schritten messen.",
                 "Angles run clockwise from horizontal. Hold Shift to measure in 45° increments."))
    }

    private var layerMenu: some View {
        Menu {
            Button(tr("Nächste Ebene", "Next layer") + "   ⌥↓") { document.cycleSelection(backwards: false) }
            Button(tr("Vorherige Ebene", "Previous layer") + "   ⌥↑") { document.cycleSelection(backwards: true) }
            Divider()
            ForEach(Array(document.scene.layers.enumerated().reversed()), id: \.element.id) { index, layer in
                if !layer.bounds.intersection(document.scene.crop).isNull {
                    Button {
                        document.selectedID = layer.id
                    } label: {
                        Label("\(index + 1) · \(layer.accessibleName)",
                              systemImage: layer.id == document.selectedID ? "checkmark" : layer.tool.label.symbol)
                    }
                }
            }
        } label: {
            Image(systemName: "square.3.layers.3d")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(tr("Ebene auswählen", "Select layer"))
        .help(tr("Ebene mit ⌥↑ oder ⌥↓ auswählen", "Select a layer with ⌥↑ or ⌥↓"))
    }

    private func selectionActions(_ layer: CanvasLayer) -> some View {
        HStack(spacing: 14) {
            layerMenu
            if layer.tool == .text {
                Button { state.editing = layer } label: { Image(systemName: "text.cursor") }
                    .accessibilityLabel(tr("Text bearbeiten", "Edit text"))
                    .help(tr("Text bearbeiten", "Edit text"))
            }
            if layer.tool != .redact {
                Button(action: document.front) { Image(systemName: "square.2.layers.3d.top.filled") }
                    .accessibilityLabel(tr("Nach vorne", "Bring to front"))
                    .help(tr("Nach vorne", "Bring to front"))
                Menu {
                    ForEach([100, 80, 60, 40, 20], id: \.self) { value in
                        Button("\(value) %") {
                            var changed = layer
                            changed.opacity = CGFloat(value) / 100
                            if changed.opacity != layer.opacity { document.replace(changed) }
                        }
                    }
                } label: {
                    Label("\(Int(layer.opacity * 100)) %", systemImage: "circle.lefthalf.filled")
                }.menuStyle(.borderlessButton).fixedSize().help(tr("Deckkraft", "Opacity"))
            }
            Button(action: document.duplicate) { Image(systemName: "plus.square.on.square") }
                .accessibilityLabel(tr("Duplizieren", "Duplicate"))
                .help(tr("Duplizieren", "Duplicate") + " ⌘D")
            Button(action: document.removeSelection) { Image(systemName: "trash") }
                .accessibilityLabel(tr("Löschen", "Delete"))
                .help(tr("Löschen", "Delete"))
        }
    }

    private func effectBinding<Value>(_ field: WritableKeyPath<CanvasEffects, Value>) -> Binding<Value> {
        Binding(get: { document.scene.effects[keyPath: field] }, set: { value in
            var next = document.scene.effects
            next[keyPath: field] = value
            document.setEffects(next)
        })
    }

    private var effectsMenu: some View {
        let adjusted = document.scene.effects != CanvasEffects()
        return Menu {
            Text(tr("Nur Grundbild", "Base image only"))
            Picker(tr("Helligkeit", "Brightness"), selection: effectBinding(\.brightness)) {
                ForEach([-50, -30, -20, -10, -5, 0, 5, 10, 20, 30, 50], id: \.self) { value in
                    Text((value > 0 ? "+" : "") + "\(value) %").tag(value)
                }
            }.pickerStyle(.menu)
            Picker(tr("Kontrast", "Contrast"), selection: effectBinding(\.contrast)) {
                ForEach([25, 50, 75, 90, 100, 110, 125, 150, 175, 200], id: \.self) { value in
                    Text("\(value) %").tag(value)
                }
            }.pickerStyle(.menu)
            Toggle(tr("Graustufen", "Grayscale"), isOn: effectBinding(\.grayscale))
            Divider()
            Button(tr("Anpassungen zurücksetzen", "Reset adjustments")) {
                document.setEffects(CanvasEffects())
            }.disabled(!adjusted)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .frame(width: 26, height: 26)
                .foregroundStyle(adjusted ? Color.black : Color.primary)
                .background(adjusted ? accent : .clear, in: RoundedRectangle(cornerRadius: 7))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("Bildanpassungen", "Image adjustments"))
        .help(tr("Helligkeit, Kontrast und Graustufen", "Brightness, contrast and grayscale"))
    }

    private func layout(_ update: (inout CanvasLayout) -> Void) {
        var next = document.scene.layout
        update(&next)
        document.setLayout(next)
    }

    private var layoutMenu: some View {
        let current = document.scene.layout
        return Menu {
            Button(tr("90° nach rechts drehen", "Rotate right 90°")) { layout { $0.turns = ($0.turns + 1) % 4 } }
            Button(tr("90° nach links drehen", "Rotate left 90°")) { layout { $0.turns = ($0.turns + 3) % 4 } }
            Menu(tr("Bildgröße", "Resize")) {
                Button(tr("Exakte Pixelgröße …","Exact Pixel Size…")) { state.resizing = true }
                Divider()
                ForEach([25, 50, 75, 100, 125, 150, 200], id: \.self) { value in
                    Button("\(value) %") { layout { $0.scale = CGFloat(value) / 100 } }
                }
            }
            Divider()
            Menu(tr("Rand", "Padding")) {
                ForEach([0, 8, 16, 24, 40, 64, 96, 128], id: \.self) { value in
                    Button("\(value) px") { layout { $0.padding = CGFloat(value) } }
                }
            }
            Menu(tr("Hintergrund", "Background")) {
                Button("Transparent") { layout { $0.background = nil; $0.gradient = nil } }
                Menu(tr("Farbverlauf", "Gradient")) {
                    ForEach(CanvasGradient.allCases, id: \.self) { gradient in
                        Button {
                            layout { next in
                                next.background = nil
                                next.gradient = gradient
                                if next.padding == 0 { next.padding = 40 }
                            }
                        } label: {
                            Label(gradient.name, systemImage: gradient == current.gradient ? "checkmark" : "rectangle.fill")
                        }
                    }
                }
                Divider()
                ForEach(CanvasInk.allCases, id: \.self) { ink in
                    Button(ink.name) { layout { next in
                        next.gradient = nil
                        next.background = ink
                        if next.padding == 0 { next.padding = 40 }
                    } }
                }
            }
            Toggle(tr("Schatten", "Shadow"), isOn: Binding(
                get: { current.shadow },
                set: { value in layout { next in
                    next.shadow = value
                    if value && next.padding == 0 { next.padding = 40 }
                } }
            ))
            Divider()
            Button(tr("Layout zurücksetzen", "Reset layout")) { document.setLayout(CanvasLayout()) }
        } label: {
            Image(systemName: "rectangle.inset.filled")
                .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(tr("Bildgröße, Drehung und Hintergrund", "Resize, rotate and set background"))
        .help(tr("Bildgröße, Drehung und Hintergrund", "Resize, rotate and set background"))
    }
}

private struct CanvasTextEditor: View {
    let save: (String) -> Void
    private final class Input: ObservableObject {
        @Published var value: String
        init(_ text: String) { value = text }
    }
    @StateObject private var input: Input
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    init(layer: CanvasLayer, save: @escaping (String) -> Void) {
        self.save = save
        _input = StateObject(wrappedValue: Input(layer.text))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Text bearbeiten", "Edit text")).font(.headline)
            TextEditor(text: $input.value)
                .accessibilityLabel(tr("Text der Anmerkung", "Annotation text"))
                .font(.system(size: 16)).autocorrectionDisabled().focused($focused)
                .frame(width: 380, height: 140)
                .padding(6)
                .background(.background, in: RoundedRectangle(cornerRadius: 9))
            HStack {
                if input.value.utf8.count > CanvasDocument.maxTextBytes {
                    Text(tr("Text zu groß", "Text too large")).foregroundStyle(.red)
                } else {
                    Text("\(input.value.count) / 2048").foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Abbrechen", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Übernehmen", "Apply")) { save(input.value); dismiss() }
                    .disabled(input.value.utf8.count > CanvasDocument.maxTextBytes || input.value.count > 2048 || input.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(24)
        .onAppear { focused = true }
    }
}

private struct ResizeDialog: View {
    @ObservedObject var document: CanvasDocument
    @Environment(\.dismiss) var dismiss
    @LocalState var width = true
    @LocalState var value = ""

    var body: some View {
        VStack(alignment: .leading,spacing: 16) {
            Text(tr("Bildgröße in Pixeln","Image size in pixels")).font(.headline)
            HStack {
                Picker(tr("Abmessung", "Dimension"),selection: $width) {
                    Text(tr("Breite","Width")).tag(true)
                    Text(tr("Höhe","Height")).tag(false)
                }.labelsHidden().frame(width: 120)
                TextField("px",text: $value).frame(width: 100)
                    .accessibilityLabel(width ? tr("Breite in Pixeln", "Width in pixels") : tr("Höhe in Pixeln", "Height in pixels"))
                Text("px")
            }
            let proposal = try? document.fitting(Int(value) ?? 0, byWidth: width)
            if let proposal {
                let size = proposedSize(proposal)
                Text("\(Int(size.width)) × \(Int(size.height)) px").monospacedDigit()
            } else {
                Text(tr("Ziel zu groß oder kleiner als der Rand.", "Size exceeds limits or is smaller than the padding.")).foregroundStyle(.red)
            }
            Text(tr("Seitenverhältnis bleibt erhalten. Der Rand ist im Zielmaß enthalten.",
                    "Aspect ratio is preserved. The target includes the padding.")).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Abbrechen","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Übernehmen","Apply")) {
                    if let proposal { document.setLayout(proposal); dismiss() }
                }.disabled(proposal == nil).keyboardShortcut(.defaultAction)
            }
        }.frame(width: 360).padding(24)
            .onAppear { value = String(Int(document.outputSize.width)) }
            .onChange(of: width) { _,byWidth in value = String(Int(byWidth ? document.outputSize.width : document.outputSize.height)) }
    }

    private func proposedSize(_ layout: CanvasLayout) -> CGSize {
        var scene = document.scene
        scene.layout = layout
        return scene.outputSize
    }
}

struct EditorToolStrip: View {
    @ObservedObject var document: CanvasDocument
    var interactive = true
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { Color(cgColor: CanvasInk.yellow.color) }
    private var bar: Color { scheme == .dark ? Color(red: 0.145, green: 0.161, blue: 0.192) : .white }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            toolbar(step: 38, gap: 5, compact: false)
            toolbar(step: 32, gap: 2, compact: false)
            toolbar(step: 32, gap: 4, compact: true)
        }
    }

    private func toolbar(step: CGFloat, gap: CGFloat, compact: Bool) -> some View {
        HStack(spacing: gap) {
            if compact {
                Menu {
                    ForEach(CanvasTool.allCases, id: \.self) { tool in
                        Button { document.choose(tool) } label: {
                            Label(tool.label.name + "  " + tool.rawValue.uppercased(), systemImage: tool.label.symbol)
                        }
                    }
                } label: {
                    Label(document.tool.label.name, systemImage: document.tool.label.symbol)
                        .padding(.horizontal, 10).frame(height: step)
                        .background(accent, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(.black)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
            } else {
                ForEach(CanvasTool.allCases, id: \.self) { tool in
                    let active = document.tool == tool
                    Button { document.choose(tool) } label: {
                        Image(systemName: tool.label.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: step, height: step)
                            .foregroundStyle(active ? Color.black : Color.primary)
                            .background(active ? accent : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(tool.label.name)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help(tool.label.name + "  " + tool.rawValue.uppercased())
                    if tool == .crop || tool == .number { divider }
                }
            }
            divider
            HStack(spacing: gap + 3) {
                ForEach(CanvasInk.allCases, id: \.self) { ink in
                    let active = document.displayInk == ink
                    Button { document.changeInk(ink) } label: {
                        Circle().fill(Color(cgColor: ink.color))
                            .overlay(Circle().stroke(Color.gray.opacity(0.5), lineWidth: 1))
                            .frame(width: step * 0.62, height: step * 0.62)
                            .padding(3)
                            .overlay(Circle().stroke(active ? Color.primary : .clear, lineWidth: 2))
                    }
                    .accessibilityLabel(ink.name)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help(ink.name)
                }
            }
            .disabled(document.selected?.overlay != nil || document.selected?.tool == .redact || document.tool == .redact)
            divider
            if interactive { weightMenu } else { weightLabel }
        }
        .fixedSize()
        .buttonStyle(.plain)
        .padding(8)
        .background(bar, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
    }

    private var divider: some View { Divider().frame(height: 24).padding(.horizontal, 4) }

    private var weightMenu: some View {
        let current = document.selected?.weight ?? document.weight
        let shape = document.selected?.tool ?? document.tool
        return Menu {
            ForEach([1, 2, 4, 6, 8, 10, 12, 16, 24, 32, 48], id: \.self) { value in
                Button("\(value) px") { document.changeWeight(CGFloat(value)) }
            }
            if shape == .rectangle || shape == .ellipse {
                Divider()
                Toggle(tr("Gefüllt", "Filled"), isOn: Binding(
                    get: { document.selected?.filled ?? document.filled },
                    set: { value in
                        if var layer = document.selected {
                            layer.filled = value
                            document.replace(layer)
                        } else { document.filled = value }
                    }
                ))
            }
        } label: {
            weightLabel
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .disabled(document.selected?.overlay != nil || shape == .redact)
        .accessibilityLabel(tr("Strichstärke und Füllung", "Stroke width and fill"))
        .accessibilityValue("\(Int(current)) px")
        .help(tr("Strichstärke und Füllung", "Stroke width and fill"))
    }

    private var weightLabel: some View {
        let current = document.selected?.weight ?? document.weight
        return HStack(spacing: 6) {
                Capsule().frame(width: 20, height: min(12, max(1, current * 0.65)))
                Text("\(Int(current))").fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.caption2)
            }.frame(width: 68, height: 32)
    }
}
