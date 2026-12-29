import CoreGraphics
import Foundation
import Testing
@testable import SnapDeck

@Suite(.serialized)
struct ScrollTests {
    /// F5. The first two channels encode the absolute row number, the third
    /// provides stable horizontal texture. Sticky bands use reserved row IDs.
    private func fixture(start: Int, rows: Int, width: Int = 57, header: Int = 0, footer: Int = 0,
                         period: Int? = nil, movingPixel: Bool = false, horizontal: Int = 0) -> Data {
        var bytes = Data()
        bytes.reserveCapacity(width * (header + rows + footer) * 4)
        for y in -header..<(rows + footer) {
            var id = start + y
            if let period { id %= period }
            if y < 0 { id = 60_000 + y }
            if y >= rows { id = 61_000 + y - rows }
            for x in 0..<width {
                let v = (x + horizontal) * 173 + id * 47 + 61
                bytes.append(UInt8(truncatingIfNeeded: id))
                bytes.append(UInt8(truncatingIfNeeded: id >> 8))
                let change = movingPixel && x == 5 && y == rows / 2 ? 128 : 0
                bytes.append(UInt8(truncatingIfNeeded: v + change))
                bytes.append(255)
            }
        }
        return bytes
    }

    private func image(_ bytes: Data, width: Int = 57) throws -> CGImage {
        let provider = try #require(CGDataProvider(data: bytes as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CGImage(width: width, height: bytes.count / (width * 4),
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func verify(_ session: Stitcher, expected: Data, width: Int = 57) throws {
        let result = try session.output()
        #expect(result.width == width)
        #expect(result.height == expected.count / (width * 4))
        #expect(result.bytesPerRow == width * 4)
        let bytes = try #require(result.dataProvider?.data)
        #expect((bytes as Data) == expected)
    }

    @Test(arguments: [false, true])
    func allRowsExactlyOnceWithFixedBands(upward: Bool) throws {
        let positions = [0, 47, 73, 104, 117, 168, 216]
        var session = Stitcher()
        let order = upward ? Array(positions.reversed()) : positions
        for start in order {
            let frame = try image(fixture(start: start, rows: 84, header: 7, footer: 8))
            try session.add(frame)
        }
        #expect(session.count == 7)
        try verify(session, expected: fixture(start: 0, rows: 300, header: 7, footer: 8))
    }

    @Test func rejectUnstableInputsAndRecover() throws {
        var session = Stitcher()
        #expect(throws: Stitcher.Failure.empty) { try session.output() }
        let first = try image(fixture(start: 0, rows: 80))
        try session.add(first)
        #expect(throws: Stitcher.Failure.unchanged) { try session.add(first) }
        #expect(throws: Stitcher.Failure.sizeChanged) {
            try session.add(image(fixture(start: 12, rows: 81)))
        }
        #expect(throws: Stitcher.Failure.uncertain) {
            try session.add(image(fixture(start: 22, rows: 80, movingPixel: true)))
        }
        #expect(throws: Stitcher.Failure.uncertain) {
            try session.add(image(fixture(start: 15, rows: 80, horizontal: 1)))
        }
        #expect(throws: Stitcher.Failure.uncertain) {
            try session.add(image(fixture(start: 61, rows: 80)))
        }
        #expect(session.count == 1)
        try verify(session, expected: fixture(start: 0, rows: 80))
        try session.add(image(fixture(start: 60, rows: 80)))
        #expect(throws: Stitcher.Failure.reversed) {
            try session.add(image(fixture(start: 40, rows: 80)))
        }
        try session.add(image(fixture(start: 61, rows: 80)))
        #expect(session.count == 3)
        try verify(session, expected: fixture(start: 0, rows: 141))
    }

    @Test func repeatingPatternIsNotUnique() throws {
        var session = Stitcher()
        try session.add(image(fixture(start: 0, rows: 96, period: 13)))
        #expect(throws: Stitcher.Failure.uncertain) {
            try session.add(image(fixture(start: 3, rows: 96, period: 13)))
        }
        #expect(session.count == 1)
        try verify(session, expected: fixture(start: 0, rows: 96, period: 13))
    }

    @Test func frameAndHeightLimitsPreserveAcceptedOutput() throws {
        var session = Stitcher()
        #expect(throws: Stitcher.Failure.frameSize) {
            try session.add(image(fixture(start: 0, rows: 15)))
        }
        for y in 0..<64 { try session.add(image(fixture(start: y, rows: 16))) }
        #expect(throws: Stitcher.Failure.limit) { try session.add(image(fixture(start: 64, rows: 16))) }
        try verify(session, expected: fixture(start: 0, rows: 79))
        var tall = Stitcher()
        for y in stride(from: 0, through: 24_576, by: 6_144) {
            try tall.add(image(fixture(start: y, rows: 8_192, width: 8), width: 8))
        }
        #expect(throws: Stitcher.Failure.limit) {
            try tall.add(image(fixture(start: 24_577, rows: 8_192, width: 8), width: 8))
        }
        try verify(tall, expected: fixture(start: 0, rows: 32_768, width: 8), width: 8)
    }
}
