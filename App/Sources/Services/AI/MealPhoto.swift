import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum MealPhoto {
    static let maxEdge = 1024
    static let quality = 0.7

    // ImageIO downsamples while decoding, including EXIF orientation. Encoding the thumbnail
    // alone also keeps the original photo's location and camera metadata out of the request.
    @concurrent static func jpeg(from data: Data) async throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw MealEstimateError.invalidPhoto }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxEdge, max(width, height))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw MealEstimateError.invalidPhoto
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw MealEstimateError.invalidPhoto
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MealEstimateError.invalidPhoto }
        return output as Data
    }
}
