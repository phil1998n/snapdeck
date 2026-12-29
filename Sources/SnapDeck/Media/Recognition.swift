import Vision

enum Recognition {
    struct Finding: Sendable {
        enum Kind: Sendable { case text, qr }
        let kind: Kind
        let value: String
        let confidence: Float
        let bounds: CGRect  // top-left origin, document pixels
    }

    static func scan(_ image: CGImage) async throws -> String {
        try await findings(image).map(\.value).joined(separator: "\n")
    }

    private static let worker = Worker()

    static func findings(_ image: CGImage) async throws -> [Finding] {
        try await worker.read(image)
    }

    // One bounded job at a time, away from the UI. No shell, browser or URL dispatch.
    private actor Worker {
        func read(_ image: CGImage) throws -> [Finding] {
            try ImageIOService.validateSize(width: image.width, height: image.height)
            try Task.checkCancellation()
            return try autoreleasepool {
                let text = VNRecognizeTextRequest()
                text.recognitionLevel = .accurate
                text.recognitionLanguages = tr("de-DE", "en-US") == "de-DE"
                    ? ["de-DE", "en-US"] : ["en-US", "de-DE"]
                text.usesLanguageCorrection = true
                let codes = VNDetectBarcodesRequest()
                codes.symbologies = [.qr]
                let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
                do {
                    try handler.perform([text, codes])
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
                          !best.string.isEmpty else { return nil }
                    return Finding(kind: .text, value: best.string, confidence: best.confidence,
                                   bounds: pixels(observation.boundingBox))
                }
                for code in codes.results ?? [] {
                    guard let payload = code.payloadStringValue else { continue }
                    results.append(Finding(kind: .qr, value: payload, confidence: code.confidence,
                                           bounds: pixels(code.boundingBox)))
                }
                return Recognition.ordered(results)
            }
        }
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
