import AppKit

#if !arch(arm64)
#error("SnapDeck requires Apple Silicon.")
#endif

func tr(_ de: String, _ en: String) -> String {
    let choice = UserDefaults.standard.string(forKey: "language") ?? "system"
    return (choice == "system" ? Locale.preferredLanguages.first?.hasPrefix("de") == true : choice == "de") ? de : en
}

enum CaptureMode: String, CaseIterable {
    case region, window, display, scroll, text, measure, color
}

struct CaptureResult {
    let image: CGImage
    let mode: CaptureMode
    let capturedAt: ContinuousClock.Instant
    let date: Date
    let containsRedactions: Bool

    init(image: CGImage, mode: CaptureMode, capturedAt: ContinuousClock.Instant = .now, date: Date = Date(), containsRedactions: Bool = false) {
        self.image = image
        self.mode = mode
        self.capturedAt = capturedAt
        self.date = date
        self.containsRedactions = containsRedactions
    }
}
