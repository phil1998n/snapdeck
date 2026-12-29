import Foundation
import Testing
@testable import SnapDeck

// The two literal arguments of tr() are the catalog. Require a deliberate
// update to this check if the app later switches to string catalogs.
@Test func germanAndEnglishPairsStayConsistent() throws {
    let source = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/SnapDeck")
    let files = try #require(FileManager.default.enumerator(at: source,includingPropertiesForKeys: nil))
    let matcher = try NSRegularExpression(pattern: #"\btr\(\s*"([^"]*)"\s*,\s*"([^"]*)"\s*\)"#)
    let calls = try NSRegularExpression(pattern: #"\btr\("#)
    var translations = [String:String]()
    var count = 0
    for case let file as URL in files where file.pathExtension == "swift" {
        let text = try String(contentsOf: file,encoding: .utf8).replacingOccurrences(of: "func tr(", with: "func translated(") as NSString
        let range = NSRange(location: 0,length: text.length)
        let pairs = matcher.matches(in: text as String,range: range)
        #expect(pairs.count == calls.numberOfMatches(in: text as String,range: range))
        for pair in pairs {
            let de = text.substring(with: pair.range(at: 1))
            let en = text.substring(with: pair.range(at: 2))
            #expect(!de.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(de.components(separatedBy: "\\(").count == en.components(separatedBy: "\\(").count)
            if let prior = translations[de] { #expect(prior == en) }
            translations[de] = en
            count += 1
        }
    }
    #expect(count >= 300)
    print("DE_EN_PAIRS \(count) calls · \(translations.count) unique German strings")
}
