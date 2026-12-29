import Testing
import Foundation
import CoreGraphics
@testable import SnapDeck

@Suite("Capture • geometry and raster")
struct CaptureTests {
    @Test func negativeDisplayRetina() {
        let map = CaptureGeometry(frame: CGRect(x: -1280, y: 0, width: 1280, height: 720),
                                  pixels: CGSize(width: 2560, height: 1440))
        let input = CGRect(x: -1279.75, y: 710.25, width: 4.5, height: 8.5)
        let expected = CGRect(x: 0, y: 2, width: 10, height: 18)
        #expect(map.pixelRect(for: input) == expected)
        #expect(map.sourceRect(expected) == CGRect(x: 0, y: 1, width: 5, height: 9))
        #expect(map.pixel(at: CGPoint(x: -1280, y: 720)) == CGPoint.zero)
        #expect(map.pixel(at: CGPoint(x: 0, y: 0)) == CGPoint(x: 2559, y: 1439))
        #expect(map.pixelRect(for: CGRect(x: -1284, y: -3, width: 5, height: 4))
                == CGRect(x: 0, y: 1438, width: 2, height: 2))
        #expect(map.pixelRect(for: CGRect(x: 0, y: 0, width: 10, height: 10)) == nil)
        #expect(map.pixelRect(for: .zero) == nil)
        #expect(map.pixelRect(for: .infinite) == nil)
        #expect(map.pixelRect(for: .null) == nil)
    }

    @Test func portraitAndMixedDensity() {
        let frame = CGRect(x: 1920, y: -450, width: 1080, height: 1920)
        let area = CGRect(x: 1930, y: 1440, width: 45, height: 20)
        let normal = CaptureGeometry(frame: frame, pixels: frame.size)
        let retina = CaptureGeometry(frame: frame, pixels: CGSize(width: 2160, height: 3840))
        #expect(normal.pixelRect(for: area) == CGRect(x: 10, y: 10, width: 45, height: 20))
        #expect(retina.pixelRect(for: area) == CGRect(x: 20, y: 20, width: 90, height: 40))
        #expect(normal.pixelRect(for: frame) == CGRect(origin: .zero, size: frame.size))
        let quartz = CGRect(x: 1920, y: -390, width: 1080, height: 1920)
        let window = CGRect(x: 1850, y: -290, width: 600, height: 800)
        #expect(CaptureGeometry.localWindow(window, on: quartz)
                == CGRect(x: -70, y: 1020, width: 600, height: 800))
    }

    @Test func scrollOnlyIfSameVisibleWindow() {
        let region = CGRect(x: 30, y: 20, width: 100, height: 60)
        let full = CGRect(x: 10, y: 10, width: 200, height: 100)
        let front = CaptureWindow(id: 1, owner: 101, frame: full)
        let back = CaptureWindow(id: 2, owner: 101, frame: full)
        let cover = CaptureWindow(id: 3, owner: 102, frame: CGRect(x: 125, y: 22, width: 10, height: 8))
        #expect(CaptureWindow.scrollTarget(for: region, in: [front, back]) == front)
        #expect(CaptureWindow.scrollTarget(for: region, in: [back, front]) != front)
        #expect(CaptureWindow.scrollTarget(for: region, in: [cover, front, back]) == nil)
        #expect(CaptureWindow.scrollTarget(for: region, in: []) == nil)
    }

    @Test func dragInAnyDirectionAndConstrain() {
        let start = CGPoint(x: 50, y: 120)
        let end = CGPoint(x: 20, y: 80)
        #expect(CaptureGeometry.drag(from: start, to: end, ratio: nil) == CGRect(x: 20, y: 80, width: 30, height: 40))
        #expect(CaptureGeometry.drag(from: end, to: start, ratio: 1) == CGRect(x: 20, y: 80, width: 30, height: 30))
        #expect(CaptureGeometry.drag(from: start, to: end, ratio: 2) == CGRect(x: 20, y: 105, width: 30, height: 15))
    }

    @Test @MainActor func scrollWithoutPriorSelectionFailsBeforePermissionCheck() {
        let controller = CaptureController()
        var results = [Bool]()
        controller.nextScrollFrame { result in
            if case .failure(CaptureError.scroll) = result { results.append(true) }
            else { results.append(false) }
        }
        controller.cancel()
        controller.endScroll()
        #expect(results == [true])
    }

    @Test func memoryGuard() {
        #expect(CaptureGeometry.validSize(CGSize(width: 7680, height: 4320)))
        #expect(!CaptureGeometry.validSize(CGSize(width: 16384, height: 16384)))
        #expect(!CaptureGeometry.validSize(CGSize(width: CGFloat.infinity, height: 100)))
        #expect(!CaptureGeometry.validSize(CGSize(width: 1, height: 0)))
        #expect(!CaptureGeometry.validSize(CGSize(width: 2.5, height: 32)))
    }

    @Test func topLeftCropAndLoupe() throws {
        let bytes: [UInt8] = [
            255,0,0,255,   0,255,0,255,   0,0,255,255,
            1,2,3,255,     4,5,6,255,     7,8,9,255,
            20,30,40,255,  50,60,70,255,  80,90,100,255
        ]
        let data = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try #require(CGImage(width: 3, height: 3, bitsPerComponent: 8, bitsPerPixel: 32,
                                          bytesPerRow: 12, space: space,
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                          provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let rect = CGRect(x: 1, y: 0, width: 2, height: 2)
        let crop = try #require(CaptureGeometry.copyPixels(rect, from: image))
        #expect(crop.width == 2 && crop.height == 2)
        #expect(CaptureGeometry.hex(at: .zero, in: crop) == "#00FF00")
        #expect(CaptureGeometry.hex(at: CGPoint(x: 1, y: 1), in: crop) == "#070809")
        #expect(CaptureGeometry.hex(at: CGPoint(x: 2, y: 2), in: image) == "#505A64")
        #expect(CaptureGeometry.copyPixels(rect.offsetBy(dx: 1, dy: 0), from: image) == nil)
    }
}
