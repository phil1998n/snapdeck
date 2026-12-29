import AppKit
import Testing
@testable import SnapDeck

struct BrowserTargetTests {
    let selected = CaptureWindow(id: 37,owner: 40,frame: CGRect(x: 0,y: 60,width: 1300,height: 800))
    let region = CGRect(x: 200,y: 230,width: 550,height: 400)

    @Test func unrelatedBrowserHelperShouldNotBlockManualScroll() throws {
        let helper = CaptureWindow(id: 38,owner: 40,frame: CGRect(x: 1050,y: 60,width: 100,height: 30))
        let rows = [ScrollWindowRecord(window: helper),.init(window: selected)]
        let target = try ScrollTarget.select(region: region,records: rows,windows: [helper,selected],ownPID: 20)
        #expect(target.quartz == selected)
        #expect(ScrollWindowRecord.visibleTarget(selected,region: region,in: rows,foreground: 40,ownPID: 20))
    }

    @Test func transparentBrowserHelperIsNotAValidSelection() throws {
        let helper = CaptureWindow(id: 38,owner: 40,frame: CGRect(x: 225,y: 280,width: 80,height: 10))
        let overlay = CaptureWindow(id: 39,owner: 20,frame: selected.frame)
        let rows = [ScrollWindowRecord(window: overlay,layer: 101),.init(window: helper,opacity: 0),.init(window: selected)]
        let target = try ScrollTarget.select(region: region,records: rows,windows: [helper,selected],ownPID: 20)
        #expect(target.quartz == selected)
        try target.verify(records: [.init(window: selected),nil],windows: [selected],ownPID: 20)
        #expect(throws: ScrollSelectionError.covered) {
            try target.verify(records: [.init(window: helper),.init(window: selected)],windows: [selected],ownPID: 20)
        }
    }

    @Test func quartzOrderAndBothCoordinateSystemsStayBound() throws {
        let display = CGRect(x: -1800,y: -280,width: 1800,height: 960)
        let geometry = CaptureGeometry(frame: CGRect(origin: .zero,size: display.size),pixels: CGSize(width: 3600,height: 1920))
        let local = CGRect(x: 200,y: 100,width: 510,height: 430)
        let pixels = try #require(geometry.pixelRect(for: local))
        let source = geometry.sourceRect(pixels)
        let global = source.offsetBy(dx: display.minX,dy: display.minY)
        #expect(global == CGRect(x: -1600,y: 150,width: 510,height: 430))
        let cg = CaptureWindow(id: 12,owner: 40,frame: CGRect(x: -1750,y: -120,width: 1000,height: 750))
        let sc = CaptureWindow(id: 12,owner: 40,frame: cg.frame.offsetBy(dx: 0.5,dy: 0))
        let back = CaptureWindow(id: 13,owner: 80,frame: display)
        let target = try ScrollTarget.select(region: global,records: [.init(window: cg),.init(window: back)],
                                             windows: [back,sc],ownPID: 20)
        #expect(target.quartz == cg && target.shareable == sc)
        try target.verify(records: [.init(window: cg)],windows: [sc],ownPID: 20)
        #expect(throws: ScrollSelectionError.changed) {
            try target.verify(records: [.init(window: sc)],windows: [sc],ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.changed) {
            try target.verify(records: [.init(window: cg)],windows: [cg],ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.covered) {
            try target.verify(records: [.init(window: back),.init(window: cg)],windows: [sc,back],ownPID: 20)
        }
        #expect(throws: ScrollSelectionError.metadata) {
            try target.verify(records: [nil,.init(window: cg)],windows: [sc],ownPID: 20)
        }
        let reused = CaptureWindow(id: 12,owner: 99,frame: cg.frame)
        #expect(throws: ScrollSelectionError.missing) {
            try target.verify(records: [.init(window: reused)],windows: [sc],ownPID: 20)
        }
    }

    @Test func onlyIdentifiedTargetCanStartAfterFocusChange() {
        var state = ScrollFocus(initiator: 71,ownPID: 20)
        #expect(state.permits(71) && state.permits(20) && !state.permits(40))
        state.target = 40
        #expect(state.permits(40) && !state.permits(72) && !state.permits(nil))
        #expect(!state.ready(20,active: true) && !state.ready(71,active: true))
        #expect(!state.ready(40,active: false) && state.ready(40,active: true))
    }
}
