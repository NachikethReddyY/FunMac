import CoreGraphics
import Foundation
import Vision

/// Text and codes found in one image. `codes` are the payloads of QR and
/// other barcodes, de-duplicated, in the order they were found.
public struct OCRResult: Sendable, Equatable {
    public var lines: [TextLine]
    public var codes: [String]

    public init(lines: [TextLine], codes: [String]) {
        self.lines = lines
        self.codes = codes
    }
}

/// On-device text and code recognition with Vision. Nothing leaves the Mac.
public enum TextRecognizer {
    /// The barcode types worth reading from a screen: QR codes and the common
    /// product, shipping and document codes.
    static let symbologies: [VNBarcodeSymbology] = [.qr, .aztec, .pdf417, .dataMatrix, .code128, .ean13]

    public static func lines(in image: CGImage) async throws -> [TextLine] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: textLines(from: request))
            }
            configure(request)
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Reads the text and the codes in one pass over the image. `perform` blocks,
    /// so this runs on the concurrency pool rather than the caller's actor.
    public static func recognize(in image: CGImage) async throws -> OCRResult {
        let textRequest = VNRecognizeTextRequest()
        configure(textRequest)
        let codeRequest = VNDetectBarcodesRequest()
        codeRequest.symbologies = symbologies
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([textRequest, codeRequest])

        let payloads = (codeRequest.results ?? []).compactMap(\.payloadStringValue)
        return OCRResult(lines: textLines(from: textRequest), codes: uniqueInOrder(payloads))
    }

    private static func configure(_ request: VNRecognizeTextRequest) {
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Vision's default is English only. Detecting the language reads the
        // other languages it supports as well.
        request.automaticallyDetectsLanguage = true
    }

    /// The completion handler hands over a `VNRequest`, so this takes the base type.
    private static func textLines(from request: VNRequest) -> [TextLine] {
        let observations = request.results as? [VNRecognizedTextObservation] ?? []
        return observations.compactMap { observation -> TextLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return TextLine(text: candidate.string, box: observation.boundingBox)
        }
    }

    private static func uniqueInOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
