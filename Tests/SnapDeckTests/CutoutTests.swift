import CoreGraphics
import Testing
@testable import SnapDeck

@Test func removeOnlyConnectedBorder() throws {
    let c = try #require(CGContext(data: nil,width: 15,height: 15,bitsPerComponent: 8,bytesPerRow: 60,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    c.setFillColor(red: 1,green: 1,blue: 1,alpha: 1)
    c.fill(CGRect(x: 0,y: 0,width: 15,height: 15))
    let white = try #require(c.makeImage())
    #expect(throws: Cutout.Failure.empty) { try Cutout.removeBorder(white) }
    c.setFillColor(red: 1, green: 0,blue: 0,alpha: 1)
    c.fill(CGRect(x: 3,y: 3,width: 9,height: 9))
    c.setFillColor(red: 1,green: 1,blue: 1,alpha: 1)
    c.fill(CGRect(x: 4,y: 4,width: 7,height: 7))
    let original = try #require(c.makeImage())
    let out = try Cutout.removeBorder(original)
    let data = try #require(out.dataProvider?.data)
    let bytes = try #require(CFDataGetBytePtr(data))
    for y in 0..<15 {
        for x in 0..<15 {
            let at = (y*15+x)*4
            let pixels = (3...11).contains(x) && (3...11).contains(y)
            #expect(bytes[at+3] == (pixels ? 255 : 0))
            #expect(bytes[at] == (pixels ? 255 : 0))
        }
    }
    #expect(bytes[(7*15+7)*4+1] == 255)
}
