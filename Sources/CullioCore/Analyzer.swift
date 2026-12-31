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

        var eyes: [Double] = []
        for face in quality {
            let box = face.boundingBox.toImageCoordinates(CGSize(width: image.width, height: image.height), origin: .upperLeft)
            if box.height >= 60, let openness = await eyeOpenness(of: box, in: image) { eyes.append(openness) }
        }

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

    /// Measures a face on a crop of its own. In the whole image, Vision doesn't look for the eyes of a face lower than
    /// about 8% of it, and returns an outline with all points in one spot instead.
    private static func eyeOpenness(of face: CGRect, in image: CGImage) async -> Double? {
        let side = 2 * max(face.width, face.height)
        let area = CGRect(x: face.midX - side / 2, y: face.midY - side / 2, width: side, height: side).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let crop = image.cropping(to: area),
              let faces = try? await ImageRequestHandler(crop).perform(DetectFaceLandmarksRequest()) else { return nil }
        // Someone else may be in the crop too.
        let center = CGPoint(x: face.midX - area.minX, y: face.midY - area.minY)
        guard let landmarks = faces.first(where: {
            $0.boundingBox.toImageCoordinates(area.size, origin: .upperLeft).contains(center)
        })?.landmarks,
              let left = aspectRatio(landmarks.leftEye.pointsInImageCoordinates(area.size, origin: .upperLeft)),
              let right = aspectRatio(landmarks.rightEye.pointsInImageCoordinates(area.size, origin: .upperLeft))
        else { return nil }
        // In real snapshots the outline is mostly 0.14 to 0.23 as tall as wide when open, and around 0.10 when closed.
        return min(1, max(0, ((left + right) / 2 - 0.07) / 0.10))
    }

    /// Height over width of an eye outline, measured along the eye's own axis so head tilt doesn't matter.
    /// Nil when all points are in one spot, which means that Vision didn't find the eye.
    static func aspectRatio(_ points: [CGPoint]) -> Double? {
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
        guard width > 0 else { return nil }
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
