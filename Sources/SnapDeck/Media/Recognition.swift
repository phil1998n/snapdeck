import Accelerate
import Vision

enum Recognition {
    struct Finding: Sendable {
        enum Kind: Sendable { case text, qr }
        let kind: Kind
        let value: String
        let confidence: Float
        let bounds: CGRect  // top-left origin, document pixels
    }

    enum Pass: Equatable, Sendable {
        case original, contrast, section(Int, Int)
    }
    typealias Progress = @Sendable (Pass) -> Void

    static func scan(_ image: CGImage, progress: @escaping Progress = { _ in }) async throws -> String {
        try await findings(image, progress: progress).map(\.value).joined(separator: "\n")
    }

    // Vision may serialize two separate handlers internally. Interrupt an
    // in-flight library page for an explicit scan and retry that page only
    // while the query that requested it remains live.
    private static let scheduler = Scheduler()

    static func search(_ image: CGImage) async throws -> String {
        try await scheduler.search(image).map(\.value).joined(separator: "\n")
    }

    static func findings(_ image: CGImage, progress: @escaping Progress = { _ in }) async throws -> [Finding] {
        try await scheduler.foreground(image, progress: progress)
    }

    private actor Scheduler {
        private let worker = Worker()
        private var manual = 0
        private var background: Task<[Finding], Error>?

        func foreground(_ image: CGImage, progress: @escaping Progress) async throws -> [Finding] {
            try Task.checkCancellation()
            manual += 1
            defer { manual -= 1 }
            background?.cancel()
            return try await worker.read(image, progress: progress)
        }

        func search(_ image: CGImage) async throws -> [Finding] {
            while true {
                try Task.checkCancellation()
                if manual > 0 || background != nil {
                    try await Task.sleep(for: .milliseconds(50))
                    continue
                }
                let job = Task(priority: .utility) { [worker] in
                    try await worker.read(image, progress: { _ in })
                }
                background = job
                defer { background = nil }
                do {
                    let result = try await withTaskCancellationHandler {
                        try await job.value
                    } onCancel: { job.cancel() }
                    try Task.checkCancellation()
                    return result
                } catch is CancellationError {
                    try Task.checkCancellation()
                    if !job.isCancelled { throw CancellationError() }
                }
            }
        }
    }

    private actor Worker {
        func read(_ image: CGImage, progress: Progress) async throws -> [Finding] {
            try ImageIOService.validateSize(width: image.width, height: image.height)
            try Task.checkCancellation()
            let languages = tr("de-DE", "en-US") == "de-DE" ? ["de-DE","en-US"] : ["en-US","de-DE"]
            var results = try await perform(image, languages: languages, includeQR: true)
            let missingText = !results.contains(where: { $0.kind == .text })
            let regions = Recognition.sections(width: image.width, height: image.height)
            if missingText || regions.count == 1 {
                // Vision can miss small lettering when it sees a long page as
                // one image. Retry at native resolution on the rendered pixels
                // only. Never look through a mask or use the underlying source.
                for (i, region) in regions.enumerated() {
                    try Task.checkCancellation()
                    guard let part = image.cropping(to: region) else { throw MediaIssue.recognition }
                    let input: CGImage
                    if regions.count == 1 {
                        guard let adjusted = Recognition.contrast(part, limit: missingText ? 128 : 16) else { break }
                        progress(.contrast)
                        input = adjusted
                    } else {
                        progress(.section(i+1, regions.count))
                        input = part
                    }
                    let more: [Finding]
                    do {
                        more = try await perform(input, languages: languages, includeQR: false)
                    } catch {
                        try Task.checkCancellation()
                        // A failed supplementary scan must not erase a valid QR code or text.
                        guard !results.isEmpty else { throw error }
                        break
                    }
                    for hit in more {
                        let box = hit.bounds.offsetBy(dx: region.minX, dy: region.minY)
                        let duplicate = results.contains {
                            $0.kind == .text && (regions.count == 1 || $0.value == hit.value) &&
                            $0.bounds.intersection(box).height > box.height * 0.5 &&
                            $0.bounds.intersection(box).width > box.width * 0.5
                        }
                        if !duplicate {
                            results.append(Finding(kind: .text, value: hit.value, confidence: hit.confidence, bounds: box))
                        }
                    }
                }
            }
            try Task.checkCancellation()
            return Recognition.ordered(results)
        }

        private func perform(_ image: CGImage, languages: [String], includeQR: Bool) async throws -> [Finding] {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.recognitionLanguages = languages
            text.usesLanguageCorrection = true
            let codes = VNDetectBarcodesRequest()
            codes.symbologies = [.qr]
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try autoreleasepool {
                    let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
                    do {
                        try handler.perform(includeQR ? [text, codes] : [text])
                    } catch {
                        try Task.checkCancellation()
                        throw MediaIssue.recognition
                    }
                    try Task.checkCancellation()
                    func pixels(_ rect: CGRect) -> CGRect {
                        Recognition.pixels(rect, width: image.width, height: image.height)
                    }
                    var results = (text.results ?? []).compactMap { observation -> Finding? in
                        guard let best = observation.topCandidates(1).first,
                              !best.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                        return Finding(kind: .text, value: best.string, confidence: best.confidence,
                                       bounds: pixels(observation.boundingBox))
                    }
                    if includeQR {
                        for code in codes.results ?? [] {
                            guard let payload = code.payloadStringValue, !payload.isEmpty else { continue }
                            results.append(Finding(kind: .qr, value: payload, confidence: code.confidence,
                                                   bounds: pixels(code.boundingBox)))
                        }
                    }
                    return results
                }
            } onCancel: {
                text.cancel()
                codes.cancel()
            }
        }
    }

    static func sections(width: Int, height: Int) -> [CGRect] {
        func slices(_ length: Int) -> [Range<Int>] {
            let count = (length + 2047) / 2048
            return (0..<count).map { index in
                max(0, length * index / count - 96)..<min(length, length * (index+1) / count + 96)
            }
        }
        return slices(height).flatMap { y in
            slices(width).map { x in CGRect(x: x.lowerBound, y: y.lowerBound, width: x.count, height: y.count) }
        }
    }

    // Also recover missing lines on nearly uniform small images. A uniform
    // image has no recoverable detail and needs no second Vision request.
    private static func contrast(_ image: CGImage, limit: Int) -> CGImage? {
        let w = image.width, h = image.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = c.data else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(rect)
        c.draw(image, in: rect)
        var buffer = vImage_Buffer(data: data, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
        var histogram = [vImagePixelCount](repeating: 0, count: 256)
        guard vImageHistogramCalculation_Planar8(&buffer, &histogram, 0) == kvImageNoError,
              let low = histogram.firstIndex(where: { $0 > 0 }),
              let high = histogram.lastIndex(where: { $0 > 0 }), high > low, high-low < limit else { return nil }
        var result = buffer
        guard vImageContrastStretch_Planar8(&buffer, &result, 0) == kvImageNoError else { return nil }
        return c.makeImage()
    }

    static func pixels(_ vision: CGRect, width: Int, height: Int) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        return CGRect(x: vision.minX * w, y: (1 - vision.maxY) * h,
                      width: vision.width * w, height: vision.height * h)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
    }

    static func ordered(_ results: [Finding]) -> [Finding] {
        // Group slightly misaligned text boxes into horizontal lines, then sort by x.
        // Compare each box to one fixed anchor, keeping the ordering transitive.
        let sorted = results.sorted { $0.bounds.midY < $1.bounds.midY }
        var rows: [[Finding]] = []
        for box in sorted {
            if let anchor = rows.last?.first?.bounds,
               abs(anchor.midY - box.bounds.midY) <= min(anchor.height, box.bounds.height) * 0.45 {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
            }
        }
        return rows.flatMap { $0.sorted { $0.bounds.minX < $1.bounds.minX } }
    }
}
