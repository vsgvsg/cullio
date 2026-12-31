import CoreGraphics
import Foundation
import Vision

/// Measures one image using on-device Vision models.
public enum Analyzer {
    public static func analyze(_ image: CGImage) async throws -> ShotAnalysis {
        let handler = ImageRequestHandler(image)
        let print = try await handler.perform(GenerateImageFeaturePrintRequest())
        // The rest only refines the score, so a failure there should not drop the photo.
        let look = try? await handler.perform(CalculateImageAestheticsScoresRequest())
        let quality = (try? await handler.perform(DetectFaceCaptureQualityRequest())) ?? []
        let faces = quality.isEmpty ? [] : (try? await handler.perform(DetectFaceLandmarksRequest())) ?? []

        let size = CGSize(width: image.width, height: image.height)
        let eyes = faces.filter { $0.boundingBox.height * size.height >= 60 }
            .compactMap { $0.landmarks.map { eyeOpenness($0, imageSize: size) } }

        return ShotAnalysis(
            metrics: ShotMetrics(
                sharpness: sharpness(of: image),
                measuredLongEdge: max(image.width, image.height),
                aesthetics: look.map { min(1, max(0, (Double($0.overallScore) + 1) / 2)) },
                isUtility: look?.isUtility ?? false,
                faceQuality: mean(quality.compactMap { $0.captureQuality.map { Double($0.score) } }),
                // In a group photo one blink spoils the shot, so the worst face counts extra.
                eyesOpen: mean(eyes).map { ($0 + eyes.min()!) / 2 }
            ),
            featurePrint: print
        )
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private static func eyeOpenness(_ landmarks: FaceObservation.Landmarks2D, imageSize: CGSize) -> Double {
        let ratios = [landmarks.leftEye, landmarks.rightEye].map { eye in
            aspectRatio(eye.pointsInImageCoordinates(imageSize, origin: .lowerLeft))
        }
        // The eye outline is roughly 0.3 as tall as wide when open, and below 0.12 when closed.
        let ratio = (ratios[0] + ratios[1]) / 2
        return min(1, max(0, (ratio - 0.12) / 0.16))
    }

    /// Height over width of an eye outline, measured along the eye's own axis so head tilt doesn't matter.
    static func aspectRatio(_ points: [CGPoint]) -> Double {
        var width = 0.0
        var axis = CGVector(dx: 1, dy: 0)
        for a in points {
            for b in points {
                let length = hypot(b.x - a.x, b.y - a.y)
                if length > width {
                    width = length
                    axis = CGVector(dx: (b.x - a.x) / length, dy: (b.y - a.y) / length)
                }
            }
        }
        guard width > 0 else { return 0 }
        let offsets = points.map { $0.y * axis.dx - $0.x * axis.dy }
        return (offsets.max()! - offsets.min()!) / width
    }

    /// Edge strength (RMS Laplacian) averaged over the sharpest tenth of the frame, so a
    /// deliberately blurred background doesn't count against a sharp subject.
    static func sharpness(of image: CGImage) -> Double {
        let width = image.width, height = image.height
        guard width > 2, height > 2,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return 0 }
        let stride = context.bytesPerRow
        let pixels = data.bindMemory(to: UInt8.self, capacity: stride * height)

        let tile = 32
        var energies: [Double] = []
        for top in Swift.stride(from: 1, to: height - 1, by: tile) {
            for left in Swift.stride(from: 1, to: width - 1, by: tile) {
                var sum = 0, count = 0
                for y in top..<min(top + tile, height - 1) {
                    for x in left..<min(left + tile, width - 1) {
                        let i = y * stride + x
                        let laplacian = 4 * Int(pixels[i]) - Int(pixels[i - 1]) - Int(pixels[i + 1])
                            - Int(pixels[i - stride]) - Int(pixels[i + stride])
                        sum += laplacian * laplacian
                        count += 1
                    }
                }
                energies.append(Double(sum) / Double(count))
            }
        }
        let top = energies.sorted(by: >).prefix(max(1, energies.count / 10))
        return (top.reduce(0, +) / Double(top.count)).squareRoot()
    }
}
