import AppKit
import Testing
@testable import SnapDeck

struct DeckPanelTests {
    @Test func sharedBottomAnchorAcrossVisibleFrames() {
        for visible in [
            CGRect(x: 0,y: 82,width: 1440,height: 798),
            CGRect(x: -1860,y: -450,width: 1820,height: 1020),
            CGRect(x: 62,y: 1100,width: 620,height: 404)
        ] {
            for left in [false,true] {
                let compact = DeckLayout.frame(visible: visible,count: 3,left: left,expanded: false)
                #expect(compact.width == 312 && compact.height == 328)
                #expect(compact.minY == visible.minY + 24)
                #expect(left ? compact.minX == visible.minX + 22 : compact.maxX == visible.maxX - 22)
                for count in 2...20 {
                    let fan = DeckLayout.frame(visible: visible,count: count,left: left,expanded: true)
                    #expect(fan.minX == compact.minX && fan.minY == compact.minY && fan.maxX == compact.maxX)
                    #expect(fan.maxY > compact.maxY && visible.contains(fan))
                }
            }
        }
    }

    @Test func crossPanelHoverAndDragTransitions() {
        let visible = CGRect(x: -1600,y: 55,width: 1600,height: 820)
        let compact = DeckLayout.frame(visible: visible,count: 3,left: false,expanded: false)
        let fan = DeckLayout.frame(visible: visible,count: 3,left: false,expanded: true)
        let first = CGPoint(x: compact.midX,y: compact.midY)
        let top = CGPoint(x: compact.midX,y: fan.maxY - 30)
        let outside = CGPoint(x: compact.minX - 10,y: fan.maxY - 30)
        func change(_ point: CGPoint,wide: Bool = true,hover: Bool = true,count: Int = 3,
                    down: Bool = false,drag: Bool = false,modal: Bool = false) -> Bool? {
            DeckLayout.transition(inside: (wide ? fan : compact).contains(point),expanded: wide,hover: hover,
                                  count: count,pressed: down,dragging: drag,modal: modal)
        }
        #expect(change(first,wide: false) == true)
        #expect(change(first,wide: false,hover: false) == nil)
        #expect(change(first,wide: false,count: 1) == nil)
        #expect(change(first,wide: false,down: true) == nil)
        #expect(!compact.contains(top) && fan.contains(top) && change(top) == nil)
        #expect(change(outside,drag: true) == nil)
        #expect(change(outside,down: true) == nil)
        #expect(change(outside,modal: true) == nil)
        #expect(change(outside) == false)
    }

    @Test func manualControlsAvoidSelectionOrAtLeastTheReleasePoint() {
        let visible = CGRect(x: -1600,y: 60,width: 1600,height: 820)
        for selection in [CGRect(x: -800,y: 80,width: 760,height: 600),visible] {
            let center = CGPoint(x: selection.midX,y: selection.midY)
            for x in [selection.minX + 40,selection.maxX - 40] {
                for y in [selection.minY + 40,selection.maxY - 40] {
                    let pointer = CGPoint(x: x,y: y)
                    let panel = ScrollPanelPlacement.place(in: visible,avoiding: center,selection: selection,pointer: pointer)
                    #expect(visible.contains(panel))
                    #expect(!panel.contains(center) && !panel.contains(pointer))
                    if selection != visible { #expect(!panel.intersects(selection)) }
                }
            }
        }
    }

    @Test func oneResizePerTransitionWithStableClipAnchor() {
        #expect(DeckTransition.duration == 0.125)
        let visible = CGRect(x: -1600,y: 60,width: 1600,height: 820)
        let pile = DeckLayout.frame(visible: visible,count: 3,left: false,expanded: false)
        for count in [2,3,7,20] {
            let fan = DeckLayout.frame(visible: visible,count: count,left: false,expanded: true)
            let open = DeckTransition(from: pile,to: fan,expanding: true,animate: true)
            let close = DeckTransition(from: fan,to: pile,expanding: false,animate: true)
            #expect(open.animated && close.animated)
            #expect(open.startFrame == fan && open.finalFrame == fan)
            #expect(close.startFrame == fan && close.finalFrame == pile)
            for flipped in [false,true] {
                let full = open.revealBounds(flipped: flipped,open: true)
                let clip = close.revealBounds(flipped: flipped,open: false)
                #expect(full.size == fan.size && clip.size == pile.size)
                #expect(full.contains(clip))
                #expect(flipped ? clip.maxY == full.maxY : clip.minY == full.minY)
            }
        }
    }

    @Test func reducedMotionOrChangedDisplaySettlesImmediately() {
        let small = CGRect(x: 950,y: 50,width: 312,height: 328)
        let big = CGRect(x: 950,y: 50,width: 312,height: 650)
        let shifted = small.offsetBy(dx: -1200,dy: 70)
        for immediate in [
            DeckTransition(from: small,to: big,expanding: true,animate: false),
            DeckTransition(from: big,to: small,expanding: false,animate: false),
            DeckTransition(from: big,to: shifted,expanding: false,animate: true),
            DeckTransition(from: big,to: big,expanding: true,animate: true)
        ] {
            #expect(!immediate.animated)
            #expect(immediate.startFrame == immediate.finalFrame)
        }
    }
}
