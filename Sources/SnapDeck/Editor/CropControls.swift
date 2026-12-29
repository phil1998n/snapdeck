import SwiftUI

@MainActor
struct CropControls: View {
    @ObservedObject var document: CanvasDocument
    @Environment(\.colorScheme) private var scheme
    @LocalState private var inspector = false

    var body: some View {
        if let frame = document.cropFrame {
            let rect = frame.pixels
            let output = document.proposedCropSize
            HStack(spacing: 10) {
                Button { inspector = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3")
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(Int(rect.width)) × \(Int(rect.height)) px").fontWeight(.semibold)
                            if output != rect.size {
                                Text(tr("Ausgabe", "Output") + " \(Int(output.width)) × \(Int(output.height))")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("X \(Int(rect.minX))   Y \(Int(rect.minY))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .frame(height: 38)
                    .padding(.horizontal, 10)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                }
                .accessibilityLabel(tr("Ausschnitt exakt einstellen", "Set precise crop"))
                .accessibilityValue("\(Int(rect.width)) × \(Int(rect.height)) px")
                .help(tr("Position und Abmessungen in Pixeln eingeben", "Enter exact pixel position and dimensions"))
                .sheet(isPresented: $inspector) {
                    CropInspector(document: document, frame: frame)
                }
                Button { document.setCropPixels(frame.extent) } label: {
                    Image(systemName: "arrow.counterclockwise").frame(width: 32, height: 32)
                }
                .disabled(rect == frame.extent)
                .accessibilityLabel(tr("Rahmen zurücksetzen", "Reset crop frame"))
                .help(tr("Rahmen zurücksetzen", "Reset crop frame"))
                Divider().frame(height: 24)
                Button(action: document.cancelCrop) {
                    Text(tr("Abbrechen", "Cancel")).frame(height: 32).padding(.horizontal, 6)
                }
                .help(tr("Abbrechen · Esc", "Cancel · Esc"))
                Button(action: document.applyCrop) {
                    Label(tr("Anwenden", "Apply"), systemImage: "checkmark")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12).frame(height: 34)
                        .foregroundStyle(.black)
                        .background(Color(cgColor: CanvasInk.yellow.color), in: RoundedRectangle(cornerRadius: 9))
                }
                .help(tr("Zuschnitt anwenden · ↩", "Apply crop · ↩"))
            }
            .font(.system(size: 13))
            .buttonStyle(.plain)
            .fixedSize()
            .padding(8)
            .background(scheme == .dark ? Color(red: 0.145, green: 0.161, blue: 0.192) : .white,
                        in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
        }
    }
}

@MainActor
private struct CropInspector: View {
    @ObservedObject var document: CanvasDocument
    let frame: CropFrame
    @Environment(\.dismiss) private var dismiss
    @LocalState private var x = ""
    @LocalState private var y = ""
    @LocalState private var width = ""
    @LocalState private var height = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Ausschnitt in Pixeln", "Crop in pixels")).font(.headline)
            Text(tr("Vom linken oberen Bildrand aus, vor Skalierung und ohne Rahmen.",
                    "From the top-left image corner, before scaling and without padding."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("X")
                    field($x, name: tr("Abstand links", "Left inset"))
                    Text("Y")
                    field($y, name: tr("Abstand oben", "Top inset"))
                }
                GridRow {
                    Text(tr("Breite", "Width"))
                    field($width, name: tr("Breite", "Width"))
                    Text(tr("Höhe", "Height"))
                    field($height, name: tr("Höhe", "Height"))
                }
            }
            let proposal = frame.preciseRect(x: x, y: y, width: width, height: height)
            HStack {
                Text("\(Int(frame.extent.width)) × \(Int(frame.extent.height)) px")
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button(tr("Abbrechen", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(tr("Rahmen setzen", "Set Frame")) {
                    if let proposal, document.cropFrame == frame { document.setCropPixels(proposal) }
                    dismiss()
                }
                .disabled(proposal == nil || document.cropFrame != frame)
                .keyboardShortcut(.defaultAction)
            }
            if proposal == nil {
                Text(tr("Ganze Pixel innerhalb des Bildes angeben. Mindestgröße 1 × 1 px.",
                        "Enter whole pixels within the image. Minimum size is 1 × 1 px."))
                    .foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(width: 410)
        .onAppear {
            let rect = frame.pixels
            x = String(Int(rect.minX))
            y = String(Int(rect.minY))
            width = String(Int(rect.width))
            height = String(Int(rect.height))
        }
    }

    private func field(_ value: Binding<String>, name: String) -> some View {
        TextField("px", text: value)
            .frame(width: 90)
            .monospacedDigit()
            .accessibilityLabel(name)
    }
}

extension CropFrame {
    func preciseRect(x: String, y: String, width: String, height: String) -> CGRect? {
        guard let x = Int(x), let y = Int(y), let width = Int(width), let height = Int(height),
              x >= 0, y >= 0, width >= 1, height >= 1 else { return nil }
        let rect = CGRect(x: x, y: y, width: width, height: height)
        return extent.contains(rect) ? rect : nil
    }
}
