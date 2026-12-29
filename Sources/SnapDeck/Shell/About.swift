import SwiftUI

struct AppRelease: Equatable {
    let version: String
    let build: String

    init(info: [String:Any]) {
        version = info["CFBundleShortVersionString"] as? String ?? "–"
        build = info["CFBundleVersion"] as? String ?? "–"
    }
    static var current: Self { .init(info: Bundle.main.infoDictionary ?? [:]) }
}

enum AboutDocument: String, CaseIterable, Identifiable {
    case privacy = "PRIVACY.md", credits = "CREDITS.md", license = "LICENSE"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .privacy: tr("Datenschutz","Privacy")
        case .credits: tr("Mitwirkende und Lizenzen","Credits and Licenses")
        case .license: "GNU General Public License v3.0"
        }
    }

    var online: URL { AboutSettings.repository.appendingPathComponent("blob/main/" + rawValue) }

    func read(from root: URL?, english: Bool) -> String? {
        guard let root, let text = try? String(contentsOf: root.appendingPathComponent(rawValue),encoding: .utf8),
              !text.isEmpty else { return nil }
        if self == .license { return text }
        let languages = text.components(separatedBy: "\n# ")
        guard languages.count == 2 else { return nil }
        return english ? "# " + languages[1] : languages[0]
    }
}

struct AboutSettings: View {
    let icon: Image
    var release = AppRelease.current
    @Environment(\.colorScheme) private var scheme
    @LocalState private var document: AboutDocument?
    static let website = URL(string: "https://pniebler.de")!
    static let repository = URL(string: "https://github.com/phil1998n/snapdeck")!
    static var links: [URL] { [website,repository,AboutDocument.privacy.online] }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(alignment: .leading,spacing: 16) {
            HStack(spacing: 16) {
                icon.resizable().scaledToFit().frame(width: 92,height: 92)
                    .shadow(color: .black.opacity(0.13),radius: 8,y: 4).accessibilityHidden(true)
                VStack(alignment: .leading,spacing: 6) {
                    HStack(alignment: .center,spacing: 10) {
                        Text("SnapDeck").font(.system(size: 28,weight: .bold,design: .rounded))
                        Text("\(release.version)  ·  Build \(release.build)")
                            .font(.system(size: 11,weight: .semibold)).monospacedDigit()
                            .padding(.horizontal,9).padding(.vertical,4)
                            .foregroundStyle(Color.sdInk).background(Color.sdYellow,in: Capsule())
                    }
                    Text(tr("Native Mac-App zum Aufnehmen, Bearbeiten und Schwärzen von Screenshots. Alles lokal auf deinem Mac.",
                            "A native Mac app for capturing, editing and redacting screenshots. Everything stays on your Mac until you share it."))
                        .font(.system(size: 13)).fixedSize(horizontal: false,vertical: true)
                    HStack(spacing: 6) {
                        Text(tr("Idee und Entwicklung","Concept and development")).foregroundStyle(.secondary)
                        Text("Philipp Niebler").fontWeight(.bold)
                    }.font(.system(size: 13))
                }
            }.frame(maxWidth: .infinity,alignment: .leading)
            HStack(spacing: 12) {
                projectLink(Self.website,"globe",tr("Website","Website"),"pniebler.de")
                projectLink(Self.repository,"chevron.left.forwardslash.chevron.right","GitHub",
                            tr("Code, Fehler und Ideen","Code, issues and ideas"))
            }
            group {
                HStack(spacing: 10) {
                    Link(destination: AboutDocument.privacy.online) {
                        row("hand.raised.fill",tr("Datenschutz","Privacy"),
                            tr("Hinweise auf GitHub","Read on GitHub"),external: true)
                    }.buttonStyle(.plain)
                    Spacer(minLength: 0)
                    ActionChip(symbol: "doc.text",title: tr("Offline lesen","Read Offline"),text: true) { document = .privacy }
                }
                Divider()
                HStack(spacing: 10) {
                    Link(destination: AboutDocument.license.online) {
                        row("doc.text.fill","GNU GPL v3.0", "© 2026 Philipp Niebler",external: true)
                    }.buttonStyle(.plain)
                    Spacer(minLength: 0)
                    ActionChip(symbol: "book",title: tr("Lizenz lesen","Read License"),text: true) { document = .license }
                }
                Text(tr("Für den Quellcode gilt ausschließlich Version 3. Keine Gewährleistung im gesetzlich zulässigen Umfang.",
                        "The source code is licensed under version 3 only. No warranty to the extent permitted by law."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true)
            }
            Text(tr("Möglich gemacht durch","Made possible by")).font(.headline)
            group {
                row("textformat","San Francisco · SF Symbols",
                    tr("Systemschrift und Symbole von Apple","System fonts and symbols by Apple"))
                Divider()
                row("square.stack.3d.up","SwiftUI · AppKit · ScreenCaptureKit · Vision",
                    tr("Apple-Systembibliotheken für Oberfläche, Aufnahme und Erkennung",
                       "Apple system frameworks for UI, capture and recognition"))
                Divider()
                row("hammer","Swift · Swift Package Manager · Swift Testing",
                    tr("Entwickelt mit der Swift-Toolchain. Keine externen Git-Bibliotheken.",
                       "Built with the Swift toolchain. No external Git libraries."))
                HStack {
                    ActionChip(symbol: "list.bullet",title: tr("Mitwirkende und Lizenzen","Credits and Licenses"),text: true) {
                        document = .credits
                    }
                    Spacer()
                    Link(destination: AboutDocument.credits.online) {
                        Label(tr("Auf GitHub","On GitHub"),systemImage: "arrow.up.right.square")
                            .font(.system(size: 12,weight: .medium)).padding(.horizontal,10).frame(height: 32)
                            .background(Color.primary.opacity(0.06),in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .sheet(item: $document) { AboutReader(document: $0) }
    }

    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading,spacing: 11) { content() }
            .padding(15).frame(maxWidth: .infinity,alignment: .leading)
            .background(dark ? Color.white.opacity(0.065) : Color.white.opacity(0.94),in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.16)))
    }

    private func projectLink(_ url: URL,_ symbol: String,_ title: String,_ subtitle: String) -> some View {
        Link(destination: url) {
            group { row(symbol,title,subtitle,external: true) }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func row(_ symbol: String,_ title: String,_ subtitle: String,external: Bool = false) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 16,weight: .medium))
                .foregroundStyle(external ? Color.sdInk : Color.primary)
                .frame(width: 34,height: 34)
                .background(external ? Color.sdYellow : Color.primary.opacity(0.065),in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading,spacing: 3) {
                Text(title).font(.system(size: 13,weight: .semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false,vertical: true)
            if external {
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right").font(.callout).foregroundStyle(.secondary)
            }
        }.contentShape(Rectangle())
    }
}

private struct AboutReader: View {
    let document: AboutDocument
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading,spacing: 14) {
            HStack {
                Text(document.title).font(.title3.bold())
                Spacer()
                Button(tr("Schließen","Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            if let text = document.read(from: Bundle.main.resourceURL,english: tr("de","en") == "en") {
                ScrollView {
                    if document == .license {
                        Text(verbatim: text).font(.system(size: 12,design: .monospaced))
                            .fixedSize(horizontal: false,vertical: true).textSelection(.enabled)
                    } else {
                        let lines = text.components(separatedBy: "\n").filter { !$0.isEmpty }
                        VStack(alignment: .leading,spacing: 11) {
                            ForEach(lines.indices,id: \.self) { i in
                                let line = lines[i]
                                if line.hasPrefix("#") {
                                    Text(verbatim: String(line.drop(while: { $0 == "#" || $0 == " " }))).font(.headline)
                                } else if line.hasPrefix("https://"), let url = URL(string: line) {
                                    Link(line,destination: url)
                                } else {
                                    Text(verbatim: line).fixedSize(horizontal: false,vertical: true).textSelection(.enabled)
                                }
                            }
                        }.frame(maxWidth: .infinity,alignment: .leading)
                    }
                }
            } else {
                Link(tr("Auf GitHub öffnen","Open on GitHub"),destination: document.online)
            }
        }.padding(22).frame(width: 568,height: 450)
    }
}
