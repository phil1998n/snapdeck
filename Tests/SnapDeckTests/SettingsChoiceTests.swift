import SwiftUI
import Testing
@testable import SnapDeck

/// Detached SwiftUI controls only. All selection bindings are local to the test.
@MainActor struct SettingsChoiceTests {
    private func render<V: View>(_ view: V, scheme: ColorScheme) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme,scheme))
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }

    private func verify<Value: Hashable>(_ choices: [(Value,String)],scheme: ColorScheme) throws {
        var current = choices[0].0
        let control = SettingsChoices(title: "Choice",selection: Binding(get: { current },set: { current = $0 }),
                                      options: choices)
        for index in choices.indices {
            control.select(index)
            #expect(current == choices[index].0)
            let image = try render(control.frame(width: 280,height: 34),scheme: scheme)
            for column in choices.indices {
                let x = floor((CGFloat(column) + 0.5) * 280 / CGFloat(choices.count))
                let color = try #require(CaptureGeometry.hex(at: CGPoint(x: x,y: 6),in: image))
                #expect((color == "#FFCB1F") == (index == column))
            }
        }
        let last = current
        control.select(-1)
        control.select(choices.count)
        #expect(current == last)
    }

    @Test func eachOptionKeepsExactlyOneHighlightWithoutFocus() throws {
        for scheme in [ColorScheme.light,.dark] {
            try verify(SettingsOptions.languages,scheme: scheme)
            try verify(SettingsOptions.delays,scheme: scheme)
            try verify(SettingsOptions.limits,scheme: scheme)
            try verify(SettingsOptions.formats,scheme: scheme)
            try verify([(true,"Beim Überfahren"),(false,"Per Klick")],scheme: scheme)
            try verify([(true,"Bottom left"),(false,"Bottom right")],scheme: scheme)
            for enabled in [false,true] {
                let control = SettingsSwitch(title: "Cache",isOn: .constant(enabled))
                let image = try render(control.frame(width: 100,height: 32,alignment: .trailing),scheme: scheme)
                let track = try #require(CaptureGeometry.hex(at: CGPoint(x: 72,y: 16),in: image))
                #expect((track == "#FFCB1F") == enabled)
            }
        }
    }

    @Test func choiceSamplesGermanEnglishLightDark() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build")
        for code in ["de","en"] {
            for scheme in [ColorScheme.light,.dark] {
                let dark = scheme == .dark
                let content = ChoiceSample(german: code == "de")
                    .frame(width: 540,height: 430).background(dark ? Color.sdDark : Color.white)
                let image = try render(content,scheme: scheme)
                #expect(image.width == 540 && image.height == 430)
                let file = "offscreen-choices-" + code + (dark ? "-dark.png" : "-light.png")
                try ImageIOService.png(image).write(to: root.appendingPathComponent(file),options: .atomic)
            }
        }
    }
}

private struct ChoiceSample: View {
    let german: Bool

    private func row<V: View>(_ name: String,_ control: V) -> some View {
        HStack {
            Text(name)
            Spacer()
            control.frame(width: 280,alignment: .trailing)
        }.frame(height: 44)
    }

    var body: some View {
        let words = german ? (on:"Ein",off:"Aus") : (on:"On",off:"Off")
        let position = german ? [(true,"Links unten"),(false,"Rechts unten")] : [(true,"Bottom left"),(false,"Bottom right")]
        let hover = german ? [(true,"Beim Überfahren"),(false,"Per Klick")] : [(true,"On hover"),(false,"On click")]
        VStack(alignment: .leading,spacing: 3) {
            Text(german ? "Sprache" : "Language").font(.headline)
            SettingsChoices(title: "Language",selection: .constant(german ? "de" : "en"),options: SettingsOptions.languages)
                .padding(.bottom,5)
            row(german ? "Mauszeiger einblenden" : "Include pointer",
                SettingsSwitch(title: "Cursor",isOn: .constant(true),stateLabels: words))
            row(german ? "RAM-Cache für eine Stunde" : "One-hour memory cache",
                SettingsSwitch(title: "Cache",isOn: .constant(false),stateLabels: words))
            row(german ? "Verzögerung" : "Delay",
                SettingsChoices(title: "Delay",selection: .constant(3),options: SettingsOptions.delays))
            row("Position", SettingsChoices(title: "Position",selection: .constant(false),options: position))
            row(german ? "Auffächern" : "Expand",
                SettingsChoices(title: "Expand",selection: .constant(true),options: hover))
            row(german ? "Aufnahmen im Deck" : "Shots in Deck",
                SettingsChoices(title: "Deck",selection: .constant(10),options: SettingsOptions.limits))
            row("Format", SettingsChoices(title: "Format",selection: .constant("png"),options: SettingsOptions.formats))
        }.padding(.horizontal,22)
    }
}
