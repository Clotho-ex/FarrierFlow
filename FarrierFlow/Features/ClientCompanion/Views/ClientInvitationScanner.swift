import SwiftUI
import Vision
import VisionKit

struct ClientInvitationScanner: UIViewControllerRepresentable {
    static var isSupported: Bool { DataScannerViewController.isSupported }
    static var isAvailable: Bool { DataScannerViewController.isAvailable }

    let onScan: (String) -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onUnavailable: onUnavailable)
    }

    func makeUIViewController(context: Context) -> ScannerHost {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return ScannerHost(scanner: scanner) { [weak coordinator = context.coordinator] in
            coordinator?.reportUnavailable()
        }
    }

    func updateUIViewController(_ controller: ScannerHost, context: Context) {}

    final class ScannerHost: UIViewController {
        private let scanner: DataScannerViewController
        private let onUnavailable: () -> Void

        init(scanner: DataScannerViewController, onUnavailable: @escaping () -> Void) {
            self.scanner = scanner
            self.onUnavailable = onUnavailable
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            scanner.loadViewIfNeeded()
            guard let preview = scanner.view else { return }
            addChild(scanner)
            preview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(preview)
            NSLayoutConstraint.activate([
                preview.topAnchor.constraint(equalTo: view.topAnchor),
                preview.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                preview.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                preview.trailingAnchor.constraint(equalTo: view.trailingAnchor)
            ])
            scanner.didMove(toParent: self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard scanner.parent == self else { onUnavailable(); return }
            do { try scanner.startScanning() }
            catch { onUnavailable() }
        }

        override func viewWillDisappear(_ animated: Bool) {
            scanner.stopScanning()
            super.viewWillDisappear(animated)
        }
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onScan: (String) -> Void
        private let onUnavailable: () -> Void
        private var finished = false

        init(onScan: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
            self.onScan = onScan
            self.onUnavailable = onUnavailable
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !finished, let code = addedItems.lazy.compactMap({ item -> String? in
                guard case let .barcode(barcode) = item,
                      let payload = barcode.payloadStringValue,
                      ClientInvitation.isValid(payload) else { return nil }
                return payload
            }).first else { return }

            finished = true
            dataScanner.stopScanning()
            onScan(code)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            reportUnavailable()
        }

        func reportUnavailable() {
            guard !finished else { return }
            finished = true
            onUnavailable()
        }
    }
}
