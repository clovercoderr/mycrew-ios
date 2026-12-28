@preconcurrency import AVFoundation
import SwiftUI

/// Full screen camera. Asks for the camera only when it opens.
struct ScannerView: View {
    @ObservedObject var connector: Connector
    @EnvironmentObject private var themes: ThemeModel
    @Environment(\.openURL) private var openURL
    @ViewState private var access = AVAuthorizationStatus.notDetermined
    @ViewState private var isWrong = false

    var body: some View {
        ZStack {
            Palette.camera.ignoresSafeArea()
            if access == .denied || access == .restricted || !Camera.exists {
                VStack(spacing: 12) {
                    Image(systemName: "camera").font(.largeTitle).accessibilityHidden(true)
                    Text(Camera.exists ? "No camera access" : "This device has no camera").style(.stateTitle).accessibilityAddTraits(.isHeader)
                    Text(Camera.exists ? "Allow it in iOS Settings or paste the link." : "Paste the link instead.").style(.body)
                    if Camera.exists {
                        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(CrewButton(.main)).zoomPadding(.top, 12)
                    }
                }
                .multilineTextAlignment(.center)
                .zoomPadding(32)
            } else if access == .authorized {
                Camera(found: found).ignoresSafeArea()
                VStack(spacing: 20) {
                    RoundedRectangle(cornerRadius: Radius.scan).strokeBorder(Palette.scanFrame, lineWidth: 3)
                        .zoomFrame(width: Size.scanFrame, height: Size.scanFrame)
                    Text(isWrong ? "This isn't a Kiro Crew code" : "Point the camera at the QR code").style(.bigButton)
                        .zoomPadding(.horizontal, 16).zoomPadding(.vertical, 8)
                        .background(Palette.camera.opacity(0.6), in: .capsule)
                }
            }
        }
        .foregroundStyle(Palette.onCamera)
        .safeAreaInset(edge: .top, alignment: .leading) { FloatingButton("Close", "x") { connector.isScanning = false }.zoomPadding(12) }
        .safeAreaInset(edge: .bottom) { PasteLink(connector: connector).zoomPadding(16) }
        .environment(\.colorScheme, .dark)
        .environment(\.theme, themes.palette(.dark, highContrast: false))
        .task {
            #if DEBUG
            // UI tests have no camera: the next code comes from the launch arguments.
            if let code = TestSupport.nextCode() { return found(code) }
            #endif
            access = AVCaptureDevice.authorizationStatus(for: .video)
            if access == .notDetermined, Camera.exists { access = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied }
        }
    }

    private func found(_ text: String) { isWrong = !connector.use(text) }
}

private struct Camera: UIViewRepresentable {
    static var exists: Bool { AVCaptureDevice.default(for: .video) != nil }
    let found: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    }

    final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        let queue = DispatchQueue(label: "camera")
        var found: (String) -> Void = { _ in }
        private var last = ""

        // The delegate queue is the main queue.
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, text != last else { return }
            last = text
            found(text)
        }
    }

    func makeCoordinator() -> Reader { Reader() }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let reader = context.coordinator
        reader.found = found
        if let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), reader.session.canAddInput(input) {
            let output = AVCaptureMetadataOutput()
            reader.session.addInput(input)
            if reader.session.canAddOutput(output) {
                reader.session.addOutput(output)
                output.setMetadataObjectsDelegate(reader, queue: .main)
                output.metadataObjectTypes = [.qr]
            }
        }
        view.preview?.session = reader.session
        view.preview?.videoGravity = .resizeAspectFill
        let session = reader.session
        reader.queue.async { session.startRunning() }
        return view
    }

    func updateUIView(_ view: Preview, context: Context) { context.coordinator.found = found }

    static func dismantleUIView(_ view: Preview, coordinator: Reader) {
        let session = coordinator.session
        coordinator.queue.async { session.stopRunning() }
    }
}
