import Foundation
import Testing
@testable import SnapDeck

@MainActor struct AboutTests {
    private var root: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test func versionAndBuildComeFromBundle() throws {
        let custom = AppRelease(info: ["CFBundleShortVersionString":"7.2","CFBundleVersion":"184"])
        #expect(custom.version == "7.2" && custom.build == "184")
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data,format: nil) as? [String:Any])
        let actual = AppRelease(info: plist)
        #expect(actual.version == "1.0.0" && actual.build == "11")
    }

    @Test func offlineDocumentsMatchProjectLinks() throws {
        for doc in AboutDocument.allCases {
            #expect(doc.online.absoluteString == "https://github.com/phil1998n/snapdeck/blob/main/" + doc.rawValue)
            let en = try #require(doc.read(from: root,english: true))
            let de = try #require(doc.read(from: root,english: false))
            #expect(doc.read(from: nil,english: false) == nil)
            switch doc {
            case .license:
                #expect(en == de && en.utf8.count == 35151)
                #expect(en.contains("Version 3, 29 June 2007") && en.contains("END OF TERMS AND CONDITIONS"))
            case .privacy:
                #expect(en.hasPrefix("# Privacy") && de.hasPrefix("# Datenschutz"))
                #expect(!en.contains("# Datenschutz") && !de.contains("# Privacy"))
                #expect(en.contains("one hour") && de.contains("einer Stunde"))
            case .credits:
                for text in [en,de] {
                    for word in ["GPL-3.0-only","Philipp Niebler","Swift Testing","SF Symbols","Helvetica Bold","LoginPolicy"] {
                        #expect(text.contains(word))
                    }
                }
            }
        }
    }
}
