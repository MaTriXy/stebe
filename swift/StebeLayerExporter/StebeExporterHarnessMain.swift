// Headless Mac Catalyst scene delegate driving BOTH:
//   1. MountedGraphExplorer (single-source BFS over real mounted SwiftUI views)
//   2. LiveLayerToHtmlFragmentExporter (lossless CoreText HTML + ground-truth PNG)
//
// Mounts and replays each unique `(scenarioId, screenSiteId, stateId)` ONCE, then switches
// `(deviceProfile, appearance, dynamicTypePreset)` traits live in-place across all variants —
// cutting cold mounts 8x, keeping memory flat, and testing real responsive SwiftUI re-layout.

import CryptoKit
import Darwin
import Foundation
import ImageIO
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct ExporterSessionPlan {
    public let compiledManifestData: Data?
    public let renderJobs: [ScreenRenderJob]

    public init(compiledManifestData: Data?, renderJobs: [ScreenRenderJob]) {
        self.compiledManifestData = compiledManifestData
        self.renderJobs = renderJobs
    }
}

public enum StebeExporterJobRegistry {
    @MainActor public static var actionTitles: [String: String] = [:]
    @MainActor public static var tabSites: Set<String> = []
    @MainActor public static var trailingGuides: Set<String> = []
    @MainActor public static var previewIdle: (() -> Bool)?
    public nonisolated(unsafe) static var sessionPlanner: (@MainActor (UIWindow) -> ExporterSessionPlan)?
    public nonisolated(unsafe) static var renderJobsProvider: (@MainActor () -> [ScreenRenderJob])?
    public nonisolated(unsafe) static var asyncRenderJobsProvider: (@MainActor () async -> [ScreenRenderJob])?
    public nonisolated(unsafe) static var compiledManifestProvider: (@MainActor () -> Data?)?
    public nonisolated(unsafe) static var defaultOutputDirectoryPath: String = "/tmp/stebe-layer-export"
    public nonisolated(unsafe) static var catalogReloadHook: (@MainActor (_ copyCatalogPath: String?, _ tokenCatalogPath: String?) -> Void)?
    public nonisolated(unsafe) static var componentBoundsRootWrapper: (@MainActor (AnyView, @escaping @MainActor ([ResolvedComponentInstanceBounds]) -> Void) -> AnyView)?
    public nonisolated(unsafe) static var preferenceCollectorWrapper: (@MainActor (AnyView, LiveCaptureCollectorBox) -> AnyView)?

    @MainActor
    public static func wrapModalSheetContent(_ content: AnyView) -> AnyView {
        AnyView(SheetCapture(content: content))
    }

    @MainActor
    public static func installComponentBoundsBridgeIfPresent() {
        guard preferenceCollectorWrapper == nil && componentBoundsRootWrapper == nil else { return }
        guard let bridgeCls = NSClassFromString("StebeComponentBoundsBridge") as? NSObject.Type else { return }
        let sel = NSSelectorFromString("install")
        if bridgeCls.responds(to: sel) {
            _ = bridgeCls.perform(sel)
        }
    }
}

// A covered sheet keeps laying out behind its child. Give each presentation
// its own preferences and resolve them in the presenting UIKit hierarchy.
@MainActor
private struct SheetCapture: View {
    let content: AnyView
    @State private var collector = LiveCaptureCollectorBox()

    var body: some View {
        StebePreferenceCaptureView(collector: collector, content: content)
            .background(SheetCoordinateSpace(collector: collector))
    }
}

struct SheetCoordinateSpace: UIViewRepresentable {
    let collector: LiveCaptureCollectorBox

    final class Marker: UIView {
        var collector: LiveCaptureCollectorBox?
    }

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Marker, context: Context) {
        view.collector = collector
    }

    static func find(in view: UIView) -> Marker? {
        if let marker = view as? Marker { return marker }
        for child in view.subviews {
            if let marker = find(in: child) { return marker }
        }
        return nil
    }
}

@MainActor
@Observable
private final class LiveVariantEnvironmentBox {
    var dynamicTypeSize: DynamicTypeSize = .large
    var colorScheme: ColorScheme = .light
}

@MainActor
private struct StebePreferenceCaptureView: View {
    let collector: LiveCaptureCollectorBox
    let content: AnyView

    var body: some View {
        let baseContent: AnyView = {
            if let prefWrapper = StebeExporterJobRegistry.preferenceCollectorWrapper {
                return prefWrapper(content, collector)
            }
            if let componentWrapper = StebeExporterJobRegistry.componentBoundsRootWrapper {
                return componentWrapper(content) { resolved in
                    collector.updateComponentBounds(resolved)
                }
            }
            return content
        }()

        baseContent
            .backgroundPreferenceValue(Text.LayoutKey.self) { anchoredLayouts in
                GeometryReader { proxy in
                    let rootOrigin = proxy.frame(in: .global).origin
                    let resolved: [CapturedTextLayoutEntry] = anchoredLayouts.map { anchored in
                        let localOrigin = proxy[anchored.origin]
                        let globalOrigin = CGPoint(x: localOrigin.x + rootOrigin.x, y: localOrigin.y + rootOrigin.y)
                        var unionRect = CGRect.null
                        for line in anchored.layout {
                            unionRect = unionRect.union(line.typographicBounds.rect)
                        }
                        if unionRect.isNull {
                            unionRect = .zero
                        }
                        let windowRect = unionRect.offsetBy(dx: globalOrigin.x, dy: globalOrigin.y)
                        let truncated: Bool
                        if #available(iOS 18.0, *) {
                            truncated = anchored.layout.isTruncated
                        } else {
                            truncated = false
                        }
                        return CapturedTextLayoutEntry(
                            originPt: globalOrigin,
                            typographicRectPt: unionRect,
                            windowRectPt: windowRect,
                            firstBaselineY: anchored.layout.first.map { globalOrigin.y + $0.typographicBounds.origin.y },
                            lineCount: anchored.layout.count,
                            isTruncated: truncated
                        )
                    }
                    let _ = collector.updateRootOrigin(rootOrigin)
                    let _ = collector.updateTextLayouts(resolved)
                    Color.clear
                }
            }
    }
}

private struct LiveVariantEnvironmentHost<Content: View>: View {
    let box: LiveVariantEnvironmentBox
    let collector: LiveCaptureCollectorBox
    let content: Content

    var body: some View {
        StebePreferenceCaptureView(collector: collector, content: AnyView(content))
            .environment(\.dynamicTypeSize, box.dynamicTypeSize)
            .environment(\.colorScheme, box.colorScheme)
            .preferredColorScheme(box.colorScheme)
    }
}

private final class ExportSummaryCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(Int, ExportedScreenArtifactSummary)] = []

    func append(index: Int, summary: ExportedScreenArtifactSummary) {
        lock.lock()
        entries.append((index, summary))
        lock.unlock()
    }

    func orderedSummaries() -> [ExportedScreenArtifactSummary] {
        lock.lock()
        defer { lock.unlock() }
        return entries.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    func reset() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }
}

private func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

// Direct ImageIO PNG encoding avoids UIImage orientation/scale wrapper conversions.
private func directPNGData(from image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data, UTType.png.identifier as CFString, 1, nil
    ) else { return nil }
    let options: [CFString: Any] = [
        kCGImagePropertyPNGDictionary: [
            kCGImagePropertyPNGCompressionFilter: 0x08,
        ],
    ]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}

// Downsample the native frame once, before PNG encoding. Overview images
// must not require decoding a full device bitmap for every screen on a phone.
private func thumbnailPNG(_ image: CGImage) throws -> Data {
    let scale = min(1, 320.0 / Double(image.width), 768.0 / Double(image.height))
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw CocoaError(.fileWriteUnknown) }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    if let data = directPNGData(from: result) { return data }
    guard let data = UIImage(cgImage: result).pngData() else { throw CocoaError(.fileWriteUnknown) }
    return data
}

private struct PrewarmRenderCommand: Codable, Sendable {
    let dylib_path: String
    let output_dir: String
    let copy_catalog_path: String?
    let token_catalog_path: String?
    let only_screens: [String]?
    let appearances: String?
    let device: String?
    let dynamic_type: String?
}

private struct DaemonLaunchConfig {
    let endpointPath: String
    let hostHash: String

    static func parseArguments() -> DaemonLaunchConfig? {
        let args = CommandLine.arguments
        guard let flagIndex = args.firstIndex(of: "--daemon") else { return nil }
        guard flagIndex + 1 < args.count else {
            fputs("stebe-layer-exporter: --daemon requires <endpoint_json_path>\n", stderr)
            exit(1)
        }
        var hostHash = ""
        if let hashIndex = args.firstIndex(of: "--host-hash"), hashIndex + 1 < args.count {
            hostHash = args[hashIndex + 1]
        }
        return DaemonLaunchConfig(endpointPath: args[flagIndex + 1], hostHash: hostHash)
    }
}

private struct ManifestEntryKey: Hashable {
    let screenSiteId: String
    let stateId: String
    let appearance: String
    let deviceProfileId: String
    let dynamicTypeSize: String

    init(_ entry: ExportedScreenArtifactSummary) {
        self.screenSiteId = entry.screen_site_id
        self.stateId = entry.state_id
        self.appearance = entry.appearance
        self.deviceProfileId = entry.device_profile_id
        self.dynamicTypeSize = entry.dynamic_type_size
    }
}

private struct DaemonRenderRequest: Codable, Sendable {
    let token: String?
    let output_dir: String?
    let copy_catalog_path: String?
    let token_catalog_path: String?
    let only_screens: [String]?
    let appearances: [String]?
    let device: String?
    let dynamic_type: String?
    let shutdown: Bool?
}

private struct DaemonRenderOutcome: Sendable {
    let ok: Bool
    let rendered: Int
    let elapsedMs: Int
    let error: String?

    static func failure(_ error: String) -> DaemonRenderOutcome {
        DaemonRenderOutcome(ok: false, rendered: 0, elapsedMs: 0, error: error)
    }
}

private final class DaemonOutcomeBox: @unchecked Sendable {
    var outcome: DaemonRenderOutcome = .failure("daemon_unavailable")
}

private final class StebeDaemonServer: @unchecked Sendable {
    private let endpointPath: String
    private let hostHash: String
    private let token: String
    private let listenerFd: Int32
    private let port: Int
    private let idleTimeout: TimeInterval = 300
    private let queue = DispatchQueue(label: "stebe.daemon.listener")
    private var lastActivity: Date
    nonisolated(unsafe) private weak var delegate: StebeExporterSceneDelegate?

    init(endpointPath: String, hostHash: String, delegate: StebeExporterSceneDelegate) throws {
        self.endpointPath = endpointPath
        self.hostHash = hostHash
        self.delegate = delegate
        self.token = StebeDaemonServer.generateToken()
        self.lastActivity = Date()
        signal(SIGPIPE, SIG_IGN)

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            throw CocoaError(.fileWriteUnknown)
        }
        guard listen(fd, 16) == 0 else {
            close(fd)
            throw CocoaError(.fileWriteUnknown)
        }
        var boundAddress = sockaddr_in()
        var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &boundLength)
            }
        }
        self.listenerFd = fd
        self.port = Int(UInt16(bigEndian: boundAddress.sin_port))
        try self.writeEndpointFileAtomically()
    }

    func start() {
        queue.async { [self] in
            self.acceptLoop()
        }
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func writeEndpointFileAtomically() throws {
        let endpointUrl = URL(fileURLWithPath: endpointPath)
        try FileManager.default.createDirectory(
            at: endpointUrl.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let payload: [String: Any] = [
            "port": port,
            "token": token,
            "pid": Int(getpid()),
            "host_hash": hostHash,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let tempPath = "\(endpointPath).tmp.\(getpid())"
        let fd = open(tempPath, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        var closed = false
        defer {
            if !closed { close(fd) }
        }
        guard fchmod(fd, 0o600) == 0 else {
            unlink(tempPath)
            throw CocoaError(.fileWriteUnknown)
        }
        var writeError = false
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < data.count {
                let written = write(fd, base.advanced(by: offset), data.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    writeError = true
                    return
                }
                offset += written
            }
        }
        if writeError {
            unlink(tempPath)
            throw CocoaError(.fileWriteUnknown)
        }
        fsync(fd)
        close(fd)
        closed = true
        if rename(tempPath, endpointPath) != 0 {
            unlink(tempPath)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private func cleanupEndpoint() {
        unlink(endpointPath)
    }

    private func acceptLoop() {
        while true {
            let idleFor = Date().timeIntervalSince(lastActivity)
            if idleFor >= idleTimeout {
                cleanupEndpoint()
                exit(0)
            }
            var descriptor = pollfd(fd: listenerFd, events: Int16(POLLIN), revents: 0)
            let timeoutMs = Int32(min(500, max(50, Int((idleTimeout - idleFor) * 1000))))
            let pollResult = poll(&descriptor, 1, timeoutMs)
            if pollResult < 0 {
                if errno == EINTR { continue }
                cleanupEndpoint()
                exit(1)
            }
            if pollResult == 0 || (descriptor.revents & Int16(POLLIN)) == 0 {
                continue
            }
            var clientAddress = sockaddr_in()
            var clientLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFd = withUnsafeMutablePointer(to: &clientAddress) { pointer -> Int32 in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    accept(listenerFd, $0, &clientLength)
                }
            }
            if clientFd < 0 {
                if errno == EINTR { continue }
                continue
            }
            handleConnection(clientFd)
            close(clientFd)
        }
    }

    private func handleConnection(_ fd: Int32) {
        guard let line = readRequestLine(fd),
              let data = line.data(using: .utf8),
              let request = try? JSONDecoder().decode(DaemonRenderRequest.self, from: data)
        else {
            sendResponse(fd, "{\"ok\":false,\"error\":\"invalid_request\"}\n")
            return
        }
        guard let providedToken = request.token, constantTimeEquals(providedToken, token) else {
            sendResponse(fd, "{\"ok\":false,\"error\":\"unauthorized\"}\n")
            return
        }
        if request.shutdown == true {
            sendResponse(fd, "{\"ok\":true,\"rendered\":0,\"elapsed_ms\":0}\n")
            cleanupEndpoint()
            exit(0)
        }
        guard let outputDir = request.output_dir, !outputDir.isEmpty else {
            sendResponse(fd, "{\"ok\":false,\"error\":\"missing_output_dir\"}\n")
            return
        }
        lastActivity = Date()
        let delegate = self.delegate
        let box = DaemonOutcomeBox()
        let sem = DispatchSemaphore(value: 0)
        Task { @MainActor in
            if let delegate {
                box.outcome = await delegate.handleDaemonRequest(request)
            } else {
                box.outcome = DaemonRenderOutcome.failure("daemon_unavailable")
            }
            sem.signal()
        }
        sem.wait()
        let outcome = box.outcome
        lastActivity = Date()
        sendResponse(fd, encodeResponse(outcome))
    }

    private func readRequestLine(_ fd: Int32) -> String? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let maxBytes = 1 << 20
        while data.count < maxBytes {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count > 0 {
                data.append(buffer, count: count)
                if let newlineIndex = data.firstIndex(of: 0x0A) {
                    return String(data: data[..<newlineIndex], encoding: .utf8)
                }
            } else if count == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
        if data.isEmpty { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func sendResponse(_ fd: Int32, _ response: String) {
        let data = Data(response.utf8)
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < data.count {
                let sent = send(fd, base.advanced(by: offset), data.count - offset, 0)
                if sent <= 0 {
                    if sent < 0 && errno == EINTR { continue }
                    return
                }
                offset += sent
            }
        }
    }

    private func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    private func encodeResponse(_ outcome: DaemonRenderOutcome) -> String {
        if outcome.ok {
            return "{\"ok\":true,\"rendered\":\(outcome.rendered),\"elapsed_ms\":\(outcome.elapsedMs)}\n"
        }
        let message = (outcome.error ?? "render_failed")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        return "{\"ok\":false,\"error\":\"\(message)\"}\n"
    }
}

@MainActor
public final class StebeExporterSceneDelegate: UIResponder, UIWindowSceneDelegate {
    private var phoneWindow: PhoneWindow?
    private let exporter = LiveLayerToHtmlFragmentExporter()
    private var pendingJobs: [ScreenRenderJob] = []
    private var compiledManifestData: Data?
    private let summaryCollector = ExportSummaryCollector()
    private let ioQueue = DispatchQueue(label: "stebe.exporter.io", qos: .userInitiated, attributes: .concurrent)
    private let ioGroup = DispatchGroup()
    private var outputDirectoryUrl: URL!
    private var runStartTime = Date()

    private var activeMountedStateGroupKey: String = ""
    private let envBox = LiveVariantEnvironmentBox()
    private var captureCollector = LiveCaptureCollectorBox()
    private var daemonServer: StebeDaemonServer?
    private var isDaemonMode = false

    public func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        StebeExporterJobRegistry.installComponentBoundsBridgeIfPresent()
        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.configureSceneHeadlessState()
        #endif
        guard let windowScene = scene as? UIWindowScene else {
            fputs("stebe-layer-exporter: expected UIWindowScene\n", stderr)
            exit(1)
        }

        UIView.setAnimationsEnabled(false)

        let window = PhoneWindow(windowScene: windowScene)
        let defaultProfile = RenderDeviceProfile.iphone17Pro
        IphoneSystemColourPalette.activeDisplayScale = CGFloat(defaultProfile.pixelScale)
        window.frame = CGRect(x: 0, y: 0, width: defaultProfile.logicalWidthPt, height: defaultProfile.logicalHeightPt)
        window.simulatedSafeAreaInsets = defaultProfile.safeAreaInsetsPt.uiEdgeInsets
        window.traitOverrides.userInterfaceIdiom = .phone
        window.traitOverrides.horizontalSizeClass = .compact
        window.traitOverrides.verticalSizeClass = .regular
        window.traitOverrides.displayScale = CGFloat(defaultProfile.pixelScale)
        window.traitOverrides.activeAppearance = .active
        window.traitOverrides.preferredContentSizeCategory = .large
        window.overrideUserInterfaceStyle = .light
        window.tintAdjustmentMode = .normal
        self.phoneWindow = window
        self.runStartTime = Date()

        if CommandLine.arguments.contains("--prewarm-stdin") {
            waitForPrewarmCommandInSceneAndExit()
            return
        }

        if let daemonConfig = DaemonLaunchConfig.parseArguments() {
            self.isDaemonMode = true
            startDaemon(config: daemonConfig)
            return
        }

        outputDirectoryUrl = resolveOutputDirectoryUrl()
        do {
            try FileManager.default.createDirectory(at: outputDirectoryUrl, withIntermediateDirectories: true)
        } catch {
            fputs("stebe-layer-exporter: failed to create output dir \(outputDirectoryUrl.path): \(error)\n", stderr)
            exit(1)
        }
        exporter.assetOutputDirectoryUrl = outputDirectoryUrl.appendingPathComponent("assets", isDirectory: true)

        reloadCatalogsFromEnvironment()
        self.pendingJobs = loadJobsFromRegistry()

        executeLoadedJobsAndExit()
    }

    private func waitForPrewarmCommandInSceneAndExit() {
        guard let line = readLine(strippingNewline: true) else {
            exit(0)
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let cmd = try? JSONDecoder().decode(PrewarmRenderCommand.self, from: data)
        else {
            fputs("stebe-layer-exporter: invalid --prewarm-stdin command JSON\n", stderr)
            exit(1)
        }
        guard let handle = dlopen(cmd.dylib_path, RTLD_NOW | RTLD_GLOBAL) else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown dlopen failure"
            fputs("stebe-layer-exporter: dlopen(\(cmd.dylib_path)) failed: \(reason)\n", stderr)
            exit(1)
        }
        guard let sym = dlsym(handle, "stebe_register_preview_app") else {
            let reason = dlerror().map { String(cString: $0) } ?? "missing symbol"
            fputs("stebe-layer-exporter: missing stebe_register_preview_app: \(reason)\n", stderr)
            exit(1)
        }
        typealias RegisterFn = @convention(c) () -> Void
        let register = unsafeBitCast(sym, to: RegisterFn.self)
        register()

        setenv("STEBE_EXPORT_OUTPUT_DIR", cmd.output_dir, 1)
        if let cp = cmd.copy_catalog_path, !cp.isEmpty {
            setenv("STEBE_COPY_CATALOG_PATH", cp, 1)
        } else {
            unsetenv("STEBE_COPY_CATALOG_PATH")
        }
        if let tp = cmd.token_catalog_path, !tp.isEmpty {
            setenv("STEBE_TOKEN_CATALOG_PATH", tp, 1)
        } else {
            unsetenv("STEBE_TOKEN_CATALOG_PATH")
        }
        if let only = cmd.only_screens, !only.isEmpty {
            setenv("STEBE_ONLY_SCREENS", only.joined(separator: ","), 1)
        } else {
            unsetenv("STEBE_ONLY_SCREENS")
        }
        if let app = cmd.appearances, !app.isEmpty {
            setenv("STEBE_STORYBOARD_APPEARANCES", app, 1)
        } else {
            unsetenv("STEBE_STORYBOARD_APPEARANCES")
        }
        if let dev = cmd.device, !dev.isEmpty {
            setenv("STEBE_STORYBOARD_DEVICE", dev, 1)
        } else {
            unsetenv("STEBE_STORYBOARD_DEVICE")
        }
        if let dt = cmd.dynamic_type, !dt.isEmpty {
            setenv("STEBE_DYNAMIC_TYPE", dt, 1)
        } else {
            unsetenv("STEBE_DYNAMIC_TYPE")
        }

        UIView.setAnimationsEnabled(false)
        self.outputDirectoryUrl = URL(fileURLWithPath: cmd.output_dir, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputDirectoryUrl, withIntermediateDirectories: true)
        } catch {
            fputs("stebe-layer-exporter: failed to create output dir \(outputDirectoryUrl.path): \(error)\n", stderr)
            exit(1)
        }
        exporter.assetOutputDirectoryUrl = outputDirectoryUrl.appendingPathComponent("assets", isDirectory: true)
        self.runStartTime = Date()
        reloadCatalogsFromEnvironment()
        self.pendingJobs = loadJobsFromRegistry()
        executeLoadedJobsAndExit()
    }

    private func reloadCatalogsFromEnvironment() {
        let env = ProcessInfo.processInfo.environment
        reloadCatalogs(
            copyCatalogPath: env["STEBE_COPY_CATALOG_PATH"],
            tokenCatalogPath: env["STEBE_TOKEN_CATALOG_PATH"]
        )
    }

    private func reloadCatalogs(copyCatalogPath: String?, tokenCatalogPath: String?) {
        StebeExporterJobRegistry.catalogReloadHook?(copyCatalogPath, tokenCatalogPath)
    }

    private func loadJobsFromRegistry() -> [ScreenRenderJob] {
        self.compiledManifestData = StebeExporterJobRegistry.compiledManifestProvider?()
        if let asyncProvider = StebeExporterJobRegistry.asyncRenderJobsProvider {
            var loadedJobs: [ScreenRenderJob]? = nil
            Task { @MainActor in
                loadedJobs = await asyncProvider()
            }
            let deadline = Date(timeIntervalSinceNow: 120)
            while loadedJobs == nil && Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
            }
            return loadedJobs ?? []
        } else if let planner = StebeExporterJobRegistry.sessionPlanner {
            guard let window = phoneWindow else { return [] }
            let plan = planner(window)
            self.compiledManifestData = plan.compiledManifestData
            return plan.renderJobs
        } else {
            return StebeExporterJobRegistry.renderJobsProvider?() ?? []
        }
    }

    private func executeLoadedJobsAndExit() {
        if pendingJobs.isEmpty {
            fputs("stebe-layer-exporter: no render jobs produced\n", stderr)
            exit(1)
        }

        let allScreenSiteIds = Set(pendingJobs.map { $0.screenSiteId })
        var filteredByOnlyScreens = false
        if let rawOnlyScreens = ProcessInfo.processInfo.environment["STEBE_ONLY_SCREENS"] {
            let requested = rawOnlyScreens
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !requested.isEmpty {
                let unknown = requested.filter { !allScreenSiteIds.contains($0) }
                if !unknown.isEmpty {
                    fputs("E_CAPTURE_FILTER_UNKNOWN: \(unknown.joined(separator: ", "))\n", stderr)
                    exit(1)
                }
                let allowed = Set(requested)
                self.pendingJobs = self.pendingJobs.filter { allowed.contains($0.screenSiteId) }
                filteredByOnlyScreens = true
            }
        }

        var shardFiltered = false
        if let shardSpec = ProcessInfo.processInfo.environment["STEBE_JOB_SHARD"],
           let slashIdx = shardSpec.firstIndex(of: "/"),
           let shardIdx = Int(shardSpec[..<slashIdx]),
           let shardCount = Int(shardSpec[shardSpec.index(after: slashIdx)...]),
           shardCount > 1, shardIdx >= 0, shardIdx < shardCount
        {
            var filtered: [ScreenRenderJob] = []
            for (idx, job) in pendingJobs.enumerated() where idx % shardCount == shardIdx {
                filtered.append(job)
            }
            self.pendingJobs = filtered
            shardFiltered = true
        }

        if pendingJobs.isEmpty {
            fputs("stebe-layer-exporter: no render jobs matched filter\n", stderr)
            exit(1)
        }

        let summaries = runJobsAndWaitForIO()
        let mergeManifest = filteredByOnlyScreens && !shardFiltered
        finishRunAndExit(summaries: summaries, allScreenSiteIds: allScreenSiteIds, mergeExistingManifest: mergeManifest)
    }

    private func runJobsAndWaitForIO() -> [ExportedScreenArtifactSummary] {
        summaryCollector.reset()
        runAllJobsSynchronously()
        ioGroup.wait()
        return summaryCollector.orderedSummaries()
    }

    private func resolveOutputDirectoryUrl() -> URL {
        let env = ProcessInfo.processInfo.environment
        if let explicit = env["STEBE_EXPORT_OUTPUT_DIR"], !explicit.isEmpty {
            return URL(fileURLWithPath: explicit, isDirectory: true)
        }
        let args = CommandLine.arguments
        if let flagIdx = args.firstIndex(of: "--output-dir"), flagIdx + 1 < args.count {
            return URL(fileURLWithPath: args[flagIdx + 1], isDirectory: true)
        }
        return URL(fileURLWithPath: StebeExporterJobRegistry.defaultOutputDirectoryPath, isDirectory: true)
    }

    private func applyWindowVariantTraits(_ job: ScreenRenderJob, on window: PhoneWindow) {
        let profile = job.deviceProfile
        IphoneSystemColourPalette.activeDisplayScale = CGFloat(profile.pixelScale)

        window.frame = CGRect(x: 0, y: 0, width: profile.logicalWidthPt, height: profile.logicalHeightPt)
        // The window supplies the device insets to the whole hierarchy.
        // Adding them again on the hosting controller also moves native bars.
        window.simulatedSafeAreaInsets = profile.safeAreaInsetsPt.uiEdgeInsets
        window.traitOverrides.userInterfaceIdiom = .phone
        window.traitOverrides.horizontalSizeClass = .compact
        window.traitOverrides.verticalSizeClass = .regular
        window.traitOverrides.displayScale = CGFloat(profile.pixelScale)
        window.traitOverrides.activeAppearance = .active
        window.traitOverrides.preferredContentSizeCategory = job.dynamicTypePreset.uiContentSizeCategory
        window.traitOverrides.userInterfaceStyle = job.appearance.uiInterfaceStyle
        window.overrideUserInterfaceStyle = job.appearance.uiInterfaceStyle
        window.tintAdjustmentMode = .normal
        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.applyAppKitAppearance(isDark: job.appearance == .dark)
        #endif

        envBox.dynamicTypeSize = job.dynamicTypePreset.swiftUiDynamicTypeSize
        envBox.colorScheme = job.appearance == .dark ? .dark : .light

        if let hc = window.rootViewController {
            hc.view.frame = window.bounds
            propagateAppearanceTraitsRecursively(from: hc, style: job.appearance.uiInterfaceStyle, contentSize: job.dynamicTypePreset.uiContentSizeCategory)
        }
        for otherWindow in window.windowScene?.windows ?? [] where otherWindow !== window && !otherWindow.isHidden {
            otherWindow.overrideUserInterfaceStyle = job.appearance.uiInterfaceStyle
            otherWindow.traitOverrides.userInterfaceStyle = job.appearance.uiInterfaceStyle
            otherWindow.traitOverrides.preferredContentSizeCategory = job.dynamicTypePreset.uiContentSizeCategory
            if let rootVC = otherWindow.rootViewController {
                propagateAppearanceTraitsRecursively(from: rootVC, style: job.appearance.uiInterfaceStyle, contentSize: job.dynamicTypePreset.uiContentSizeCategory)
            }
        }
    }

    private func propagateAppearanceTraitsRecursively(
        from vc: UIViewController,
        style: UIUserInterfaceStyle,
        contentSize: UIContentSizeCategory
    ) {
        vc.overrideUserInterfaceStyle = style
        vc.traitOverrides.userInterfaceStyle = style
        vc.traitOverrides.preferredContentSizeCategory = contentSize
        vc.presentationController?.traitOverrides.userInterfaceStyle = style
        vc.viewIfLoaded?.overrideUserInterfaceStyle = style
        vc.viewIfLoaded?.setNeedsLayout()
        for child in vc.children {
            propagateAppearanceTraitsRecursively(from: child, style: style, contentSize: contentSize)
        }
        if let presented = vc.presentedViewController {
            propagateAppearanceTraitsRecursively(from: presented, style: style, contentSize: contentSize)
        }
    }

    private func navigationBarHeightSignature(in root: UIView) -> String {
        var parts: [String] = []
        func walk(_ v: UIView) {
            if let navBar = v as? UINavigationBar {
                parts.append(String(format: "%.1f:%.1f", navBar.frame.origin.y, navBar.frame.size.height))
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(root)
        return parts.joined(separator: "|")
    }

    private func settleHierarchyLayout(on window: PhoneWindow, duration: TimeInterval) {
        window.setNeedsLayout()
        window.layoutIfNeeded()
        CATransaction.flush()
        if duration > 0 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
        }
        window.layoutIfNeeded()
        var cur = window.rootViewController
        while let presented = cur?.presentedViewController {
            presented.view.setNeedsLayout()
            presented.view.layoutIfNeeded()
            cur = presented
        }
        for otherWindow in window.windowScene?.windows ?? [] where otherWindow !== window && !otherWindow.isHidden {
            otherWindow.setNeedsLayout()
            otherWindow.layoutIfNeeded()
            var otherCur = otherWindow.rootViewController
            while let presented = otherCur?.presentedViewController {
                presented.view.setNeedsLayout()
                presented.view.layoutIfNeeded()
                otherCur = presented
            }
        }
        CATransaction.flush()
        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.hideAllAppKitWindows()
        #endif
    }

    private func hasActiveModalPresentation(on window: PhoneWindow) -> Bool {
        if window.rootViewController?.presentedViewController != nil {
            return true
        }
        for otherWindow in window.windowScene?.windows ?? [] where otherWindow !== window && !otherWindow.isHidden {
            let cls = String(describing: type(of: otherWindow))
            if cls.contains("RemoteKeyboard") || cls.contains("TextEffects") { continue }
            if otherWindow.rootViewController != nil && otherWindow.alpha > 0.01 {
                return true
            }
        }
        return false
    }

    // A parent sheet can mount before its child. Waiting for the first
    // presentation would capture the parent and audit the child later.
    private func readySheetDepth(on window: PhoneWindow) -> Int {
        var depth = 0
        var controller = window.rootViewController
        while let child = controller?.presentedViewController,
              !child.isBeingPresented, !child.isBeingDismissed,
              let view = child.viewIfLoaded, view.window != nil, !view.bounds.isEmpty {
            depth += 1
            controller = child
        }
        return depth
    }

    private func runAllJobsSynchronously() {
        guard let window = phoneWindow else {
            fputs("stebe-layer-exporter: PhoneWindow unexpectedly nil\n", stderr)
            exit(1)
        }

        for (jobIndex, job) in pendingJobs.enumerated() {
            autoreleasepool {
                let expectsModal = job.expectsModalPresentation
                    || job.screenSiteId.contains(".sheet.")
                    || job.screenSiteId.contains(".alert.")
                    || job.afterMountHook != nil
                    || job.settleDelaySeconds >= 0.15
                let stateGroupKey = job.nativeOnly
                    ? "\(job.scenarioId)|\(job.screenSiteId)|\(job.stateId)|\(job.appearance.rawValue)"
                    : "\(job.scenarioId)|\(job.screenSiteId)|\(job.stateId)"
                let needsFreshMount = (stateGroupKey != activeMountedStateGroupKey) || (window.rootViewController == nil)

                if needsFreshMount {
                    let hadPresentedRoot = window.rootViewController?.presentedViewController != nil
                    var hadOtherPresentedWindow = false
                    if let rootVC = window.rootViewController {
                        rootVC.dismiss(animated: false)
                    }
                    for otherWindow in window.windowScene?.windows ?? [] where otherWindow !== window && !otherWindow.isHidden {
                        let cls = String(describing: type(of: otherWindow))
                        if cls.contains("RemoteKeyboard") || cls.contains("TextEffects") { continue }
                        if otherWindow.rootViewController?.presentedViewController != nil {
                            hadOtherPresentedWindow = true
                        }
                        otherWindow.rootViewController?.dismiss(animated: false)
                    }
                    CATransaction.flush()
                    if hadPresentedRoot || hadOtherPresentedWindow {
                        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.004))
                    }
                    window.rootViewController = nil
                    #if !targetEnvironment(simulator)
                    InvisibleCatalystHost.resetIsolatedAppStorageDefaults()
                    #endif
                    let clearDeadline = Date(timeIntervalSinceNow: 0.35)
                    while hasActiveModalPresentation(on: window) && Date() < clearDeadline {
                        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
                    }

                    applyWindowVariantTraits(job, on: window)
                    captureCollector = LiveCaptureCollectorBox()
                    let wrappedRoot = LiveVariantEnvironmentHost(
                        box: envBox,
                        collector: captureCollector,
                        content: job.viewBuilder()
                    )
                    let hostingController = UIHostingController(rootView: wrappedRoot)
                    hostingController.view.frame = window.bounds
                    hostingController.view.backgroundColor = .clear
                    window.rootViewController = hostingController
                    window.makeKeyAndVisible()
                    settleHierarchyLayout(on: window, duration: (expectsModal || !job.nativeOnly) ? 0.030 : 0.008)
                    if expectsModal {
                        // Deterministically wait for UIKit NavigationStack large-title / UIScrollView inset layout to stabilize
                        // before presenting alerts/sheets so prewarmed and one-shot captures match 100% identically.
                        var prevNavSig = navigationBarHeightSignature(in: window)
                        var stableTicks = 0
                        let stabilizeDeadline = Date(timeIntervalSinceNow: 0.15)
                        while stableTicks < 2 && Date() < stabilizeDeadline {
                            settleHierarchyLayout(on: window, duration: 0.012)
                            let curNavSig = navigationBarHeightSignature(in: window)
                            if curNavSig == prevNavSig && !curNavSig.isEmpty {
                                stableTicks += 1
                            } else {
                                prevNavSig = curNavSig
                                stableTicks = 0
                            }
                        }
                    }

                    if let hook = job.afterMountHook {
                        hook(window)
                    }
                    activeMountedStateGroupKey = stateGroupKey
                    if job.nativeOnly && job.expectedSheetDepth > 0 {
                        let deadline = Date(timeIntervalSinceNow: max(1, job.settleDelaySeconds))
                        while readySheetDepth(on: window) < job.expectedSheetDepth && Date() < deadline {
                            settleHierarchyLayout(on: window, duration: 0.008)
                        }
                        guard readySheetDepth(on: window) == job.expectedSheetDepth else {
                            fputs("E_CAPTURE_PRESENTATION: \(job.screenSiteId) expected \(job.expectedSheetDepth) sheets, observed \(readySheetDepth(on: window))\n", stderr)
                            exit(1)
                        }
                        applyWindowVariantTraits(job, on: window)
                        settleHierarchyLayout(on: window, duration: 0.018)
                    } else if job.nativeOnly && expectsModal {
                        let deadline = Date(timeIntervalSinceNow: max(0.60, job.settleDelaySeconds))
                        while !hasActiveModalPresentation(on: window) && Date() < deadline {
                            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
                        }
                        if job.expectsModalPresentation && !hasActiveModalPresentation(on: window) {
                            fputs("E_CAPTURE_PRESENTATION: \(job.screenSiteId) expected active modal/alert presentation, observed none\n", stderr)
                            exit(1)
                        }
                        applyWindowVariantTraits(job, on: window)
                        settleHierarchyLayout(on: window, duration: 0.018)
                    } else if job.nativeOnly {
                        settleHierarchyLayout(on: window, duration: min(0.012, max(0.004, job.settleDelaySeconds)))
                    } else {
                        settleHierarchyLayout(on: window, duration: max(0.02, job.settleDelaySeconds))
                    }
                } else {
                    applyWindowVariantTraits(job, on: window)
                    settleHierarchyLayout(on: window, duration: job.nativeOnly ? 0.008 : 0.022)
                }

                let result = exporter.export(
                    window: window,
                    job: job,
                    expectedSourceTexts: [],
                    collector: captureCollector
                )
                writeArtifacts(result: result, job: job, jobIndex: jobIndex)
            }
        }

        if window.rootViewController?.presentedViewController != nil {
            window.rootViewController?.dismiss(animated: false)
        }
        window.rootViewController = nil
    }

    // A branch starts from a fresh isolated provider, never from another
    // branch's changes. Only controls present and enabled in both mounts qualify.
    private func explore(_ job: ScreenRenderJob, boxes: inout ProtoRenderedScreenElementBoxes) {
        guard ProcessInfo.processInfo.environment["STEBE_EXPLORE"] == "1",
              job.scenarioId == "preview", let window = phoneWindow else { return }
        var records: [String: Set<String>] = [:]
        for index in boxes.elements.indices {
            let item = boxes.elements[index]
            guard item.is_interactive, item.scroll_step_index == 0, !item.control_id.isEmpty,
                  records[item.control_id, default: []].count < 2,
                  records[item.control_id, default: []].insert(item.record_id).inserted else { continue }
            autoreleasepool {
                let world = loadJobsFromRegistry()
                guard let fresh = world.first(where: { $0.artifactStem == job.artifactStem }) else { return }
                window.rootViewController?.dismiss(animated: false)
                window.rootViewController = nil
                PreviewDispatch.perform = nil
                PreviewDispatch.target = (item.control_id, item.record_id)
                defer {
                    PreviewDispatch.target = nil
                    PreviewDispatch.perform = nil
                    PreviewDispatch.visible = nil
                }
                let host = LiveVariantEnvironmentHost(box: envBox, collector: LiveCaptureCollectorBox(), content: fresh.viewBuilder())
                window.rootViewController = UIHostingController(rootView: host)
                window.makeKeyAndVisible()
                settleHierarchyLayout(on: window, duration: 0.045)
                guard let invoke = PreviewDispatch.perform else { return }
                UIView.performWithoutAnimation { invoke() }
                let queued = StebeExporterJobRegistry.previewIdle?() == false
                let deadline = Date(timeIntervalSinceNow: 5)
                while StebeExporterJobRegistry.previewIdle?() == false && Date() < deadline {
                    settleHierarchyLayout(on: window, duration: 0.02)
                }
                guard StebeExporterJobRegistry.previewIdle?() != false else {
                    fputs("E_CAPTURE_ACTION: preview store did not settle\n", stderr)
                    exit(1)
                }
                if queued {
                    // Read the committed world from the identical isolated provider.
                    // SwiftUI can coalesce invalidations inside the export run loop.
                    // Navigation actions keep their mounted stack and selection.
                    PreviewDispatch.target = nil
                    window.rootViewController = nil
                    PreviewDispatch.visible = [:]
                    let updated = LiveVariantEnvironmentHost(box: envBox, collector: LiveCaptureCollectorBox(), content: fresh.viewBuilder())
                    window.rootViewController = UIHostingController(rootView: updated)
                    window.makeKeyAndVisible()
                    boxes.elements[index].reprojected = true
                }
                settleHierarchyLayout(on: window, duration: queued ? 0.05 : 0.35)
                settleHierarchyLayout(on: window, duration: 0.08)
                let name = "\(job.artifactStem).action-\(index).png"
                guard let shot = exporter.compositeNativeWindowsImage(primaryWindow: window, scale: CGFloat(job.deviceProfile.pixelScale)),
                      let data = shot.pngData() else { return }
                do {
                    try data.write(to: outputDirectoryUrl.appendingPathComponent(name), options: .atomic)
                    boxes.elements[index].action_preview = name
                    if queued {
                        // One newly offered local command can be followed without
                        // inventing a route or identifying it by its English label.
                        let priorSites = Set(boxes.elements.map(\.control_id))
                        let offered = (PreviewDispatch.visible ?? [:]).filter {
                            !priorSites.contains($0.key) && StebeExporterJobRegistry.actionTitles[$0.key] != nil
                        }
                        PreviewDispatch.visible = nil
                        var related: [ActionProjection] = []
                        for destination in world where destination.screenSiteId != job.screenSiteId &&
                            StebeExporterJobRegistry.tabSites.contains(destination.screenSiteId) &&
                            destination.appearance == job.appearance && destination.scenarioId == job.scenarioId {
                            window.rootViewController = nil
                            let next = LiveVariantEnvironmentHost(box: envBox, collector: LiveCaptureCollectorBox(), content: destination.viewBuilder())
                            window.rootViewController = UIHostingController(rootView: next)
                            window.makeKeyAndVisible()
                            settleHierarchyLayout(on: window, duration: 0.06)
                            let file = "\(job.artifactStem).action-\(index)-\(related.count).png"
                            guard let image = exporter.compositeNativeWindowsImage(primaryWindow: window, scale: CGFloat(job.deviceProfile.pixelScale)),
                                  let png = image.pngData() else { continue }
                            try png.write(to: outputDirectoryUrl.appendingPathComponent(file), options: .atomic)
                            related.append(ActionProjection(site: destination.screenSiteId, image: file))
                        }
                        boxes.elements[index].related_previews = related
                        if offered.count == 1, let (key, _) = offered.first {
                            window.rootViewController = nil
                            PreviewDispatch.target = (key, "")
                            PreviewDispatch.perform = nil
                            @MainActor func mount() {
                                let view = LiveVariantEnvironmentHost(box: envBox, collector: LiveCaptureCollectorBox(), content: fresh.viewBuilder())
                                window.rootViewController = UIHostingController(rootView: view)
                                window.makeKeyAndVisible()
                                settleHierarchyLayout(on: window, duration: 0.06)
                            }
                            mount()
                            guard let follow = PreviewDispatch.perform else { return }
                            follow()
                            let limit = Date(timeIntervalSinceNow: 5)
                            while StebeExporterJobRegistry.previewIdle?() == false && Date() < limit {
                                settleHierarchyLayout(on: window, duration: 0.02)
                            }
                            guard StebeExporterJobRegistry.previewIdle?() == true else { return }
                            window.rootViewController = nil
                            mount()
                            let file = "\(job.artifactStem).action-\(index)-next.png"
                            if let image = exporter.compositeNativeWindowsImage(primaryWindow: window, scale: CGFloat(job.deviceProfile.pixelScale)),
                               let png = image.pngData() {
                                try png.write(to: outputDirectoryUrl.appendingPathComponent(file), options: .atomic)
                                boxes.elements[index].follow_up_name = StebeExporterJobRegistry.actionTitles[key]
                                boxes.elements[index].follow_up_image = file
                            }
                        }
                    }
                } catch {
                    fputs("E_CAPTURE_ACTION: \(error)\n", stderr)
                    exit(1)
                }
            }
        }
        activeMountedStateGroupKey = ""
    }

    private func writeArtifacts(result: ExportedScreenFragmentResult, job: ScreenRenderJob, jobIndex: Int) {
        let stem = job.artifactStem
        let htmlFilename = "\(stem).fragment.html"
        let jsonFilename = "\(stem).element_boxes.json"
        let pngFilename = "\(stem).reference.png"
        let thumbnailFilename = "\(stem).thumbnail.png"

        let outDir = outputDirectoryUrl!
        let htmlUrl = outDir.appendingPathComponent(htmlFilename)
        let jsonUrl = outDir.appendingPathComponent(jsonFilename)
        let pngUrl = outDir.appendingPathComponent(pngFilename)

        let writeHtml = !job.nativeOnly && !result.fragmentHtml.isEmpty
        let fragmentHtml = result.fragmentHtml
        var measured = result.elementBoxes
        explore(job, boxes: &measured)
        let elementBoxes = measured
        let preEncodedPng = result.referencePngData
        let cgImage = result.referenceImage?.cgImage
        let imageScale = result.referenceImage?.scale ?? 2.0
        let extraImages: [(filename: String, cgImage: CGImage, scale: CGFloat)] = result.extraPngImages.compactMap { item in
            guard let cg = item.image.cgImage else { return nil }
            return (item.filename, cg, item.image.scale)
        }
        let existingHash = result.contentHash
        let missingExpectedTexts = result.missingExpectedTexts
        let vectorTextCount = result.vectorTextCount
        let vectorPathCount = result.vectorPathCount
        let gpuFallbackSliceCount = result.gpuFallbackSliceCount
        let exportDurationMs = result.exportDurationMs
        let screenSiteId = job.screenSiteId
        let stateId = job.stateId
        let deviceProfile = job.deviceProfile
        let appearanceRaw = job.appearance.rawValue
        let dynamicTypeRaw = job.dynamicTypePreset.rawValue
        let scenarioId = job.scenarioId

        let collector = summaryCollector
        ioGroup.enter()
        ioQueue.async { [ioGroup] in
            defer { ioGroup.leave() }
            do {
                if writeHtml {
                    try Data(fragmentHtml.utf8).write(to: htmlUrl, options: .atomic)
                }

                let pngData: Data?
                if let preEncodedPng {
                    pngData = preEncodedPng
                } else if let cgImage {
                    pngData = directPNGData(from: cgImage)
                        ?? UIImage(cgImage: cgImage, scale: imageScale, orientation: .up).pngData()
                } else {
                    pngData = nil
                }

                if let pngData {
                    try pngData.write(to: pngUrl, options: .atomic)
                    guard let source = cgImage ?? UIImage(data: pngData)?.cgImage else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try thumbnailPNG(source).write(to: outDir.appendingPathComponent(thumbnailFilename), options: .atomic)
                }

                for extra in extraImages {
                    let extraUrl = outDir.appendingPathComponent(extra.filename)
                    if let extraData = directPNGData(from: extra.cgImage)
                        ?? UIImage(cgImage: extra.cgImage, scale: extra.scale, orientation: .up).pngData()
                    {
                        try extraData.write(to: extraUrl, options: .atomic)
                    }
                }

                let contentHash: String
                if !existingHash.isEmpty {
                    contentHash = existingHash
                } else {
                    let hashInput = pngData ?? Data(stem.utf8)
                    contentHash = sha256Hex(hashInput)
                }

                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let jsonData = try encoder.encode(elementBoxes)
                try jsonData.write(to: jsonUrl, options: .atomic)
                let elementBoxesSha256 = sha256Hex(jsonData)

                let summary = ExportedScreenArtifactSummary(
                    screen_site_id: screenSiteId,
                    state_id: stateId,
                    device_profile_id: deviceProfile.profileId,
                    device_profile: deviceProfile,
                    appearance: appearanceRaw,
                    dynamic_type_size: dynamicTypeRaw,
                    scenario_id: scenarioId,
                    fragment_html_path: writeHtml ? htmlFilename : "",
                    element_boxes_json_path: jsonFilename,
                    reference_png_path: pngData != nil ? pngFilename : "",
                    thumbnail_png_path: pngData != nil ? thumbnailFilename : "",
                    missing_expected_texts: missingExpectedTexts,
                    content_hash: contentHash,
                    elementBoxesSha256: elementBoxesSha256,
                    html_byte_count: writeHtml ? fragmentHtml.utf8.count : 0,
                    element_box_count: elementBoxes.elements.count,
                    vector_text_count: vectorTextCount,
                    vector_path_count: vectorPathCount,
                    gpu_fallback_slice_count: gpuFallbackSliceCount,
                    export_duration_ms: exportDurationMs
                )
                collector.append(index: jobIndex, summary: summary)
            } catch {
                fputs("stebe-layer-exporter: failed writing artifacts for \(stem): \(error)\n", stderr)
                exit(1)
            }
        }
    }

    private func writeManifest(
        renderedSummaries: [ExportedScreenArtifactSummary],
        allScreenSiteIds: Set<String>,
        mergeExisting: Bool
    ) throws {
        let manifestFilename = ProcessInfo.processInfo.environment["STEBE_MANIFEST_FILENAME"] ?? "render_manifest.json"
        let manifestUrl = outputDirectoryUrl.appendingPathComponent(manifestFilename)
        let entriesToWrite: [ExportedScreenArtifactSummary]
        if mergeExisting {
            let data = try Data(contentsOf: manifestUrl)
            let existing = try JSONDecoder().decode([ExportedScreenArtifactSummary].self, from: data)
            var renderedByKey: [ManifestEntryKey: ExportedScreenArtifactSummary] = [:]
            for summary in renderedSummaries {
                renderedByKey[ManifestEntryKey(summary)] = summary
            }
            var merged: [ExportedScreenArtifactSummary] = []
            var seenKeys = Set<ManifestEntryKey>()
            var replacedKeys = Set<ManifestEntryKey>()
            for entry in existing {
                guard allScreenSiteIds.contains(entry.screen_site_id) else { continue }
                let key = ManifestEntryKey(entry)
                if let replacement = renderedByKey[key] {
                    if replacedKeys.insert(key).inserted {
                        merged.append(replacement)
                    }
                } else if seenKeys.insert(key).inserted {
                    merged.append(entry)
                }
            }
            for summary in renderedSummaries {
                let key = ManifestEntryKey(summary)
                if replacedKeys.insert(key).inserted {
                    merged.append(summary)
                }
            }
            entriesToWrite = merged
        } else {
            entriesToWrite = renderedSummaries
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(entriesToWrite)
        try data.write(to: manifestUrl, options: .atomic)
    }

    private func finishRunAndExit(
        summaries: [ExportedScreenArtifactSummary],
        allScreenSiteIds: Set<String>,
        mergeExistingManifest: Bool
    ) {
        if let manifestData = compiledManifestData {
            let compiledManifestUrl = outputDirectoryUrl.appendingPathComponent("derived_runtime_manifest.json")
            do {
                try manifestData.write(to: compiledManifestUrl, options: .atomic)
            } catch {
                fputs("stebe-layer-exporter: failed writing derived_runtime_manifest.json: \(error)\n", stderr)
                exit(1)
            }
        }

        do {
            try writeManifest(
                renderedSummaries: summaries,
                allScreenSiteIds: allScreenSiteIds,
                mergeExisting: mergeExistingManifest
            )
        } catch {
            fputs("stebe-layer-exporter: failed writing render_manifest.json: \(error)\n", stderr)
            exit(1)
        }

        let totalMs = Int(Date().timeIntervalSince(runStartTime) * 1000)
        print("stebe-layer-exporter: exported \(summaries.count) screen(s) to \(outputDirectoryUrl.path) in \(totalMs)ms")
        #if targetEnvironment(simulator)
        let doneUrl = outputDirectoryUrl.appendingPathComponent("_stebe_export_done")
        try? Data("ok\n".utf8).write(to: doneUrl, options: .atomic)
        #endif
        exit(0)
    }

    // MARK: - Resident warm daemon

    private func startDaemon(config: DaemonLaunchConfig) {
        do {
            let server = try StebeDaemonServer(
                endpointPath: config.endpointPath,
                hostHash: config.hostHash,
                delegate: self
            )
            self.daemonServer = server
            server.start()
        } catch {
            fputs("stebe-layer-exporter: failed to start daemon: \(error)\n", stderr)
            exit(1)
        }
    }

    private func teardownMountedHierarchy() {
        guard let window = phoneWindow else { return }
        let hadPresentedRoot = window.rootViewController?.presentedViewController != nil
        var hadOtherPresentedWindow = false
        if let rootVC = window.rootViewController {
            rootVC.dismiss(animated: false)
        }
        for otherWindow in window.windowScene?.windows ?? [] where otherWindow !== window && !otherWindow.isHidden {
            let cls = String(describing: type(of: otherWindow))
            if cls.contains("RemoteKeyboard") || cls.contains("TextEffects") { continue }
            if otherWindow.rootViewController?.presentedViewController != nil {
                hadOtherPresentedWindow = true
            }
            otherWindow.rootViewController?.dismiss(animated: false)
        }
        CATransaction.flush()
        if hadPresentedRoot || hadOtherPresentedWindow {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.004))
        }
        window.rootViewController = nil
        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.resetIsolatedAppStorageDefaults()
        #endif
        let clearDeadline = Date(timeIntervalSinceNow: 0.35)
        while hasActiveModalPresentation(on: window) && Date() < clearDeadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
        }
        captureCollector = LiveCaptureCollectorBox()
        activeMountedStateGroupKey = ""
    }

    private func knownDeviceProfile(profileId: String) -> RenderDeviceProfile? {
        let profiles: [RenderDeviceProfile] = [
            .iphone17Pro, .iphone12Mini, .iphone13Mini, .iphoneSe3rdGen, .componentSpecimen
        ]
        return profiles.first { $0.profileId == profileId }
    }

    private func retarget(
        _ job: ScreenRenderJob,
        appearance: RenderAppearanceMode? = nil,
        deviceProfile: RenderDeviceProfile? = nil,
        dynamicTypePreset: RenderDynamicTypePreset? = nil
    ) -> ScreenRenderJob {
        ScreenRenderJob(
            screenSiteId: job.screenSiteId,
            stateId: job.stateId,
            scenarioId: job.scenarioId,
            deviceProfile: deviceProfile ?? job.deviceProfile,
            appearance: appearance ?? job.appearance,
            dynamicTypePreset: dynamicTypePreset ?? job.dynamicTypePreset,
            settleDelaySeconds: job.settleDelaySeconds,
            captureReferencePng: job.captureReferencePng,
            nativeOnly: job.nativeOnly,
            expectedTextCount: job.expectedTextCount,
            expectedSheetDepth: job.expectedSheetDepth,
            expectsModalPresentation: job.expectsModalPresentation,
            viewBuilder: job.viewBuilder,
            afterMountHook: job.afterMountHook
        )
    }

    private func loadJobsFromRegistryAsync() async -> [ScreenRenderJob] {
        self.compiledManifestData = StebeExporterJobRegistry.compiledManifestProvider?()
        if let asyncProvider = StebeExporterJobRegistry.asyncRenderJobsProvider {
            return await asyncProvider()
        } else if let planner = StebeExporterJobRegistry.sessionPlanner {
            guard let window = phoneWindow else { return [] }
            let plan = planner(window)
            self.compiledManifestData = plan.compiledManifestData
            return plan.renderJobs
        } else {
            return StebeExporterJobRegistry.renderJobsProvider?() ?? []
        }
    }

    fileprivate func handleDaemonRequest(_ request: DaemonRenderRequest) async -> DaemonRenderOutcome {
        let startedAt = Date()
        guard let outputDir = request.output_dir, !outputDir.isEmpty else {
            return .failure("missing_output_dir")
        }
        let outUrl = URL(fileURLWithPath: outputDir, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outUrl, withIntermediateDirectories: true)
        } catch {
            return .failure("output_dir_create_failed")
        }
        self.outputDirectoryUrl = outUrl
        self.exporter.assetOutputDirectoryUrl = outUrl.appendingPathComponent("assets", isDirectory: true)
        self.runStartTime = startedAt
        teardownMountedHierarchy()
        summaryCollector.reset()
        reloadCatalogs(
            copyCatalogPath: request.copy_catalog_path,
            tokenCatalogPath: request.token_catalog_path
        )

        var builtJobs = await loadJobsFromRegistryAsync()
        if builtJobs.isEmpty {
            return .failure("no_render_jobs")
        }
        let allScreenSiteIds = Set(builtJobs.map { $0.screenSiteId })

        if let appearanceValues = request.appearances, !appearanceValues.isEmpty {
            var desired: [RenderAppearanceMode] = []
            for raw in appearanceValues {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard let mode = RenderAppearanceMode(rawValue: trimmed) else {
                    return .failure("unknown_appearance:\(raw)")
                }
                if !desired.contains(mode) { desired.append(mode) }
            }
            let allowed = Set(desired)
            var filtered = builtJobs.filter { allowed.contains($0.appearance) }
            for mode in desired where !builtJobs.contains(where: { $0.appearance == mode }) {
                var seenBase = Set<String>()
                for job in builtJobs {
                    let baseKey = "\(job.scenarioId)|\(job.screenSiteId)|\(job.stateId)|\(job.deviceProfile.profileId)|\(job.dynamicTypePreset.rawValue)"
                    if seenBase.insert(baseKey).inserted {
                        filtered.append(retarget(job, appearance: mode))
                    }
                }
            }
            builtJobs = filtered
        }

        if let deviceRaw = request.device?.trimmingCharacters(in: .whitespacesAndNewlines), !deviceRaw.isEmpty {
            guard let profile = knownDeviceProfile(profileId: deviceRaw) else {
                return .failure("unknown_device:\(deviceRaw)")
            }
            builtJobs = builtJobs.map { retarget($0, deviceProfile: profile) }
        }

        if let dynamicTypeRaw = request.dynamic_type?.trimmingCharacters(in: .whitespacesAndNewlines), !dynamicTypeRaw.isEmpty {
            let normalized = dynamicTypeRaw.lowercased()
            let preset: RenderDynamicTypePreset
            if normalized == "large" {
                preset = .default
            } else if let parsed = RenderDynamicTypePreset(rawValue: normalized) {
                preset = parsed
            } else {
                return .failure("unknown_dynamic_type:\(dynamicTypeRaw)")
            }
            builtJobs = builtJobs.map { retarget($0, dynamicTypePreset: preset) }
        }

        var filteredByOnlyScreens = false
        if let onlyScreens = request.only_screens, !onlyScreens.isEmpty {
            let requested = onlyScreens
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !requested.isEmpty {
                let unknown = requested.filter { !allScreenSiteIds.contains($0) }
                if !unknown.isEmpty {
                    return .failure("unknown_screen:\(unknown.joined(separator: ","))")
                }
                let allowed = Set(requested)
                builtJobs = builtJobs.filter { allowed.contains($0.screenSiteId) }
                filteredByOnlyScreens = true
            }
        }

        if builtJobs.isEmpty {
            return .failure("no_matching_jobs")
        }
        self.pendingJobs = builtJobs
        let summaries = runJobsAndWaitForIO()

        if let manifestData = compiledManifestData {
            let compiledManifestUrl = outUrl.appendingPathComponent("derived_runtime_manifest.json")
            do {
                try manifestData.write(to: compiledManifestUrl, options: .atomic)
            } catch {
                return .failure("derived_manifest_write_failed")
            }
        }
        do {
            try writeManifest(
                renderedSummaries: summaries,
                allScreenSiteIds: allScreenSiteIds,
                mergeExisting: filteredByOnlyScreens
            )
        } catch {
            return .failure("manifest_write_failed")
        }
        let elapsedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        return DaemonRenderOutcome(ok: true, rendered: summaries.count, elapsedMs: elapsedMs, error: nil)
    }
}

public final class StebeExporterApplicationDelegate: UIResponder, UIApplicationDelegate {
    public func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = StebeExporterSceneDelegate.self
        return configuration
    }
}

public enum StebeExporterLauncher {
    public static func runPrewarmedShell() -> Never {
        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.configureHeadlessRuntime()
        IphoneSystemColourPalette.install(displayScale: 3.0)
        #endif

        UIApplicationMain(
            CommandLine.argc,
            CommandLine.unsafeArgv,
            nil,
            NSStringFromClass(StebeExporterApplicationDelegate.self)
        )
        exit(0)
    }

    public static func runHeadlessSession(
        defaultOutputDirectoryPath: String? = nil,
        sessionPlanner: @escaping @MainActor (UIWindow) -> ExporterSessionPlan
    ) -> Never {
        if let defaultOutputDirectoryPath {
            StebeExporterJobRegistry.defaultOutputDirectoryPath = defaultOutputDirectoryPath
        }
        StebeExporterJobRegistry.sessionPlanner = sessionPlanner

        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.configureHeadlessRuntime()
        IphoneSystemColourPalette.install(displayScale: 3.0)
        #endif

        UIApplicationMain(
            CommandLine.argc,
            CommandLine.unsafeArgv,
            nil,
            NSStringFromClass(StebeExporterApplicationDelegate.self)
        )
        exit(0)
    }

    public static func runHeadlessExport(
        defaultOutputDirectoryPath: String? = nil,
        compiledManifestProvider: (@MainActor () -> Data?)? = nil,
        jobsProvider: @escaping @MainActor () -> [ScreenRenderJob]
    ) -> Never {
        if let defaultOutputDirectoryPath {
            StebeExporterJobRegistry.defaultOutputDirectoryPath = defaultOutputDirectoryPath
        }
        StebeExporterJobRegistry.compiledManifestProvider = compiledManifestProvider
        StebeExporterJobRegistry.renderJobsProvider = jobsProvider
        StebeExporterJobRegistry.asyncRenderJobsProvider = nil

        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.configureHeadlessRuntime()
        IphoneSystemColourPalette.install(displayScale: 3.0)
        #endif

        UIApplicationMain(
            CommandLine.argc,
            CommandLine.unsafeArgv,
            nil,
            NSStringFromClass(StebeExporterApplicationDelegate.self)
        )
        exit(0)
    }

    public static func runHeadlessExportAsync(
        defaultOutputDirectoryPath: String? = nil,
        compiledManifestProvider: (@MainActor () -> Data?)? = nil,
        jobsProvider: @escaping @MainActor () async -> [ScreenRenderJob]
    ) -> Never {
        if let defaultOutputDirectoryPath {
            StebeExporterJobRegistry.defaultOutputDirectoryPath = defaultOutputDirectoryPath
        }
        StebeExporterJobRegistry.compiledManifestProvider = compiledManifestProvider
        StebeExporterJobRegistry.renderJobsProvider = nil
        StebeExporterJobRegistry.asyncRenderJobsProvider = jobsProvider

        #if !targetEnvironment(simulator)
        InvisibleCatalystHost.configureHeadlessRuntime()
        IphoneSystemColourPalette.install(displayScale: 3.0)
        #endif

        UIApplicationMain(
            CommandLine.argc,
            CommandLine.unsafeArgv,
            nil,
            NSStringFromClass(StebeExporterApplicationDelegate.self)
        )
        exit(0)
    }
}
