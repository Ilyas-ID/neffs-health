import PhotosUI
import SwiftUI
import UIKit

struct MealCamera: UIViewControllerRepresentable {
    let complete: (Result<Data, MealEstimateError>?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let complete: (Result<Data, MealEstimateError>?) -> Void

        init(complete: @escaping (Result<Data, MealEstimateError>?) -> Void) { self.complete = complete }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage, min(image.size.width, image.size.height) > 0 else {
                complete(.failure(.invalidPhoto))
                return
            }
            // Drawing honours the camera's orientation and drops EXIF and location metadata.
            let scale = min(image.scale, CGFloat(MealPhoto.maxEdge) / max(image.size.width, image.size.height))
            let size = CGSize(width: max(1, (image.size.width * scale).rounded()),
                              height: max(1, (image.size.height * scale).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            complete(.success(renderer.jpegData(withCompressionQuality: MealPhoto.quality) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }))
        }
    }
}

struct CapturePhotoPreview: View {
    let photo: Data

    var body: some View {
        MealImage(photo: photo)
            .aspectRatio(4.0 / 5.0, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .accessibilityHidden(false)
            .accessibilityLabel("Meal photo")
    }
}

struct EstimateStatus: View {
    var refining: Bool
    var hasPhoto: Bool
    @State private var step = 0

    var body: some View {
        let lines = [refining ? "Reading your correction" : (hasPhoto ? "Looking at your plate" : "Reading your description"),
                     "Working out portions", "Estimating the nutrition"]
        Label(lines[step], systemImage: "fork.knife")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.inkSecondary)
            .accessibilityAddTraits(.updatesFrequently)
            .task {
                for index in 1..<lines.count {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    step = index
                }
            }
    }
}

struct EstimateShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false
    var active: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if active && !reduceMotion {
                GeometryReader { proxy in
                    LinearGradient(colors: [.surface.opacity(0), .surface.opacity(0.36), .surface.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: proxy.size.width * 0.7)
                        .offset(x: moving ? proxy.size.width : -proxy.size.width * 0.7)
                        .onAppear {
                            moving = false
                            withAnimation(.linear(duration: 2.6).repeatForever(autoreverses: false)) {
                                moving = true
                            }
                        }
                }
                .clipShape(.rect(cornerRadius: Radius.tile))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
