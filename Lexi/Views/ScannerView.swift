import SwiftUI
import AVFoundation

struct ScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var camera = CameraController()
    @State private var frozen: UIImage?
    @State private var lines: [OCRLine] = []
    @State private var imageSize: CGSize = .zero
    @State private var highlight: CGRect?
    @State private var selection: ScanSelection?
    @State private var isReading = false
    @State private var message: String?
    @State private var cameraError: String?

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { geo in
                ZStack {
                    CameraPreview(session: camera.session)
                    if let frozen {
                        Image(uiImage: frozen)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }
                    if let highlight {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.orange.opacity(0.35))
                            .stroke(Color.orange, lineWidth: 2)
                            .frame(width: highlight.width + 8, height: highlight.height + 6)
                            .position(x: highlight.midX, y: highlight.midY)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { handleTap(at: $0.location, viewSize: geo.size) })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { camera.zoom(magnification: $0.magnification, ended: false) }
                    .onEnded { camera.zoom(magnification: $0.magnification, ended: true) })
            }
            .ignoresSafeArea()

            topBar
        }
        .background(.black)
        .task { cameraError = await camera.start() }
        .onDisappear { camera.stop() }
        .sheet(item: $selection, onDismiss: {
            // Switching to another word re-presents the sheet; only unfreeze when it's really closed.
            if selection == nil { unfreeze() }
        }) { sel in
            LookupSheet(selection: sel)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    private var topBar: some View {
        VStack(spacing: 12) {
            HStack {
                Label(statusText, systemImage: isReading ? "text.viewfinder" : "hand.tap")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
            }
            if let text = cameraError ?? message {
                Text(text)
                    .font(.footnote)
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity)
            }
        }
        .padding()
    }

    private var statusText: String {
        if isReading { return "Reading the page…" }
        if frozen != nil { return "Tap another word" }
        return "Tap a word on the page"
    }

    // MARK: Tapping

    private func handleTap(at point: CGPoint, viewSize: CGSize) {
        guard cameraError == nil, !isReading else { return }
        if frozen != nil {
            if !select(at: point, viewSize: viewSize) { flash("No word there. Tap directly on a word.") }
            return
        }
        guard let shot = camera.snapshot() else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        frozen = shot.image
        imageSize = shot.image.size
        isReading = true
        Task {
            lines = await CameraController.recognizeText(in: shot.buffer)
            isReading = false
            if !select(at: point, viewSize: viewSize) {
                unfreeze()
                flash(lines.isEmpty ? "Couldn't read any text. Hold the phone steady and closer to the page."
                                    : "No word there. Tap directly on a word.")
            }
        }
    }

    /// Picks the word at `point` from the recognized lines and opens the lookup sheet.
    private func select(at point: CGPoint, viewSize: CGSize) -> Bool {
        let mapper = Mapper(imageSize: imageSize, viewSize: viewSize)
        let scanned = lines.map { line in
            ScannedLine(text: line.text,
                        topLeft: mapper.point(line.topLeft), topRight: mapper.point(line.topRight),
                        bottomRight: mapper.point(line.bottomRight), bottomLeft: mapper.point(line.bottomLeft),
                        words: line.words.map { ($0.range, mapper.rect($0.box)) })
        }
        guard let result = TextContext.selection(at: point, lines: scanned) else { return false }
        withAnimation(.easeOut(duration: 0.15)) { highlight = result.wordRect }
        selection = result.selection
        return true
    }

    private func unfreeze() {
        frozen = nil
        lines = []
        highlight = nil
    }

    private func flash(_ text: String) {
        withAnimation { message = text }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { if message == text { message = nil } }
        }
    }
}

/// Converts Vision's normalized coordinates into the aspect-filled view's coordinates.
private struct Mapper {
    let imageSize: CGSize
    let viewSize: CGSize

    private var scale: CGFloat {
        max(viewSize.width / max(imageSize.width, 1), viewSize.height / max(imageSize.height, 1))
    }
    private var offset: CGPoint {
        CGPoint(x: (imageSize.width * scale - viewSize.width) / 2,
                y: (imageSize.height * scale - viewSize.height) / 2)
    }

    func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * imageSize.width * scale - offset.x,
                y: (1 - p.y) * imageSize.height * scale - offset.y)
    }

    func rect(_ r: CGRect) -> CGRect {
        let a = point(CGPoint(x: r.minX, y: r.maxY))
        let b = point(CGPoint(x: r.maxX, y: r.minY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
    }
}
