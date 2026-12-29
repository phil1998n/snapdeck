import SwiftUI
import CoreText
import Foundation
import Testing
@testable import SnapDeck

@MainActor struct OCRWorkflowTests {
    func page(_ width: Int, _ height: Int, gray: CGFloat = 0, fontSize: CGFloat = 44, lines: Int = 2) throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0,y: 0,width: width,height: height))
        let font = CTFontCreateWithName("HelveticaNeue" as CFString,fontSize,nil)
        for i in 0..<lines {
            let line = NSAttributedString(string: i.isMultiple(of: 2) ? "München im Frühling" : "Summer Garden", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)
            ])
            c.textPosition = CGPoint(x: 38, y: CGFloat(height - 16) - CGFloat(i+1) * (fontSize+14))
            CTLineDraw(CTLineCreateWithAttributedString(line), c)
        }
        return try #require(c.makeImage())
    }

    let samples: [(String,Int,Int,CGFloat,CGFloat,Int)] = [
        ("start",1000,320,0,44,2), ("warm",1000,320,0,44,2), ("blank",1000,320,0,44,0),
        ("faint",1000,320,0.93,44,2), ("partial",1000,320,0.98,44,2), ("ghost",1000,320,0.995,44,2), ("large",4096,3072,0,44,2),
        ("small",3840,2160,0,17,2), ("scroll",1000,10000,0,24,2), ("dense",1800,2600,0,30,54)
    ]
    func fullPage() throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: 2560,height: 2160,bitsPerComponent: 8,
            bytesPerRow: 2560*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(gray: 1,alpha: 1)
        c.fill(CGRect(x:0,y:0,width:2560,height:2160))
        let font = CTFontCreateWithName("HelveticaNeue" as CFString,22,nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string:"Summer Garden in München 2026",attributes:[
            NSAttributedString.Key(kCTFontAttributeName as String):font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0,alpha:1)]))
        for row in 0..<70 {
            for column in 0..<6 {
                c.textPosition = CGPoint(x: 12+column*420, y: 30+row*30)
                CTLineDraw(line,c)
            }
        }
        return try #require(c.makeImage())
    }

    func coordinator() -> Coordinator {
        let app = Coordinator()
        app.presentReadout = { title, state in
            #expect(!title.isEmpty && state.pending)
        }
        return app
    }

    @Test func entryPoints() async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        func apply(_ value: [String:Any]) {
            defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            defaults.setVolatileDomain(value,forName: UserDefaults.argumentDomain)
        }
        defer { apply(saved) }
        for language in ["de","en"] {
            var options = saved
            options["language"] = language
            options["autoEdit"] = false
            apply(options)
            for (tag,w,h,g,f,l) in samples {
                let app = coordinator()
                let frame = try page(w,h,gray:g,fontSize:f,lines:l)
                let shot = try app.store.insert(CaptureResult(image: frame,mode: .text))
                let start = ContinuousClock.now
                if language == "de" { app.presentAccepted(shot,open: false) }
                else { app.recognize(shot) }
                let state = try #require(app.readout)
                await app.recognition?.value
                print("OCR12",language,tag,start.duration(to:.now),state.message.count)
                #expect(!state.pending)
                if tag == "blank" {
                    #expect(state.phase == .empty)
                    #expect(state.message == (language == "de" ? "Kein Text oder QR-Code erkannt" : "No text or QR code found"))
                    let view = ReadoutView(state:state).frame(width:520,height:360)
                    let image = try #require(ImageRenderer(content:view).cgImage)
                    #expect(image.width == 520 && image.height == 360)
                } else {
                    guard case .found(let value) = state.phase else { Issue.record("Missing \(language) \(tag)"); continue }
                    #expect(value.contains("München im Frühling"))
                    #expect(value.contains("Summer Garden"))
                    #expect(state.canCopy())
                    if tag == "partial" { #expect(value.split(separator:"\n").count == 2) }
                    if tag == "dense" { #expect(value.split(separator:"\n").count == l) }
                }
                app.stopReading()
                #expect(!state.canCopy())
            }
        }
    }

    @Test func imagesForLocalVerification() async throws {
        let root = URL(filePath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build")
        for (name,width,height,gray,font,lines) in samples where ["start","blank","ghost","scroll","large"].contains(name) {
            let frame = try page(width,height,gray:gray,fontSize:font,lines:lines)
            let file = root.appendingPathComponent("OCR-\(name).png")
            try ImageIOService.png(frame).write(to:file,options:.atomic)
            let app = coordinator()
            let shot = try app.store.insert(CaptureResult(image:ImageIOService.read(file),mode:.region))
            app.recognize(shot)
            await app.recognition?.value
            let expected: Readout.Phase = lines == 0 ? .empty : .found("München im Frühling\nSummer Garden")
            #expect(app.readout?.phase == expected)
        }
        try ImageIOService.png(fullPage()).write(to:root.appendingPathComponent("OCR-full.png"),options:.atomic)
    }

    @Test func overlap() async throws {
        let app = coordinator()
        let heavy = try app.store.insert(CaptureResult(image: fullPage(),mode: .text))
        let light = try app.store.insert(CaptureResult(image: page(1000,320),mode:.text))
        let start = ContinuousClock.now
        app.recognize(heavy)
        try await Task.sleep(for:.milliseconds(75))
        let old = try #require(app.readout)
        let swap = ContinuousClock.now
        app.recognize(light)
        await app.recognition?.value
        print("OVERLAP",swap.duration(to:.now),app.readout?.message.count ?? 0)
        old.cancel()
        old.retry()
        #expect(!old.canCopy())
        #expect(app.readout?.message == "München im Frühling\nSummer Garden")
        let again = ContinuousClock.now
        app.recognize(heavy)
        await app.recognition?.value
        print("FULLPAGE",again.duration(to:.now),app.readout?.message.count ?? 0, "total",start.duration(to:.now))
        #expect(app.readout?.message.contains("Summer Garden") == true)
    }

    @Test func cancelTimeoutRetryAndLateCompletion() async throws {
        let app = coordinator()
        let shot = try app.store.insert(CaptureResult(image: page(1000,320),mode:.text))
        app.scanText = { _, progress in
            progress(.section(1,2))
            // A backend may return a value even after it was cancelled.
            try? await Task.sleep(for:.seconds(5))
            return "obsolete"
        }
        app.recognize(shot)
        let first = try #require(app.readout)
        let task = try #require(app.recognition)
        try await Task.sleep(for:.milliseconds(25))
        let start = ContinuousClock.now
        first.cancel()
        #expect(app.readout == nil && task.isCancelled)
        await task.value
        print("OCR12 cancel",start.duration(to:.now))
        #expect(!first.canCopy() && first.message != "obsolete")

        app.recognitionLimit = .milliseconds(50)
        let before = ContinuousClock.now
        app.recognize(shot)
        let slow = try #require(app.readout)
        await app.recognition?.value
        print("OCR12 deadline",before.duration(to:.now))
        #expect(slow.phase == .timedOut && app.recognition == nil)
        app.recognitionLimit = .seconds(60)
        app.scanText = { _,_ in throw MediaIssue.recognition }
        slow.retry()
        let failure = try #require(app.readout)
        await app.recognition?.value
        #expect(failure.phase == .failed(MediaIssue.recognition.localizedDescription))
        app.scanText = { _,_ in "  \n " }
        failure.retry()
        let empty = try #require(app.readout)
        await app.recognition?.value
        #expect(empty.phase == .empty)
        app.scanText = Recognition.scan
        empty.retry()
        await app.recognition?.value
        #expect(app.readout?.phase == .found("München im Frühling\nSummer Garden"))
    }

    @Test func changedOrRemovedDuringScan() async throws {
        for remove in [false,true] {
            let app = coordinator()
            let shot = try app.store.insert(CaptureResult(image: page(1000,320),mode:.text))
            app.scanText = { _,_ in
                try await Task.sleep(for:.milliseconds(80))
                return "outdated"
            }
            app.recognize(shot)
            let state = try #require(app.readout)
            try await Task.sleep(for:.milliseconds(20))
            if remove { app.store.clearAll() }
            else { shot.doc.redact(CGRect(x:0,y:0,width:900,height:260)) }
            await app.recognition?.value
            #expect(state.phase == .changed && !state.canCopy())
        }
    }

    @Test func redactionAndSectionBoundaries() async throws {
        let app = coordinator()
        let shot = try app.store.insert(CaptureResult(image: page(1000,10000,fontSize:24),mode:.scroll))
        shot.doc.redact(CGRect(x: 0,y: 0,width:900,height:62))
        app.recognize(shot)
        await app.recognition?.value
        #expect(app.readout?.phase == .found("Summer Garden"))
        let old = try #require(app.readout)
        shot.doc.redact(CGRect(x:0,y:62,width:900,height:90))
        #expect(!old.canCopy())
        app.recognize(shot)
        await app.recognition?.value
        #expect(app.readout?.phase == .empty)
        let regions = Recognition.sections(width:1000,height:10000)
        #expect(regions.count == 5 && regions.last?.maxY == 10000)
        #expect(zip(regions,regions.dropFirst()).allSatisfy { $0.intersection($1).height == 192 })
    }

    @Test func libraryDoesNotBlockManualRecognition() async throws {
        let app = coordinator()
        let big = try fullPage()
        let shot = try app.store.insert(CaptureResult(image: page(1000,320),mode:.region))
        let background = Task { try await Recognition.search(big) }
        try await Task.sleep(for:.milliseconds(70))
        let start = ContinuousClock.now
        app.recognize(shot)
        await app.recognition?.value
        print("OCR12 duringLibrary",start.duration(to:.now))
        #expect(app.readout?.phase == .found("München im Frühling\nSummer Garden"))
        let full = try await background.value
        #expect(full.contains("Summer Garden"))
        #expect(full.components(separatedBy: "Summer Garden").count == 421)
        let cancelled = Task { try await Recognition.search(big) }
        try await Task.sleep(for:.milliseconds(45))
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            Issue.record("Cancelled search delivered a result")
        } catch is CancellationError {}
    }
}
