import AppKit
import Testing
@testable import SnapDeck

/// Detached selection views receive only the events created here, directly.
@MainActor struct QuickCaptureTests {
    private func selection(_ mode: CaptureMode, _ trigger: CaptureTrigger,
                           perform: @escaping (CaptureChoice) -> Void) throws -> CaptureSelection {
        let context = try #require(CGContext(data: nil,width: 640,height: 480,bitsPerComponent: 8,bytesPerRow: 2560,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let view = CaptureSelection(size: CGSize(width: 320,height: 240),image: image,mode: mode,
                                    windows: [.init(id: 47,owner: 42,frame: CGRect(x: 10,y: 10,width: 210,height: 150))],
                                    trigger: trigger,perform: perform)
        #expect(view.window == nil)
        return view
    }

    private func mouse(_ type: NSEvent.EventType,_ x: CGFloat,_ y: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type,location: CGPoint(x: x,y: y),modifierFlags: [],
            timestamp: 0,windowNumber: 0,context: nil,eventNumber: 1,clickCount: 1,pressure: 1))
    }

    private func key(_ code: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown,location: .zero,modifierFlags: [],timestamp: 0,windowNumber: 0,
            context: nil,characters: "",charactersIgnoringModifiers: "",isARepeat: false,keyCode: code))
    }

    @Test func shortcutCapturesFinalPointerExactlyOnce() throws {
        for mode in [CaptureMode.region,.text,.measure,.color,.scroll] {
            var results = [CaptureChoice]()
            let view = try selection(mode,.shortcut) { results.append($0) }
            view.mouseDown(with: try mouse(.leftMouseDown,200,180))
            view.mouseDragged(with: try mouse(.leftMouseDragged,120,75))
            view.keyDown(with: try key(36))
            #expect(results.isEmpty)
            view.mouseUp(with: try mouse(.leftMouseUp,30,40))
            guard case .area(let rect,let selected) = results.first else {
                Issue.record("Missing release capture"); continue
            }
            #expect(rect == CGRect(x: 30,y: 40,width: 170,height: 140))
            #expect(selected == mode)
            view.mouseUp(with: try mouse(.leftMouseUp,31,42))
            view.keyDown(with: try key(36))
            view.cancelOperation(nil)
            #expect(results.count == 1)
        }
    }

    @Test func scrollReleasesImmediatelyButMenuRegionCanBeAdjusted() throws {
        var results = [CaptureChoice]()
        for mode in [CaptureMode.scroll,.region] {
            let view = try selection(mode,.menu) { results.append($0) }
            view.mouseDown(with: try mouse(.leftMouseDown,40,50))
            view.mouseUp(with: try mouse(.leftMouseUp,170,130))
            if mode == .region {
                #expect(results.isEmpty)
                view.keyDown(with: try key(124))
                view.keyDown(with: try key(36))
            }
            guard case .area(let rect,let selected) = results.first else {
                Issue.record("Selection did not resolve"); continue
            }
            #expect(selected == mode)
            #expect(rect.minX == (mode == .scroll ? 40 : 40.5))
            #expect(results.count == 1)
            results.removeAll()
        }
    }

    @Test func escapeStrayReleaseAndSmallGesturesCannotCapture() throws {
        for (mode,x,y,cancel) in [(CaptureMode.region,40,50,false),(.text,41,160,false),
                                  (.scroll,52,55,false),(.region,150,180,true)] {
            var results = [CaptureChoice]()
            let view = try selection(mode,.shortcut) { results.append($0) }
            view.mouseUp(with: try mouse(.leftMouseUp,160,100))
            #expect(results.isEmpty)
            view.mouseDown(with: try mouse(.leftMouseDown,40,50))
            if cancel { view.keyDown(with: try key(53)) }
            view.mouseUp(with: try mouse(.leftMouseUp,CGFloat(x),CGFloat(y)))
            view.keyDown(with: try key(36))
            #expect(results.count == 1)
            guard case .cancel = results.first else { Issue.record("Unexpected capture"); continue }
        }
    }

    @Test func windowClickAndSinglePixelRemainDirect() throws {
        var results = [CaptureChoice]()
        let view = try selection(.window,.shortcut) { results.append($0) }
        view.mouseDown(with: try mouse(.leftMouseDown,60,55))
        guard case .window(let window,_) = results.first else { Issue.record("No window"); return }
        #expect(window.id == 47)
        view.mouseUp(with: try mouse(.leftMouseUp,60,55))
        #expect(results.count == 1)
        let picker = try selection(.color,.shortcut) { results.append($0) }
        picker.mouseDown(with: try mouse(.leftMouseDown,120,80))
        picker.mouseUp(with: try mouse(.leftMouseUp,120,80))
        guard case .area(let point,.color) = results.last else { Issue.record("No sample"); return }
        #expect(picker.geometry.pixelRect(for: point) == CGRect(x: 240,y: 320,width: 1,height: 1))
    }

    @Test func repeatedKeyDownNeedsReleaseBeforeAnotherCapture() {
        let keys = Hotkeys()
        var presses = [Int]()
        keys.onPress = { presses.append($0) }
        for _ in 0..<100 { keys.receive(3,pressed: true) }
        keys.receive(1,pressed: true)
        keys.receive(3,pressed: false)
        keys.receive(3,pressed: true)
        #expect(presses == [3,1,3])
    }
}
