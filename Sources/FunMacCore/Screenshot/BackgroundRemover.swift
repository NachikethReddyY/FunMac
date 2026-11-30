import CoreGraphics
import CoreImage
import Vision

/// Lifts the main subject out of a screenshot, with its background made
/// transparent. Runs on this Mac with Apple's Vision framework; nothing is sent anywhere.
public enum BackgroundRemover {
    /// The subject of `image` on a transparent background, or nil when Vision finds no subject.
    public static func cutOut(_ image: CGImage) throws -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first as? VNInstanceMaskObservation,
              !observation.allInstances.isEmpty else { return nil }
        let buffer = try observation.generateMaskedImage(
            ofInstances: observation.allInstances,
            from: handler,
            croppedToInstancesExtent: false
        )
        let ciImage = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(ciImage, from: ciImage.extent)
    }
}
