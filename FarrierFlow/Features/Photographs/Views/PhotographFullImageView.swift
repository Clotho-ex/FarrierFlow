import SwiftUI
import UIKit

struct PhotographFullImageView: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.backupSync) private var backupSync
    let item: PhotographItem
    let url: URL
    let horseName: String
    let position: Int
    let total: Int
    var includesInSummary: Binding<Bool>? = nil

    @State private var image: UIImage?
    @State private var loadFinished = false
    @State private var protectedDataIsAvailable =
        UIApplication.shared.isProtectedDataAvailable
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    ZoomablePhotograph(
                        image: image,
                        accessibilityLabel: photoAccessibilityLabel,
                        zoomInLabel: String(localized: "Zoom In", locale: locale),
                        zoomOutLabel: String(localized: "Zoom Out", locale: locale)
                    )
                } else if item.availability == .unavailable
                    || (loadFinished && protectedDataIsAvailable) {
                    ContentUnavailableView(
                        "Photo Unavailable",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("This photo couldn’t be opened.")
                    )
                    .foregroundStyle(.white)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let includesInSummary {
                    VStack {
                        Toggle("Include in Summary", isOn: includesInSummary)
                            .fixedSize(horizontal: false, vertical: true)
                            .disabled(!protectedDataIsAvailable ||
                                (!includesInSummary.wrappedValue && (image == nil || item.availability != .available)))
                            .accessibilityIdentifier("visit-summary-gallery-include")
                    }
                    .padding()
                    .background(.regularMaterial)
                }
            }
            .navigationTitle("\(horseName) · \(position) of \(total)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .farrierFlowToolbarAction()
                }
            }
        }
        // Apply the dark canvas styling within the viewer, without asking the presenter to change appearance.
        .environment(\.colorScheme, .dark)
        .task(id: reloadToken) {
            guard item.availability == .available else {
                loadFinished = true
                return
            }
            guard protectedDataIsAvailable else { return }
            let loaded = await PhotographImageLoader().load(
                url: url,
                maximumPixelSize: PhotographConstants.maximumLongestEdge
            )
            guard !Task.isCancelled, protectedDataIsAvailable,
                  UIApplication.shared.isProtectedDataAvailable else { return }
            image = loaded
            loadFinished = true
        }
        .onChange(of: item.availability) { _, _ in
            image = nil
            loadFinished = false
            reloadToken += 1
        }
        .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in
            image = nil
            loadFinished = false
            reloadToken += 1
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataWillBecomeUnavailableNotification
            )
        ) { _ in
            protectedDataIsAvailable = false
            image = nil
            loadFinished = false
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )
        ) { _ in
            protectedDataIsAvailable = true
            reloadToken += 1
        }
    }

    private var photoAccessibilityLabel: String {
        let date = recordDates.dateTime(item.createdAt)
        return String(
            localized: "Photo for \(horseName), \(position) of \(total), created \(date)",
            locale: locale
        )
    }
}

private struct ZoomablePhotograph: UIViewRepresentable {
    let image: UIImage
    let accessibilityLabel: String
    let zoomInLabel: String
    let zoomOutLabel: String

    func makeUIView(context: Context) -> PhotoScrollView {
        PhotoScrollView()
    }

    func updateUIView(_ view: PhotoScrollView, context: Context) {
        view.update(image: image, label: accessibilityLabel, zoomInLabel: zoomInLabel, zoomOutLabel: zoomOutLabel)
    }
}

private final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    private let photo = UIImageView()
    private var fittedViewport: CGSize = .zero
    private var zoomInLabel = ""
    private var zoomOutLabel = ""

    init() {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 4
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        photo.contentMode = .scaleAspectFit
        photo.isAccessibilityElement = true
        photo.accessibilityTraits = .image
        photo.accessibilityIdentifier = "visit-photo-zoom-image"
        addSubview(photo)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { nil }

    func update(image: UIImage, label: String, zoomInLabel: String, zoomOutLabel: String) {
        if photo.image !== image {
            photo.image = image
            fittedViewport = .zero
            setNeedsLayout()
        }
        photo.accessibilityLabel = label
        if self.zoomInLabel != zoomInLabel || self.zoomOutLabel != zoomOutLabel {
            self.zoomInLabel = zoomInLabel
            self.zoomOutLabel = zoomOutLabel
            photo.accessibilityCustomActions = nil
        }
        updateAccessibility()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let viewport = bounds.size
        guard viewport.width > 0, viewport.height > 0, viewport != fittedViewport,
              let imageSize = photo.image?.size, imageSize.width > 0, imageSize.height > 0 else { return }
        fittedViewport = viewport
        setZoomScale(minimumZoomScale, animated: false)
        let fit = min(viewport.width / imageSize.width, viewport.height / imageSize.height)
        let fittedSize = CGSize(width: imageSize.width * fit, height: imageSize.height * fit)
        photo.frame = CGRect(origin: .zero, size: fittedSize)
        contentSize = fittedSize
        centerPhoto()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPhoto()
        updateAccessibility()
    }

    private func centerPhoto() {
        let horizontal = max(0, (bounds.width - photo.frame.width) / 2)
        let vertical = max(0, (bounds.height - photo.frame.height) / 2)
        let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if contentInset != insets { contentInset = insets }
    }

    @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.01 {
            setZoomScale(minimumZoomScale, animated: !UIAccessibility.isReduceMotionEnabled)
        } else {
            zoom(toScale: 2, around: recognizer.location(in: photo))
        }
    }

    private func zoom(toScale scale: CGFloat, around point: CGPoint) {
        let width = bounds.width / scale
        let height = bounds.height / scale
        zoom(to: CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height),
             animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func updateAccessibility() {
        let value = Double(zoomScale).formatted(.percent.precision(.fractionLength(0)))
        let canZoomIn = zoomScale < maximumZoomScale - 0.01
        let canZoomOut = zoomScale > minimumZoomScale + 0.01
        guard photo.accessibilityValue != value || photo.accessibilityCustomActions == nil else { return }
        photo.accessibilityValue = value
        var actions: [UIAccessibilityCustomAction] = []
        if canZoomIn {
            actions.append(UIAccessibilityCustomAction(name: zoomInLabel) { [weak self] _ in
                guard let self else { return false }
                setZoomScale(min(maximumZoomScale, zoomScale * 2), animated: !UIAccessibility.isReduceMotionEnabled)
                return true
            })
        }
        if canZoomOut {
            actions.append(UIAccessibilityCustomAction(name: zoomOutLabel) { [weak self] _ in
                guard let self else { return false }
                setZoomScale(max(minimumZoomScale, zoomScale / 2), animated: !UIAccessibility.isReduceMotionEnabled)
                return true
            })
        }
        photo.accessibilityCustomActions = actions
    }
}
