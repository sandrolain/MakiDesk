import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ColorSelector
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers
import Vision

enum QRCodeCorrectionLevel: String, CaseIterable, Identifiable, Sendable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: return "Low · 7%"
        case .medium: return "Medium · 15%"
        case .quartile: return "High · 25%"
        case .high: return "Highest · 30%"
        }
    }
}

struct QRCodeColorComponents: Sendable, Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init?(color: Color) {
        guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        red = Double(converted.redComponent)
        green = Double(converted.greenComponent)
        blue = Double(converted.blueComponent)
    }

    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var ciColor: CIColor {
        CIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue))
    }
}

struct QRCodeStyle: Sendable {
    let foreground: QRCodeColorComponents
    let background: QRCodeColorComponents
    let rounded: Bool

    var contrastRatio: Double {
        let lighter = max(foreground.luminance, background.luminance)
        let darker = min(foreground.luminance, background.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    var hasReadableContrast: Bool { contrastRatio >= 4.5 }
}

/// QR generation is local. Integer scaling keeps the QR modules crisp and the
/// four-module border in the selected background gives scanners a quiet zone.
enum QRCodeImageGenerator {
    private static let context = CIContext()

    static func generate(_ text: String, correction: QRCodeCorrectionLevel,
                         style: QRCodeStyle) -> CGImage? {
        guard text.isEmpty == false else { return nil }

        let filter = CIFilter.roundedQRCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correction.rawValue
        filter.color0 = style.background.ciColor
        filter.color1 = style.foreground.ciColor
        filter.roundedData = style.rounded
        filter.roundedMarkers = style.rounded ? 2 : 0
        filter.centerSpaceSize = 0
        filter.scale = 1
        guard let source = filter.outputImage else { return nil }

        let scale = max(1, floor(512 / max(source.extent.width, source.extent.height)))
        let quietZone = 4 * scale
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: quietZone, y: quietZone))
        let extent = CGRect(x: 0, y: 0,
                            width: scaled.extent.width + quietZone * 2,
                            height: scaled.extent.height + quietZone * 2)
        let canvas = CIImage(color: style.background.ciColor).cropped(to: extent)
        let image = scaled.composited(over: canvas)
        return context.createCGImage(image, from: extent)
    }

    static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

enum QRCodeReaderError: Error, LocalizedError, Sendable {
    case unreadableImage
    case noQRCode

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "This image could not be read."
        case .noQRCode: return "No QR code was found in this image."
        }
    }
}

private struct GeneratedQRCode: @unchecked Sendable {
    let image: CGImage
    let pngData: Data
}

struct QRCodeScanResult: Identifiable, Sendable {
    let id = UUID()
    let value: String
}

/// One serial Vision reader. Cancellation reaches Vision, and the owner still
/// checks its revision before publishing a result.
actor QRCodeReader {
    static let shared = QRCodeReader()

    func read(_ data: Data) async throws -> [String] {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw QRCodeReaderError.unreadableImage
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: ClipboardImageSource.maximumDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw QRCodeReaderError.unreadableImage
        }

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let cancellable = CancellableQRCodeRequest(request)
        do {
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try await withTaskCancellationHandler {
                try handler.perform([request])
                try Task.checkCancellation()
            } onCancel: {
                cancellable.cancel()
            }
        } catch {
            try Task.checkCancellation()
            throw error
        }

        let values = (request.results ?? []).compactMap { observation -> String? in
            if let value = observation.payloadStringValue { return value }
            guard let data = observation.payloadData else { return nil }
            return String(data: data, encoding: .utf8)
        }
        guard values.isEmpty == false else { throw QRCodeReaderError.noQRCode }
        return values
    }
}

private struct CancellableQRCodeRequest: @unchecked Sendable {
    let request: VNRequest
    init(_ request: VNRequest) { self.request = request }
    func cancel() { request.cancel() }
}

@MainActor
@Observable
final class QRCodeToolModel {
    enum Mode: String, CaseIterable, Identifiable {
        case create = "Create"
        case read = "Read"
        var id: String { rawValue }
    }

    var mode: Mode = .create
    var text = ""
    var correction = QRCodeCorrectionLevel.medium
    var foregroundColor = Color.black
    var backgroundColor = Color.white
    var roundedStyle = false
    var generatedImage: CGImage?
    var generatedPNGData: Data?
    var generatedOutputIsCurrent = false
    var isGenerating = false
    var scanResults: [QRCodeScanResult] = []
    var scanMessage: String?
    var isScanning = false

    private var scanRevision: UInt64 = 0
    private var scanTask: Task<Void, Never>?
    private var generationRevision: UInt64 = 0

    var qrStyle: QRCodeStyle? {
        guard let foreground = QRCodeColorComponents(color: foregroundColor),
              let background = QRCodeColorComponents(color: backgroundColor) else { return nil }
        return QRCodeStyle(foreground: foreground, background: background,
                           rounded: roundedStyle)
    }

    var contrastRatio: Double { qrStyle?.contrastRatio ?? 0 }
    var hasReadableContrast: Bool { qrStyle?.hasReadableContrast == true }

    func generate() {
        guard isGenerating == false, text.isEmpty == false,
              let style = qrStyle, style.hasReadableContrast else { return }
        generationRevision &+= 1
        let revision = generationRevision
        let text = text
        let correction = correction
        isGenerating = true
        Task { [weak self] in
            let generated = await Task.detached(priority: .userInitiated) { () -> GeneratedQRCode? in
                guard let image = QRCodeImageGenerator.generate(text, correction: correction,
                                                               style: style),
                      let pngData = QRCodeImageGenerator.pngData(from: image) else { return nil }
                return GeneratedQRCode(image: image, pngData: pngData)
            }.value
            guard let self else { return }
            if self.generationRevision == revision {
                self.generatedImage = generated?.image
                self.generatedPNGData = generated?.pngData
                self.generatedOutputIsCurrent = generated != nil
            }
            self.isGenerating = false
        }
    }

    func invalidateGeneratedQR() {
        generationRevision &+= 1
        generatedPNGData = nil
        generatedOutputIsCurrent = false
    }

    func reportScanMessage(_ message: String) {
        scanRevision &+= 1
        scanTask?.cancel()
        scanTask = nil
        scanResults = []
        scanMessage = message
        isScanning = false
    }

    func scan(_ data: Data) {
        scanRevision &+= 1
        let revision = scanRevision
        scanTask?.cancel()
        scanResults = []
        scanMessage = nil
        isScanning = true
        scanTask = Task { [weak self] in
            do {
                let values = try await QRCodeReader.shared.read(data)
                guard let self, self.scanRevision == revision else { return }
                self.scanResults = values.map { QRCodeScanResult(value: $0) }
                self.isScanning = false
                self.scanTask = nil
            } catch is CancellationError {
                guard let self, self.scanRevision == revision else { return }
                self.isScanning = false
                self.scanTask = nil
            } catch {
                guard let self, self.scanRevision == revision else { return }
                self.scanMessage = error.localizedDescription
                self.isScanning = false
                self.scanTask = nil
            }
        }
    }

    func cancelScan() {
        scanRevision &+= 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }
}

@MainActor
final class QRCodeWindowController: NSObject, NSWindowDelegate {
    static let shared = QRCodeWindowController()

    private let model = QRCodeToolModel()
    private var window: NSWindow?
    private var themeObserver: NSObjectProtocol?
    private let focusReturn = PanelFocusReturn()

    private override init() {
        super.init()
        themeObserver = NotificationCenter.default.addObserver(
            forName: .makiDeskThemeChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                window.backgroundColor = NSColor(WorkspaceStore.shared.theme.background)
            }
        }
    }

    func show() {
        if window == nil { build() }
        if window?.isVisible == true {
            window?.makeKeyAndOrderFront(nil)
            return
        }
        focusReturn.capture()
        guard let window else { return }
        UtilityWindowPlacement.placeOnFocusedScreen(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let theme = WorkspaceStore.shared.theme
        let hosting = NSHostingController(rootView: QRCodeToolView(
            model: model,
            store: WorkspaceStore.shared,
            onReadClipboard: { [weak self] in self?.readClipboardImage() },
            onChooseImage: { [weak self] in self?.chooseImage() },
            onCopyQRCode: { [weak self] in self?.copyQRCode() },
            onSaveQRCode: { [weak self] in self?.saveQRCode() }
        ))
        let window = NSWindow(contentViewController: hosting)
        window.title = "QR Code"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(theme.background)
        window.isOpaque = true
        window.isMovableByWindowBackground = true
        window.setContentSize(NSSize(width: 620, height: 680))
        window.minSize = NSSize(width: 520, height: 600)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.delegate = self
        if window.setFrameAutosaveName("MakiDeskQRCode") == false { window.center() }
        self.window = window
    }

    private func readClipboardImage() {
        switch ClipboardImageSource.payload(from: .general) {
        case let .success(payload):
            model.mode = .read
            model.scan(payload.data)
        case .failure(.concealed):
            model.mode = .read
            model.reportScanMessage("This clipboard image is marked private.")
        case .failure(.noImage):
            model.mode = .read
            model.reportScanMessage("There is no image on the clipboard.")
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.model.mode = .read
            Task {
                let data = await Task.detached(priority: .userInitiated) {
                    try? Data(contentsOf: url, options: .mappedIfSafe)
                }.value
                guard let data else {
                    self.model.reportScanMessage("This image could not be opened.")
                    return
                }
                self.model.scan(data)
            }
        }
    }

    private func copyQRCode() {
        guard let data = model.generatedPNGData else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
    }

    private func saveQRCode() {
        guard let data = model.generatedPNGData else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "QRCode.png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                let errorMessage = await Task.detached(priority: .utility) { () -> String? in
                    do {
                        try data.write(to: url, options: .atomic)
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                }.value
                if let errorMessage {
                    HUDController.shared.show(HUDMessage(title: "QR code not saved",
                                                         symbol: "qrcode",
                                                         detail: errorMessage))
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.cancelScan()
        let restore = focusReturn.takeRestoreAction(ownsKeyboard: window?.isKeyWindow == true)
        DispatchQueue.main.async { restore?() }
    }
}

private struct QRCodeToolView: View {
    @Bindable var model: QRCodeToolModel
    @Bindable var store: WorkspaceStore
    let onReadClipboard: () -> Void
    let onChooseImage: () -> Void
    let onCopyQRCode: () -> Void
    let onSaveQRCode: () -> Void

    private var theme: PaletteTheme { store.theme }

    private var foregroundColorSelection: Binding<Color?> {
        Binding(
            get: { model.foregroundColor },
            set: { if let color = $0 { model.foregroundColor = color } }
        )
    }

    private var backgroundColorSelection: Binding<Color?> {
        Binding(
            get: { model.backgroundColor },
            set: { if let color = $0 { model.backgroundColor = color } }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(theme.border.opacity(0.55)).frame(height: 1)
            Picker("QR Code mode", selection: $model.mode) {
                ForEach(QRCodeToolModel.Mode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(16)

            if model.mode == .create {
                VStack(spacing: 0) {
                    createContent
                    Rectangle()
                        .fill(theme.border.opacity(0.55))
                        .frame(height: 1)
                    createFooter
                }
            } else {
                readContent
            }
        }
        .background(theme.background)
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .onChange(of: model.text) { _, _ in model.invalidateGeneratedQR() }
        .onChange(of: model.correction) { _, _ in model.invalidateGeneratedQR() }
        .onChange(of: model.foregroundColor) { _, _ in model.invalidateGeneratedQR() }
        .onChange(of: model.backgroundColor) { _, _ in model.invalidateGeneratedQR() }
        .onChange(of: model.roundedStyle) { _, _ in model.invalidateGeneratedQR() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "qrcode")
                .foregroundStyle(theme.accent)
            Text("QR Code")
                .font(MakiType.title)
                .foregroundStyle(theme.text)
            Spacer()
            Text("Processed on this Mac")
                .font(MakiType.meta)
                .foregroundStyle(theme.subtext)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(theme.raisedSurface.opacity(0.35))
    }

    private var createContent: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                Group {
                    if geometry.size.width >= 580 {
                        HStack(alignment: .top, spacing: 20) {
                            createForm
                                .frame(minWidth: 260, maxWidth: .infinity,
                                       alignment: .leading)
                            createPreview
                                .frame(width: 280)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            createForm
                            createPreview
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 18)
            }
        }
    }

    private var createForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Content")
                .font(MakiType.contentMedium)
                .foregroundStyle(theme.text)
            Text("Text or URL")
                .font(MakiType.meta)
                .foregroundStyle(theme.subtext)
            TextEditor(text: $model.text)
                .font(MakiType.body)
                .scrollContentBackground(.hidden)
                .padding(7)
                .frame(minHeight: 150)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: MakiRadius.control))
                .overlay(RoundedRectangle(cornerRadius: MakiRadius.control)
                    .stroke(theme.border.opacity(0.8), lineWidth: 1))
                .accessibilityLabel("Text or URL to encode")

            Rectangle()
                .fill(theme.border.opacity(0.55))
                .frame(height: 1)
                .padding(.vertical, 2)
            Text("Appearance")
                .font(MakiType.contentMedium)
                .foregroundStyle(theme.text)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    settingLabel("Correction")
                    Picker("Error correction", selection: $model.correction) {
                        ForEach(QRCodeCorrectionLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .accessibilityLabel("Error correction level")
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    settingLabel("Shape")
                    Toggle("Rounded modules", isOn: $model.roundedStyle)
                        .toggleStyle(.checkbox)
                        .font(MakiType.body)
                }
                GridRow {
                    settingLabel("QR color")
                    ColorSelector("QR foreground color", selection: foregroundColorSelection)
                        .showsAlpha(false)
                        .accessibilityLabel("QR foreground color")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    settingLabel("Background")
                    ColorSelector("Background color", selection: backgroundColorSelection)
                        .showsAlpha(false)
                        .accessibilityLabel("QR background color")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    settingLabel("Contrast")
                    Label {
                        Text(model.hasReadableContrast
                             ? String(format: "%.1f:1", model.contrastRatio)
                             : "Increase contrast to continue")
                    } icon: {
                        Image(systemName: model.hasReadableContrast
                              ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    }
                    .font(MakiType.meta)
                    .foregroundStyle(model.hasReadableContrast ? theme.subtext : theme.accent)
                    .accessibilityLabel(model.hasReadableContrast
                        ? "Color contrast, \(String(format: "%.1f", model.contrastRatio)) to 1"
                        : "Color contrast is too low")
                }
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var createFooter: some View {
        Button(model.isGenerating ? "Generating…" : "Generate QR Code",
               systemImage: "qrcode") { model.generate() }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
            .frame(maxWidth: .infinity)
            .disabled(model.text.isEmpty || model.isGenerating || !model.hasReadableContrast)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(theme.background)
    }

    private func settingLabel(_ title: String) -> some View {
        Text(title)
            .font(MakiType.body)
            .foregroundStyle(theme.subtext)
            .frame(width: 88, alignment: .leading)
    }

    private var createPreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Preview")
                .font(MakiType.contentMedium)
                .foregroundStyle(theme.text)

            Group {
                if let image = model.generatedImage {
                    Image(nsImage: NSImage(cgImage: image,
                                           size: NSSize(width: image.width, height: image.height)))
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 220, height: 220)
                        .padding(10)
                        .background(model.backgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: MakiRadius.control))
                        .accessibilityLabel(model.generatedOutputIsCurrent
                            ? "Generated QR code"
                            : "Previous QR code preview; generate again to update")
                        .frame(maxWidth: .infinity)
                } else {
                    ContentUnavailableView("Create a QR code",
                                           systemImage: "qrcode",
                                           description: Text("Enter text or a URL, then generate."))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 240, maxHeight: 240)

            Group {
                if model.generatedImage != nil && !model.generatedOutputIsCurrent {
                    Label("Preview needs updating", systemImage: "arrow.clockwise")
                        .foregroundStyle(theme.subtext)
                } else if model.isGenerating {
                    Label("Updating preview…", systemImage: "qrcode")
                        .foregroundStyle(theme.subtext)
                } else {
                    Text(" ")
                }
            }
            .font(MakiType.meta)
            .frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)

            HStack {
                Button("Copy PNG", systemImage: "doc.on.doc", action: onCopyQRCode)
                Button("Save…", systemImage: "square.and.arrow.down", action: onSaveQRCode)
            }
            .buttonStyle(.bordered)
            .disabled(!model.generatedOutputIsCurrent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 340, alignment: .topLeading)
        .background(theme.raisedSurface.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: MakiRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MakiRadius.card, style: .continuous)
            .stroke(theme.border.opacity(0.7), lineWidth: 1))
    }

    private var readContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button("Read Clipboard Image", systemImage: "doc.on.clipboard", action: onReadClipboard)
                Button("Choose Image…", systemImage: "photo", action: onChooseImage)
            }
            .buttonStyle(.bordered)

            if model.isScanning {
                ProgressView("Looking for QR codes…")
                    .controlSize(.small)
            } else if let message = model.scanMessage {
                ContentUnavailableView(message, systemImage: "qrcode.viewfinder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.scanResults.isEmpty {
                ContentUnavailableView("Read a QR code",
                                       systemImage: "qrcode.viewfinder",
                                       description: Text("Choose an image or use an image from the clipboard."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(model.scanResults.enumerated()), id: \.element.id) { index, result in
                            QRCodeResultRow(index: index + 1, value: result.value, theme: theme)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }
}

private struct QRCodeResultRow: View {
    let index: Int
    let value: String
    let theme: PaletteTheme

    private var webURL: URL? {
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host?.isEmpty == false else { return nil }
        return components.url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("QR code \(index)")
                .font(MakiType.contentMedium)
                .foregroundStyle(theme.accent)
            Text(value)
                .font(MakiType.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                }
                if let webURL {
                    Button("Open Link…") { NSWorkspace.shared.open(webURL) }
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(theme.raisedSurface)
        .clipShape(RoundedRectangle(cornerRadius: MakiRadius.control))
        .overlay(RoundedRectangle(cornerRadius: MakiRadius.control)
            .stroke(theme.border.opacity(0.8), lineWidth: 1))
    }
}
