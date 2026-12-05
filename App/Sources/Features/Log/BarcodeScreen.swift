import AVFoundation
import SwiftData
import SwiftUI
import VisionKit

enum BarcodeResult {
    case food(Food)
    /// A product with missing nutrition, or one nobody has recorded: the food editor opens pre-filled.
    case draft(FoodDraft)
}

/// Scan a barcode with the camera, or type it when the camera is not available (simulator, no
/// permission, unsupported device). The code is looked up on this phone first, then on Open Food Facts.
struct BarcodeScreen: View {
    @Environment(\.modelContext) private var context

    var onResult: (BarcodeResult) -> Void

    private enum Phase: Equatable {
        case checking, scanning, typing, looking(String), failed(code: String, message: String, canCreate: Bool)
    }

    @State private var phase: Phase = .checking
    @State private var typedCode = ""
    @State private var typedProblem: BarcodeNumber.Problem?
    @FocusState private var typingFocused: Bool

    var body: some View {
        Group {
            switch phase {
            case .checking:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .scanning:
                scanner
            case .typing:
                typing
            case .looking(let code):
                looking(code)
            case .failed(let code, let message, let canCreate):
                failed(code: code, message: message, canCreate: canCreate)
            }
        }
        .screenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await prepareScanner() }
    }

    private var title: String {
        switch phase {
        case .typing: "Enter barcode"
        // "Scan barcode" stays during the check, so a device with a camera does not flash "Enter barcode".
        case .looking, .failed: scannerUnavailable ? "Enter barcode" : "Scan barcode"
        case .checking, .scanning: "Scan barcode"
        }
    }

    // MARK: Scanner

    private var scanner: some View {
        VStack(spacing: Space.m) {
            BarcodeScannerView { code in lookUp(code) }
                .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.hairline, lineWidth: 1) }
                .accessibilityLabel("Camera view. Point it at a barcode.")
            Text("Point the camera at the barcode on the pack.")
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
            Button("Type the number instead") { phase = .typing }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(Space.screen)
    }

    private var typing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(scannerUnavailable
                     ? "Camera scanning is not available here. Type the 8, 12 or 13 digit number printed under the barcode."
                     : "Type the 8, 12 or 13 digit number printed under the barcode.")
                    .font(.body)
                    .foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Barcode number", text: $typedCode)
                    .keyboardType(.numberPad)
                    .font(.metric)
                    .focused($typingFocused)
                    .padding(Space.m)
                    .frame(minHeight: 56)
                    .background(.surface, in: .rect(cornerRadius: Radius.tile, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(.hairline, lineWidth: 1) }
                    .onChange(of: typedCode) { _, new in
                        let digits = new.filter(\.isNumber)
                        if digits != new { typedCode = digits }
                        typedProblem = nil
                    }
                if let typedProblem {
                    Label(typedProblem == .checkDigit
                          ? "That number does not add up. Check the digits against the pack."
                          : "Barcodes have 8, 12 or 13 digits.",
                          systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                }
                // Checked on tap rather than per keystroke: every valid length is a prefix of a longer one.
                Button("Look up") {
                    let digits = typedCode.filter(\.isNumber)
                    if let problem = BarcodeNumber.problem(digits) {
                        withAnimation(.snappy) { typedProblem = problem }
                    } else {
                        lookUp(digits)
                    }
                }
                .buttonStyle(.primary)
                .disabled(typedCode.filter(\.isNumber).count < 8)
                if scannerCanRetry {
                    Button("Use the camera") { Task { await prepareScanner() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .screenPadding()
            .padding(.top, Space.s)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .onAppear { typingFocused = true }
    }

    private func looking(_ code: String) -> some View {
        VStack(spacing: Space.m) {
            ProgressView()
            Text("Looking up \(code)\u{2026}")
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failed(code: String, message: String, canCreate: Bool) -> some View {
        VStack(spacing: Space.l) {
            ContentUnavailableView {
                Label(canCreate ? "No product for \(code)" : "Could not look it up", systemImage: "barcode.viewfinder")
            } description: {
                Text(message)
            }
            VStack(spacing: Space.xs) {
                if canCreate {
                    Button("Add it as a new food") { onResult(.draft(FoodDraft(name: "", barcode: code))) }
                        .buttonStyle(.primary)
                } else {
                    Button("Try again") { lookUp(code) }
                        .buttonStyle(.primary)
                }
                Button(scannerUnavailable ? "Change the number" : "Scan another") { Task { await prepareScanner(forcingTyping: scannerUnavailable) } }
                    .buttonStyle(.secondary)
            }
            .padding(.horizontal, Space.screen)
        }
    }

    // MARK: Camera availability

    @State private var scannerUnavailable = true

    private var scannerCanRetry: Bool { DataScannerViewController.isSupported && AVCaptureDevice.authorizationStatus(for: .video) != .denied }

    /// Asks for camera permission when it has not been asked yet: the scanner reports itself as
    /// unavailable until it is granted.
    private func prepareScanner(forcingTyping: Bool = false) async {
        guard DataScannerViewController.isSupported, !forcingTyping else {
            scannerUnavailable = true
            phase = .typing
            return
        }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        if DataScannerViewController.isAvailable {
            scannerUnavailable = false
            phase = .scanning
        } else {
            scannerUnavailable = true
            phase = .typing
        }
    }

    // MARK: Lookup

    private func lookUp(_ rawCode: String) {
        let code = rawCode.filter(\.isNumber)
        guard !code.isEmpty else { return }
        if case .looking = phase { return }
        phase = .looking(code)
        Haptics.tap()
        if let local = context.food(withBarcode: code) {
            Haptics.success()
            onResult(.food(local))
            return
        }
        Task {
            do {
                let product = try await OpenFoodFactsClient().product(barcode: code)
                if product.isComplete {
                    // Not inserted here: logging or favouriting it saves it, so backing out leaves the library alone.
                    let food = product.makeFood()
                    Haptics.success()
                    onResult(.food(food))
                } else {
                    onResult(.draft(FoodDraft(product: product)))
                }
            } catch let error as FoodLookupError {
                phase = .failed(code: code, message: error.message, canCreate: error == .notFound)
            } catch {
                phase = .failed(code: code, message: FoodLookupError.unavailable.message, canCreate: false)
            }
        }
    }
}

/// The live camera scanner. Only used when `DataScannerViewController` is supported and available.
private struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        private var delivered = false

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !delivered else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue, !code.isEmpty {
                    delivered = true
                    onCode(code)
                    return
                }
            }
        }
    }
}
