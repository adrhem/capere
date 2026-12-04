import Vision

extension Item {
    /// The lines of text in an image (plan D10), recognized on the device by Vision, the engine behind Live Text, in the
    /// order it finds them: down one column, then the next. The language is detected. Empty for text items, and for
    /// images with no text.
    @concurrent public func recognizedLines() async throws -> [String] {
        guard !isText else { return [] }
        var request = RecognizeTextRequest()
        request.automaticallyDetectsLanguage = true
        return try await request.perform(on: url).compactMap { $0.topCandidates(1).first?.string }
    }
}
