import AppKit
import CoreGraphics
import Vision

/// How hard Vision should look (T41). `accurate` is the default: the extra
/// time is small for a selection and the difference on screen text is visible.
enum TextRecognitionQuality: String, CaseIterable, Identifiable, Sendable {
    case accurate
    case fast

    var id: String { rawValue }

    var label: String {
        switch self {
        case .accurate: return "Accurate"
        case .fast: return "Fast"
        }
    }

    var visionLevel: VNRequestTextRecognitionLevel {
        switch self {
        case .accurate: return .accurate
        case .fast: return .fast
        }
    }
}

/// What to ask Vision for. Languages stay empty for automatic detection, which
/// follows the text on screen instead of forcing the system language.
struct TextRecognitionOptions: Equatable, Sendable {
    var quality: TextRecognitionQuality = .accurate
    var usesLanguageCorrection = true
    var languages: [String] = []

    static let standard = TextRecognitionOptions()
}

/// The result of one recognition. Counts and the preview are derived here so
/// the controller and the HUD do not each re-parse the text.
struct TextRecognitionResult: Equatable, Sendable {
    let text: String
    let durationMilliseconds: Int
    let scaled: Bool

    var characterCount: Int { text.count }

    var lineCount: Int {
        text.split(separator: "\n", omittingEmptySubsequences: true).count
    }

    /// At most four non-empty lines, each cut short: the HUD preview, not a
    /// second copy of the whole result.
    var preview: String {
        text.split(separator: "\n", omittingEmptySubsequences: true)
            .prefix(4)
            .map { line -> String in
                let trimmed = String(line).trimmingCharacters(in: .whitespaces)
                return trimmed.count > 100 ? String(trimmed.prefix(100)) + "…" : trimmed
            }
            .joined(separator: "\n")
    }
}

enum TextRecognitionError: Error, Equatable, LocalizedError {
    case noText
    case visionFailed(String)
    case detectorUnavailable(String)
    /// The picture for a source could not be taken (T41).
    case captureFailed
    /// There was no window under the pointer, or none in front.
    case noWindow

    var errorDescription: String? {
        switch self {
        case .noText:
            return "No text found."
        case let .visionFailed(message):
            return "Text recognition failed: \(message)"
        case let .detectorUnavailable(message):
            return "Text detector could not start: \(message)"
        case .captureFailed:
            return "The picture could not be captured."
        case .noWindow:
            return "No window to read."
        }
    }
}

/// The one place that turns Vision observations into text (T41).
enum TextRecognitionLayout {
    struct Block: Equatable, Sendable {
        let text: String
        let box: CGRect
    }

    /// Groups blocks into greedy visual lines, then reads each line left to
    /// right. Two columns on the same baseline therefore form one visual line.
    /// Vision's boxes are normalized with the origin at the bottom left.
    static func joined(from blocks: [Block], sameLineTolerance: CGFloat = 0.5) -> String {
        let visible = blocks.enumerated().compactMap { index, block -> (Int, Block)? in
            guard block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                return nil
            }
            return (index, block)
        }
        guard visible.isEmpty == false else { return "" }

        let sorted = visible.sorted { lhs, rhs in
            if lhs.1.box.maxY != rhs.1.box.maxY { return lhs.1.box.maxY > rhs.1.box.maxY }
            if lhs.1.box.minX != rhs.1.box.minX { return lhs.1.box.minX < rhs.1.box.minX }
            if lhs.1.text != rhs.1.text { return lhs.1.text < rhs.1.text }
            return lhs.0 < rhs.0
        }

        struct Row {
            var blocks: [(Int, Block)]
            var medianHeight: CGFloat
            var medianCenterY: CGFloat
        }
        func median(_ values: [CGFloat]) -> CGFloat {
            let values = values.sorted()
            guard values.isEmpty == false else { return 0 }
            let middle = values.count / 2
            return values.count.isMultiple(of: 2)
                ? (values[middle - 1] + values[middle]) / 2
                : values[middle]
        }

        var rows: [Row] = []
        for item in sorted {
            let box = item.1.box
            if let lastIndex = rows.indices.last,
               abs(box.midY - rows[lastIndex].medianCenterY)
                <= rows[lastIndex].medianHeight * sameLineTolerance {
                rows[lastIndex].blocks.append(item)
                rows[lastIndex].medianHeight = median(rows[lastIndex].blocks.map { $0.1.box.height })
                rows[lastIndex].medianCenterY = median(rows[lastIndex].blocks.map { $0.1.box.midY })
            } else {
                rows.append(Row(blocks: [item], medianHeight: box.height,
                                medianCenterY: box.midY))
            }
        }

        var output: [String] = []
        for (index, row) in rows.enumerated() {
            let line = row.blocks.sorted { lhs, rhs in
                if lhs.1.box.minX != rhs.1.box.minX { return lhs.1.box.minX < rhs.1.box.minX }
                if lhs.1.text != rhs.1.text { return lhs.1.text < rhs.1.text }
                return lhs.0 < rhs.0
            }.map { $0.1.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .joined(separator: " ")
            if index > 0 {
                let previous = rows[index - 1]
                let gap = previous.medianCenterY - previous.medianHeight / 2
                    - row.medianCenterY - row.medianHeight / 2
                let typicalHeight = median([previous.medianHeight, row.medianHeight])
                if gap > typicalHeight * 1.5 { output.append("") }
            }
            output.append(line)
        }
        return output.joined(separator: "\n")
    }

    static let minimumConfidence: Float = 0.3

    static func confidenceFiltered<T>(_ candidates: [(candidate: T, confidence: Float)],
                                      minimumConfidence: Float = minimumConfidence) -> [T] {
        guard candidates.count > 1 else { return candidates.map(\.candidate) }
        return candidates.filter { $0.confidence >= minimumConfidence }.map(\.candidate)
    }
}

/// Keeps Vision input bounded while enlarging small captures for more legible text.
enum TextRecognitionImage {
    struct Prepared: Sendable {
        let image: CGImage
        let scaled: Bool
    }

    static let maximumDimension = 4096
    static let minimumLongSide = 800
    static let maximumUpscale = 3.0

    static func targetSize(for size: CGSize, maxDimension: Int = maximumDimension) -> CGSize {
        let width = max(1, size.width)
        let height = max(1, size.height)
        let longest = max(width, height)
        if longest <= CGFloat(maxDimension), longest >= CGFloat(minimumLongSide) {
            return CGSize(width: width.rounded(), height: height.rounded())
        }
        let factor = longest > CGFloat(maxDimension)
            ? CGFloat(maxDimension) / longest
            : min(CGFloat(minimumLongSide) / longest, maximumUpscale,
                  CGFloat(maxDimension) / longest)
        return CGSize(width: max(1, (width * factor).rounded()),
                      height: max(1, (height * factor).rounded()))
    }

    static func prepared(_ image: CGImage,
                         maxDimension: Int = maximumDimension) -> Prepared {
        let size = targetSize(for: CGSize(width: image.width, height: image.height),
                              maxDimension: maxDimension)
        guard Int(size.width) != image.width || Int(size.height) != image.height else {
            return Prepared(image: image, scaled: false)
        }
        guard let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return Prepared(image: image, scaled: false)
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: size))
        guard let scaled = context.makeImage() else {
            return Prepared(image: image, scaled: false)
        }
        return Prepared(image: scaled, scaled: true)
    }
}

protocol TextRecognizing: Sendable {
    func recognize(_ image: CGImage,
                   options: TextRecognitionOptions) async throws -> TextRecognitionResult
}

/// Lets a task cancellation reach a request that is running inside Vision.
/// `VNRequest.cancel()` exists to be called from another thread while
/// `perform` blocks; this box only ever calls that one method.
private struct CancellableVisionRequest: @unchecked Sendable {
    let request: VNRequest

    init(_ request: VNRequest) { self.request = request }

    func cancel() { request.cancel() }
}

/// Vision behind an actor: one recognition at a time, off the main thread.
/// A newer request cancels the one inside Vision; the caller also carries a
/// generation and discards any answer that still arrives late.
actor TextRecognizer: TextRecognizing {
    func recognize(_ image: CGImage,
                   options: TextRecognitionOptions) async throws -> TextRecognitionResult {
        try Task.checkCancellation()
        let prepared = TextRecognitionImage.prepared(image)
        do {
            return try await run(prepared, options: options)
        } catch let error as TextRecognitionError {
            // "No text" is an answer, not a failure: a retry would only wait.
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Retry once for transient Vision failures before reporting an unavailable detector.
            logFailure(error, attempt: 1)
            try await Task.sleep(nanoseconds: 300_000_000)
            try Task.checkCancellation()
            do {
                return try await run(prepared, options: options)
            } catch let error as TextRecognitionError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logFailure(error, attempt: 2)
                throw TextRecognitionError.detectorUnavailable(error.localizedDescription)
            }
        }
    }

    private func run(_ prepared: TextRecognitionImage.Prepared,
                     options: TextRecognitionOptions) async throws -> TextRecognitionResult {
        try Task.checkCancellation()
        let started = ContinuousClock.now
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = options.quality.visionLevel
        request.usesLanguageCorrection = options.usesLanguageCorrection
        if options.languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = options.languages
        }

        // Instruments sees the request itself, not just the total: the encode,
        // the Vision run and the join are three different waits (R11).
        let interval = MakiSignpost.ocr.beginInterval(MakiSignpost.recognition)
        do {
            let handler = VNImageRequestHandler(cgImage: prepared.image, options: [:])
            let cancellable = CancellableVisionRequest(request)
            try await withTaskCancellationHandler {
                try handler.perform([request])
            } onCancel: {
                cancellable.cancel()
            }
            MakiSignpost.ocr.endInterval(MakiSignpost.recognition, interval)
        } catch {
            MakiSignpost.ocr.endInterval(MakiSignpost.recognition, interval)
            // A superseded request is cancelled inside Vision; that is not a
            // failure, and the raw error lets the caller retry once.
            try Task.checkCancellation()
            throw error
        }
        try Task.checkCancellation()

        let candidates = (request.results ?? []).compactMap { observation -> (TextRecognitionLayout.Block, Float)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (TextRecognitionLayout.Block(text: candidate.string,
                                                box: observation.boundingBox), candidate.confidence)
        }
        let blocks = TextRecognitionLayout.confidenceFiltered(candidates.map {
            (candidate: $0.0, confidence: $0.1)
        })
        let text = TextRecognitionLayout.joined(from: blocks)
        guard text.isEmpty == false else { throw TextRecognitionError.noText }

        let elapsed = ContinuousClock.now - started
        let milliseconds = max(0, Int(elapsed.components.seconds) * 1000
            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000))
        let lineCount = text.split(separator: "\n", omittingEmptySubsequences: true).count
        // Counts and timings only: the recognized text never reaches a log.
        MakiLog.ocr.notice("ocr chars=\(text.count, privacy: .public) lines=\(lineCount, privacy: .public) ms=\(milliseconds, privacy: .public) scaled=\(prepared.scaled, privacy: .public)")
        return TextRecognitionResult(text: text,
                                     durationMilliseconds: milliseconds,
                                     scaled: prepared.scaled)
    }

    /// Domain, code and attempt only: the message may name a file or a language,
    /// never the text being read.
    private nonisolated func logFailure(_ error: Error, attempt: Int) {
        let error = error as NSError
        MakiLog.ocr.error("ocr failed attempt=\(attempt, privacy: .public) domain=\(error.domain, privacy: .public) code=\(error.code, privacy: .public)")
    }
}
