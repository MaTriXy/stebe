
import CoreGraphics
import CoreImage
import CoreText
import CryptoKit
import Darwin
import Foundation
import IOSurface
import ObjectiveC
import PDFKit
import SwiftUI
import UIKit

// MARK: - Direct CoreText Lossless UTF-8 Capture Bridge

struct CapturedCoreTextRun: Decodable {
    let text: String
    let psName: String
    let familyName: String?
    let hasText: Bool
    let charCount: Int
    let glyphCount: Int
    let xPx: Double
    let yPx: Double
    let widthPx: Double
    let fontSizePx: Double
    let weight: Double
    let widthTrait: Double
    let italic: Bool
    let hasColor: Bool
    let colorHex: String
    let colorAlpha: Double
    let truncated: Bool
}


private enum CoreTextCaptureBridge {
    private typealias BeginFn = @convention(c) (Double, Double) -> Void
    private typealias EndFn = @convention(c) () -> UnsafeMutablePointer<CChar>?
    private typealias FreeFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

    private static let beginPtr: BeginFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "stebe_begin_coretext_capture") else { return nil }
        return unsafeBitCast(sym, to: BeginFn.self)
    }()
    private static let endPtr: EndFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "stebe_end_coretext_capture_json") else { return nil }
        return unsafeBitCast(sym, to: EndFn.self)
    }()
    private static let freePtr: FreeFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "stebe_free_coretext_capture_json") else { return nil }
        return unsafeBitCast(sym, to: FreeFn.self)
    }()

    static var isAvailable: Bool {
        beginPtr != nil && endPtr != nil
    }

    static func beginCapture(layerHeightPx: CGFloat, pixelScale: CGFloat) {
        beginPtr?(Double(layerHeightPx), Double(pixelScale))
    }

    static func endCapture() -> [CapturedCoreTextRun] {
        guard let endPtr, let rawPtr = endPtr() else { return [] }
        defer { freePtr?(rawPtr) }
        let jsonString = String(cString: rawPtr)
        guard let data = jsonString.data(using: .utf8),
              let runs = try? JSONDecoder().decode([CapturedCoreTextRun].self, from: data)
        else { return [] }
        return runs
    }
}


public struct RenderEdgeInsetsPoints: Codable, Sendable, Equatable {
    public let top: Double
    public let leading: Double
    public let bottom: Double
    public let trailing: Double

    public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public var uiEdgeInsets: UIEdgeInsets {
        UIEdgeInsets(top: top, left: leading, bottom: bottom, right: trailing)
    }
}

public struct RenderDeviceProfile: Codable, Sendable, Equatable {
    public let profileId: String
    public let displayName: String
    public let logicalWidthPt: Double
    public let logicalHeightPt: Double
    public let pixelScale: Double
    public let cornerRadiusPt: Double
    public let safeAreaInsetsPt: RenderEdgeInsetsPoints
    public let topCutoutKind: String

    public init(
        profileId: String,
        displayName: String,
        logicalWidthPt: Double,
        logicalHeightPt: Double,
        pixelScale: Double,
        cornerRadiusPt: Double,
        safeAreaInsetsPt: RenderEdgeInsetsPoints,
        topCutoutKind: String
    ) {
        self.profileId = profileId
        self.displayName = displayName
        self.logicalWidthPt = logicalWidthPt
        self.logicalHeightPt = logicalHeightPt
        self.pixelScale = pixelScale
        self.cornerRadiusPt = cornerRadiusPt
        self.safeAreaInsetsPt = safeAreaInsetsPt
        self.topCutoutKind = topCutoutKind
    }

    public static let iphone17Pro = RenderDeviceProfile(
        profileId: "iphone-17-pro",
        displayName: "iPhone 17 Pro",
        logicalWidthPt: 402,
        logicalHeightPt: 874,
        pixelScale: 3.0,
        cornerRadiusPt: 55,
        safeAreaInsetsPt: RenderEdgeInsetsPoints(top: 62, leading: 0, bottom: 34, trailing: 0),
        topCutoutKind: "dynamic_island"
    )

    public static let iphone12Mini = RenderDeviceProfile(
        profileId: "iphone-12-mini",
        displayName: "iPhone 12 mini",
        logicalWidthPt: 375,
        logicalHeightPt: 812,
        pixelScale: 3.0,
        cornerRadiusPt: 44,
        safeAreaInsetsPt: RenderEdgeInsetsPoints(top: 50, leading: 0, bottom: 34, trailing: 0),
        topCutoutKind: "notch"
    )

    public static let iphone13Mini = RenderDeviceProfile(
        profileId: "iphone-13-mini",
        displayName: "iPhone 13 mini",
        logicalWidthPt: 375,
        logicalHeightPt: 812,
        pixelScale: 3.0,
        cornerRadiusPt: 44,
        safeAreaInsetsPt: RenderEdgeInsetsPoints(top: 50, leading: 0, bottom: 34, trailing: 0),
        topCutoutKind: "notch"
    )

    public static let iphoneSe3rdGen = RenderDeviceProfile(
        profileId: "iphone-se-3rd-gen",
        displayName: "iPhone SE (3rd generation)",
        logicalWidthPt: 375,
        logicalHeightPt: 667,
        pixelScale: 2.0,
        cornerRadiusPt: 0,
        safeAreaInsetsPt: RenderEdgeInsetsPoints(top: 20, leading: 0, bottom: 0, trailing: 0),
        topCutoutKind: "none"
    )

    public static let componentSpecimen = RenderDeviceProfile(
        profileId: "component-specimen",
        displayName: "Component Specimen",
        logicalWidthPt: 380,
        logicalHeightPt: 380,
        pixelScale: 3.0,
        cornerRadiusPt: 0,
        safeAreaInsetsPt: RenderEdgeInsetsPoints(top: 0, leading: 0, bottom: 0, trailing: 0),
        topCutoutKind: "none"
    )

    public static let allStandardProfiles: [RenderDeviceProfile] = [
        .iphone17Pro,
        .iphone13Mini,
    ]
}

public enum RenderAppearanceMode: String, Codable, Sendable, CaseIterable {
    case light = "light"
    case dark = "dark"

    public var uiInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public struct ScreenRenderJob {
    public let screenSiteId: String
    public let stateId: String
    public let scenarioId: String
    public let deviceProfile: RenderDeviceProfile
    public let appearance: RenderAppearanceMode
    public let dynamicTypePreset: RenderDynamicTypePreset
    public let settleDelaySeconds: TimeInterval
    public let captureReferencePng: Bool
    public let nativeOnly: Bool
    public let expectedTextCount: UInt32
    public let expectedSheetDepth: Int
    public let expectsModalPresentation: Bool
    public let viewBuilder: @MainActor () -> AnyView
    public let afterMountHook: (@MainActor (UIWindow) -> Void)?

    public init(
        screenSiteId: String,
        stateId: String,
        scenarioId: String,
        deviceProfile: RenderDeviceProfile = .iphone17Pro,
        appearance: RenderAppearanceMode = .light,
        dynamicTypePreset: RenderDynamicTypePreset = .default,
        settleDelaySeconds: TimeInterval = 0.25,
        captureReferencePng: Bool = true,
        nativeOnly: Bool = false,
        expectedTextCount: UInt32 = 0,
        expectedSheetDepth: Int = 0,
        expectsModalPresentation: Bool = false,
        viewBuilder: @escaping @MainActor () -> AnyView,
        afterMountHook: (@MainActor (UIWindow) -> Void)? = nil
    ) {
        self.screenSiteId = screenSiteId
        self.stateId = stateId
        self.scenarioId = scenarioId
        self.deviceProfile = deviceProfile
        self.appearance = appearance
        self.dynamicTypePreset = dynamicTypePreset
        self.settleDelaySeconds = settleDelaySeconds
        self.captureReferencePng = captureReferencePng
        self.nativeOnly = nativeOnly
        self.expectedTextCount = expectedTextCount
        self.expectedSheetDepth = expectedSheetDepth
        self.expectsModalPresentation = expectsModalPresentation
        self.viewBuilder = viewBuilder
        self.afterMountHook = afterMountHook
    }

    public static func expandMatrix(
        screenSiteId: String,
        stateId: String,
        scenarioId: String,
        deviceProfiles: [RenderDeviceProfile] = [.iphone17Pro, .iphone13Mini],
        appearances: [RenderAppearanceMode] = [.light, .dark],
        dynamicTypePresets: [RenderDynamicTypePreset] = [.default],
        settleDelaySeconds: TimeInterval = 0.25,
        captureReferencePng: Bool = true,
        nativeOnly: Bool = false,
        viewBuilder: @escaping @MainActor () -> AnyView
    ) -> [ScreenRenderJob] {
        var jobs: [ScreenRenderJob] = []
        for device in deviceProfiles {
            for appearance in appearances {
                for dynamicType in dynamicTypePresets {
                    jobs.append(
                        ScreenRenderJob(
                            screenSiteId: screenSiteId,
                            stateId: stateId,
                            scenarioId: scenarioId,
                            deviceProfile: device,
                            appearance: appearance,
                            dynamicTypePreset: dynamicType,
                            settleDelaySeconds: settleDelaySeconds,
                            captureReferencePng: captureReferencePng,
                            nativeOnly: nativeOnly,
                            viewBuilder: viewBuilder
                        )
                    )
                }
            }
        }
        return jobs
    }

    public var artifactStem: String {
        let sanitizedScreen = screenSiteId
            .replacingOccurrences(of: "/", with: "__")
            .replacingOccurrences(of: " ", with: "-")
        return "\(sanitizedScreen)__\(stateId)__\(deviceProfile.profileId)__\(appearance.rawValue)__\(dynamicTypePreset.rawValue)__\(scenarioId)"
    }
}

// MARK: - Live SwiftUI Preference Collectors (Text.LayoutKey + Component Anchors)

public struct CapturedTextLayoutEntry: Sendable, Equatable {
    public let originPt: CGPoint
    public let typographicRectPt: CGRect
    public let windowRectPt: CGRect
    public let firstBaselineY: CGFloat?
    var firstBaselinePt: Double? { firstBaselineY.map { ProtoNumberFormatter.round2(Double($0)) } }
    public let lineCount: Int
    public let isTruncated: Bool

    public init(
        originPt: CGPoint,
        typographicRectPt: CGRect,
        windowRectPt: CGRect,
        firstBaselineY: CGFloat?,
        lineCount: Int,
        isTruncated: Bool
    ) {
        self.originPt = originPt
        self.typographicRectPt = typographicRectPt
        self.windowRectPt = windowRectPt
        self.firstBaselineY = firstBaselineY
        self.lineCount = lineCount
        self.isTruncated = isTruncated
    }
}

public struct ResolvedComponentInstanceBounds: Sendable, Equatable {
    public let instanceId: String
    public let componentName: String
    public let recordId: String
    public let framePt: CGRect

    public init(
        instanceId: String,
        componentName: String,
        recordId: String,
        framePt: CGRect
    ) {
        self.instanceId = instanceId
        self.componentName = componentName
        self.recordId = recordId
        self.framePt = framePt
    }
}

public struct ResolvedSemanticAnchor: Sendable, Equatable {
    public let semanticId: String
    public let framePt: CGRect

    public init(
        semanticId: String,
        framePt: CGRect
    ) {
        self.semanticId = semanticId
        self.framePt = framePt
    }
}

public struct ResolvedTextBounds: Sendable, Equatable {
    public let text: String
    public let copyKey: String
    public let role: String
    public let componentInstanceId: String
    public var framePt: CGRect

    var designTokens: [String] { role.isEmpty ? [] : [role] }

    public init(
        text: String,
        copyKey: String,
        role: String = "",
        componentInstanceId: String = "",
        framePt: CGRect
    ) {
        self.text = text
        self.copyKey = copyKey
        self.role = role
        self.componentInstanceId = componentInstanceId
        self.framePt = framePt
    }
}

public struct ResolvedControlBounds: Sendable, Equatable {
    public let controlId: String
    public let recordId: String
    public let accessibilityIdentifier: String
    public let isEnabled: Bool
    public let componentInstanceId: String
    public let framePt: CGRect

    public init(
        controlId: String,
        recordId: String,
        accessibilityIdentifier: String,
        isEnabled: Bool = true,
        componentInstanceId: String = "",
        framePt: CGRect
    ) {
        self.controlId = controlId
        self.recordId = recordId
        self.accessibilityIdentifier = accessibilityIdentifier
        self.isEnabled = isEnabled
        self.componentInstanceId = componentInstanceId
        self.framePt = framePt
    }
}

/// Plain non-@Observable MainActor box holding the latest resolved SwiftUI preference geometry
/// (`Text.LayoutKey`, `StebeComponentBoundsKey`, `StebeTextBoundsKey`, and `StebeControlBoundsKey`)
/// without triggering SwiftUI invalidation loops.
@MainActor
public final class LiveCaptureCollectorBox {
    public var textLayouts: [CapturedTextLayoutEntry] = []
    public var hasReceivedTextLayoutCallback: Bool = false
    public var componentBounds: [ResolvedComponentInstanceBounds] = []
    public var trackedTexts: [ResolvedTextBounds] = []
    public var trackedControls: [ResolvedControlBounds] = []
    public var semanticAnchors: [ResolvedSemanticAnchor] = []
    public var lastRootOriginPt: CGPoint = .zero
    public init() {}

    public func reset() {
        textLayouts = []
        hasReceivedTextLayoutCallback = false
        componentBounds = []
        trackedTexts = []
        trackedControls = []
        semanticAnchors = []
        lastRootOriginPt = .zero
    }

    public func updateRootOrigin(_ origin: CGPoint) {
        lastRootOriginPt = origin
    }

    public func updateTextLayouts(_ entries: [CapturedTextLayoutEntry]) {
        hasReceivedTextLayoutCallback = true
        textLayouts = entries
    }

    public func updateComponentBounds(_ bounds: [ResolvedComponentInstanceBounds]) {
        componentBounds = bounds
    }

    public func updateTrackedTexts(_ texts: [ResolvedTextBounds]) {
        trackedTexts = texts
    }

    public func updateTrackedControls(_ controls: [ResolvedControlBounds]) {
        trackedControls = controls
    }

    public func updateSemanticAnchors(_ anchors: [ResolvedSemanticAnchor]) {
        semanticAnchors = anchors
    }
}

// MARK: - Protobuf JSON Schema Types (stebe.v1.RenderedScreenElementBoxes)

public struct ProtoRectPoints: Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(rect: CGRect) {
        self.x = ProtoNumberFormatter.round2(rect.origin.x)
        self.y = ProtoNumberFormatter.round2(rect.origin.y)
        self.width = ProtoNumberFormatter.round2(rect.size.width)
        self.height = ProtoNumberFormatter.round2(rect.size.height)
    }
}

public struct ProtoEdgeInsetsPoints: Codable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(insets: UIEdgeInsets) {
        self.top = ProtoNumberFormatter.round2(insets.top)
        self.leading = ProtoNumberFormatter.round2(insets.left)
        self.bottom = ProtoNumberFormatter.round2(insets.bottom)
        self.trailing = ProtoNumberFormatter.round2(insets.right)
    }
}

public struct ProtoComponentInstanceBounds: Codable, Sendable {
    public var instance_id: String
    public var component_name: String
    public var record_id: String
    public var frame_pt: ProtoRectPoints
    public var scroll_step_index: UInt32

    public init(
        instance_id: String,
        component_name: String,
        record_id: String,
        frame_pt: ProtoRectPoints,
        scroll_step_index: UInt32 = 0
    ) {
        self.instance_id = instance_id
        self.component_name = component_name
        self.record_id = record_id
        self.frame_pt = frame_pt
        self.scroll_step_index = scroll_step_index
    }
}

public struct ProtoScrollOffsetFrame: Codable, Sendable {
    public var step_index: UInt32
    public var offset_y_pt: Double
    public var frame_png_path: String
    public var pinned_top_pt: ProtoRectPoints?
    public var pinned_top_png_path: String?
    public var pinned_instance_id: String?

    public init(step_index: UInt32, offset_y_pt: Double, frame_png_path: String) {
        self.step_index = step_index
        self.offset_y_pt = offset_y_pt
        self.frame_png_path = frame_png_path
    }
}

public struct ProtoScrollRegionCapture: Codable, Sendable {
    public var scroll_id: String
    public var viewport_frame_pt: ProtoRectPoints
    public var content_width_pt: Double
    public var content_height_pt: Double
    public var max_offset_y_pt: Double
    public var content_insets_pt: ProtoEdgeInsetsPoints
    public var offset_frames: [ProtoScrollOffsetFrame]
    public var full_content_png_path: String
    public var pinned_bottom_pt: ProtoRectPoints?

    public init(
        scroll_id: String,
        viewport_frame_pt: ProtoRectPoints,
        content_width_pt: Double,
        content_height_pt: Double,
        max_offset_y_pt: Double,
        content_insets_pt: ProtoEdgeInsetsPoints,
        offset_frames: [ProtoScrollOffsetFrame],
        full_content_png_path: String,
        pinned_bottom_pt: ProtoRectPoints? = nil
    ) {
        self.scroll_id = scroll_id
        self.viewport_frame_pt = viewport_frame_pt
        self.content_width_pt = content_width_pt
        self.content_height_pt = content_height_pt
        self.max_offset_y_pt = max_offset_y_pt
        self.content_insets_pt = content_insets_pt
        self.offset_frames = offset_frames
        self.full_content_png_path = full_content_png_path
        self.pinned_bottom_pt = pinned_bottom_pt
    }
}

public struct ProtoSourceCodeLocation: Codable, Sendable {
    public var relative_file_path: String
    public var start_line: UInt32
    public var start_column: UInt32
    public var end_line: UInt32
    public var end_column: UInt32

    public init(
        relativeFilePath: String,
        startLine: UInt32,
        startColumn: UInt32 = 0,
        endLine: UInt32 = 0,
        endColumn: UInt32 = 0
    ) {
        self.relative_file_path = relativeFilePath
        self.start_line = startLine
        self.start_column = startColumn
        self.end_line = endLine
        self.end_column = endColumn
    }
}

public struct ActionProjection: Codable, Sendable {
    let site: String
    let image: String
}

public struct ProtoRenderedElementBox: Codable, Sendable {
    public var node_id: String
    public var parent_node_id: String
    public var frame_pt: ProtoRectPoints
    public var swift_component_name: String
    public var visual_origin: String
    public var text_source_kind: String
    public var copy_key: String
    public var rendered_text: String
    public var intrinsic_text_width_pt: Double
    public var is_text_truncated: Bool
    public var corner_radius_pt: Double
    public var font_size_pt: Double
    public var is_interactive: Bool
    public var horizontal_alignment_mode: String
    public var design_token_names: [String]
    public var source_location: ProtoSourceCodeLocation?
    public var is_clipped: Bool
    public var component_instance_id: String
    public var control_id: String
    public var record_id: String
    // A List may expand the accessibility target to the entire row.
    // Keep the original SwiftUI layout bounds for optical comparisons.
    public var trailing_guide: Bool?
    public var action_preview: String?
    public var follow_up_name: String?
    public var follow_up_image: String?
    public var related_previews: [ActionProjection]?
    public var reprojected: Bool?
    public var layout_frame_pt: ProtoRectPoints?
    public var first_baseline_y_pt: Double?
    public var scroll_step_index: UInt32

    public init(
        node_id: String,
        parent_node_id: String,
        frame_pt: ProtoRectPoints,
        swift_component_name: String,
        visual_origin: String,
        text_source_kind: String,
        copy_key: String,
        rendered_text: String,
        intrinsic_text_width_pt: Double,
        is_text_truncated: Bool,
        corner_radius_pt: Double,
        font_size_pt: Double,
        is_interactive: Bool,
        horizontal_alignment_mode: String,
        design_token_names: [String],
        source_location: ProtoSourceCodeLocation?,
        is_clipped: Bool = false,
        component_instance_id: String = "",
        control_id: String = "",
        record_id: String = "",
        trailing_guide: Bool? = nil,
        layout_frame_pt: ProtoRectPoints? = nil,
        first_baseline_y_pt: Double? = nil,
        scroll_step_index: UInt32 = 0
    ) {
        self.node_id = node_id
        self.parent_node_id = parent_node_id
        self.frame_pt = frame_pt
        self.swift_component_name = swift_component_name
        self.visual_origin = visual_origin
        self.text_source_kind = text_source_kind
        self.copy_key = copy_key
        self.rendered_text = rendered_text
        self.intrinsic_text_width_pt = intrinsic_text_width_pt
        self.is_text_truncated = is_text_truncated
        self.corner_radius_pt = corner_radius_pt
        self.font_size_pt = font_size_pt
        self.is_interactive = is_interactive
        self.horizontal_alignment_mode = horizontal_alignment_mode
        self.design_token_names = design_token_names
        self.source_location = source_location
        self.is_clipped = is_clipped
        self.component_instance_id = component_instance_id
        self.control_id = control_id
        self.record_id = record_id
        self.trailing_guide = trailing_guide
        self.layout_frame_pt = layout_frame_pt
        self.first_baseline_y_pt = first_baseline_y_pt
        self.scroll_step_index = scroll_step_index
    }
}

public struct ProtoRenderedScreenElementBoxes: Codable, Sendable {
    public var screen_site_id: String
    public var state_id: String
    public var device_profile_id: String
    public var appearance: String
    public var dynamic_type_size: String
    public var scenario_id: String
    public var logical_width_pt: Double
    public var logical_height_pt: Double
    public var elements: [ProtoRenderedElementBox]
    public var component_instances: [ProtoComponentInstanceBounds]
    public var scroll_regions: [ProtoScrollRegionCapture]
    public var fixed_chrome_rects_pt: [ProtoRectPoints]
    public var text_layout_captured: Bool
    public var expected_text_count: UInt32
    public var observed_text_count: UInt32

    public init(
        screen_site_id: String,
        state_id: String,
        device_profile_id: String,
        appearance: String,
        dynamic_type_size: String,
        scenario_id: String,
        logical_width_pt: Double,
        logical_height_pt: Double,
        elements: [ProtoRenderedElementBox],
        component_instances: [ProtoComponentInstanceBounds] = [],
        scroll_regions: [ProtoScrollRegionCapture] = [],
        fixed_chrome_rects_pt: [ProtoRectPoints] = [],
        text_layout_captured: Bool = false,
        expected_text_count: UInt32 = 0,
        observed_text_count: UInt32 = 0
    ) {
        self.screen_site_id = screen_site_id
        self.state_id = state_id
        self.device_profile_id = device_profile_id
        self.appearance = appearance
        self.dynamic_type_size = dynamic_type_size
        self.scenario_id = scenario_id
        self.logical_width_pt = logical_width_pt
        self.logical_height_pt = logical_height_pt
        self.elements = elements
        self.component_instances = component_instances
        self.scroll_regions = scroll_regions
        self.fixed_chrome_rects_pt = fixed_chrome_rects_pt
        self.text_layout_captured = text_layout_captured
        self.expected_text_count = expected_text_count
        self.observed_text_count = observed_text_count
    }
}

public struct ExportedScreenArtifactSummary: Codable, Sendable {
    public static let currentCaptureSchemaVersion: UInt32 = 4

    public let screen_site_id: String
    public let state_id: String
    public let device_profile_id: String
    public let device_profile: RenderDeviceProfile
    public let appearance: String
    public let dynamic_type_size: String
    public let scenario_id: String
    public let fragment_html_path: String
    public let element_boxes_json_path: String
    public let reference_png_path: String
    public let thumbnail_png_path: String
    public let missing_expected_texts: [String]
    public let content_hash: String
    public let elementBoxesSha256: String
    public let capture_schema_version: UInt32
    public let html_byte_count: Int
    public let element_box_count: Int
    public let vector_text_count: Int
    public let vector_path_count: Int
    public let gpu_fallback_slice_count: Int
    public let export_duration_ms: Int

    enum CodingKeys: String, CodingKey {
        case screen_site_id
        case state_id
        case device_profile_id
        case device_profile
        case appearance
        case dynamic_type_size
        case scenario_id
        case fragment_html_path
        case element_boxes_json_path
        case reference_png_path
        case thumbnail_png_path
        case missing_expected_texts
        case content_hash
        case elementBoxesSha256 = "element_boxes_sha256"
        case capture_schema_version
        case html_byte_count
        case element_box_count
        case vector_text_count
        case vector_path_count
        case gpu_fallback_slice_count
        case export_duration_ms
    }

    public init(
        screen_site_id: String,
        state_id: String,
        device_profile_id: String,
        device_profile: RenderDeviceProfile,
        appearance: String,
        dynamic_type_size: String,
        scenario_id: String,
        fragment_html_path: String,
        element_boxes_json_path: String,
        reference_png_path: String,
        thumbnail_png_path: String,
        missing_expected_texts: [String],
        content_hash: String,
        elementBoxesSha256: String,
        capture_schema_version: UInt32 = ExportedScreenArtifactSummary.currentCaptureSchemaVersion,
        html_byte_count: Int,
        element_box_count: Int,
        vector_text_count: Int,
        vector_path_count: Int,
        gpu_fallback_slice_count: Int,
        export_duration_ms: Int
    ) {
        self.screen_site_id = screen_site_id
        self.state_id = state_id
        self.device_profile_id = device_profile_id
        self.device_profile = device_profile
        self.appearance = appearance
        self.dynamic_type_size = dynamic_type_size
        self.scenario_id = scenario_id
        self.fragment_html_path = fragment_html_path
        self.element_boxes_json_path = element_boxes_json_path
        self.reference_png_path = reference_png_path
        self.thumbnail_png_path = thumbnail_png_path
        self.missing_expected_texts = missing_expected_texts
        self.content_hash = content_hash
        self.elementBoxesSha256 = elementBoxesSha256
        self.capture_schema_version = capture_schema_version
        self.html_byte_count = html_byte_count
        self.element_box_count = element_box_count
        self.vector_text_count = vector_text_count
        self.vector_path_count = vector_path_count
        self.gpu_fallback_slice_count = gpu_fallback_slice_count
        self.export_duration_ms = export_duration_ms
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screen_site_id = try c.decode(String.self, forKey: .screen_site_id)
        state_id = try c.decode(String.self, forKey: .state_id)
        device_profile_id = try c.decode(String.self, forKey: .device_profile_id)
        device_profile = try c.decode(RenderDeviceProfile.self, forKey: .device_profile)
        appearance = try c.decode(String.self, forKey: .appearance)
        dynamic_type_size = try c.decode(String.self, forKey: .dynamic_type_size)
        scenario_id = try c.decode(String.self, forKey: .scenario_id)
        fragment_html_path = try c.decode(String.self, forKey: .fragment_html_path)
        element_boxes_json_path = try c.decode(String.self, forKey: .element_boxes_json_path)
        reference_png_path = try c.decode(String.self, forKey: .reference_png_path)
        thumbnail_png_path = try c.decode(String.self, forKey: .thumbnail_png_path)
        missing_expected_texts = try c.decode([String].self, forKey: .missing_expected_texts)
        content_hash = try c.decode(String.self, forKey: .content_hash)
        elementBoxesSha256 = try c.decodeIfPresent(String.self, forKey: .elementBoxesSha256) ?? ""
        capture_schema_version = try c.decodeIfPresent(UInt32.self, forKey: .capture_schema_version) ?? 0
        html_byte_count = try c.decode(Int.self, forKey: .html_byte_count)
        element_box_count = try c.decode(Int.self, forKey: .element_box_count)
        vector_text_count = try c.decode(Int.self, forKey: .vector_text_count)
        vector_path_count = try c.decode(Int.self, forKey: .vector_path_count)
        gpu_fallback_slice_count = try c.decode(Int.self, forKey: .gpu_fallback_slice_count)
        export_duration_ms = try c.decode(Int.self, forKey: .export_duration_ms)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(screen_site_id, forKey: .screen_site_id)
        try c.encode(state_id, forKey: .state_id)
        try c.encode(device_profile_id, forKey: .device_profile_id)
        try c.encode(device_profile, forKey: .device_profile)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(dynamic_type_size, forKey: .dynamic_type_size)
        try c.encode(scenario_id, forKey: .scenario_id)
        try c.encode(fragment_html_path, forKey: .fragment_html_path)
        try c.encode(element_boxes_json_path, forKey: .element_boxes_json_path)
        try c.encode(reference_png_path, forKey: .reference_png_path)
        try c.encode(thumbnail_png_path, forKey: .thumbnail_png_path)
        try c.encode(missing_expected_texts, forKey: .missing_expected_texts)
        try c.encode(content_hash, forKey: .content_hash)
        try c.encode(elementBoxesSha256, forKey: .elementBoxesSha256)
        try c.encode(capture_schema_version, forKey: .capture_schema_version)
        try c.encode(html_byte_count, forKey: .html_byte_count)
        try c.encode(element_box_count, forKey: .element_box_count)
        try c.encode(vector_text_count, forKey: .vector_text_count)
        try c.encode(vector_path_count, forKey: .vector_path_count)
        try c.encode(gpu_fallback_slice_count, forKey: .gpu_fallback_slice_count)
        try c.encode(export_duration_ms, forKey: .export_duration_ms)
    }
}

public struct StebeNodeAccessibilityMetadata: Sendable {
    public var nodeId: String
    public var parentNodeId: String
    public var copyKey: String
    public var controlId: String
    public var swiftComponentName: String
    public var visualOrigin: String
    public var textSourceKind: String
    public var sourceFile: String
    public var sourceLine: UInt32
    public var sourceColumn: UInt32
    public var endLine: UInt32
    public var endColumn: UInt32
    public var isInteractive: Bool?
    public var designTokenNames: [String]

    public static func parse(fromAccessibilityIdentifier rawIdentifier: String?) -> StebeNodeAccessibilityMetadata? {
        guard let rawIdentifier, !rawIdentifier.isEmpty else { return nil }
        var candidate = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.hasPrefix("stebe-control:") {
            let cid = String(candidate.dropFirst("stebe-control:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cid.isEmpty {
                return StebeNodeAccessibilityMetadata(
                    nodeId: cid,
                    parentNodeId: "",
                    copyKey: "",
                    controlId: cid,
                    swiftComponentName: "",
                    visualOrigin: "ELEMENT_VISUAL_ORIGIN_UNSPECIFIED",
                    textSourceKind: "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED",
                    sourceFile: "",
                    sourceLine: 0,
                    sourceColumn: 0,
                    endLine: 0,
                    endColumn: 0,
                    isInteractive: true,
                    designTokenNames: []
                )
            }
        }
        if candidate.hasPrefix("stebe-meta:") {
            candidate = String(candidate.dropFirst("stebe-meta:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if candidate.hasPrefix("stebe:") {
            candidate = String(candidate.dropFirst("stebe:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard candidate.hasPrefix("{"), candidate.hasSuffix("}"),
              let data = candidate.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return nil
        }

        // Accept nested wrapper {"stebeNodeMetadata": {...}} or flat metadata object.
        let dict: [String: Any]
        if let nested = json["stebeNodeMetadata"] as? [String: Any] {
            dict = nested
        } else if let nested = json["stebe_node_metadata"] as? [String: Any] {
            dict = nested
        } else {
            dict = json
        }

        func stringValue(_ keys: [String]) -> String {
            for key in keys {
                if let value = dict[key] as? String, !value.isEmpty {
                    return value
                }
            }
            return ""
        }

        func uint32Value(_ keys: [String], in sourceDict: [String: Any] = dict) -> UInt32 {
            for key in keys {
                if let num = sourceDict[key] as? NSNumber {
                    return num.uint32Value
                }
                if let str = sourceDict[key] as? String, let parsed = UInt32(str) {
                    return parsed
                }
            }
            return 0
        }

        let nodeId = stringValue(["node_id", "nodeId", "id"])
        let copyKey = stringValue(["copy_key", "copyKey"])
        let controlId = stringValue(["control_id", "controlId"])
        let component = stringValue(["swift_component_name", "swiftComponentName", "componentName", "component_name", "component"])
        if nodeId.isEmpty && copyKey.isEmpty && controlId.isEmpty && component.isEmpty {
            return nil
        }

        let nestedSourceLocation = (dict["source_location"] as? [String: Any])
            ?? (dict["sourceLocation"] as? [String: Any])

        var sourceFile = stringValue(["relative_file_path", "relativeFilePath", "source_file", "sourceFile", "file"])
        var sourceLine = uint32Value(["start_line", "startLine", "source_line", "sourceLine", "line"])
        var sourceColumn = uint32Value(["start_column", "startColumn", "source_column", "sourceColumn", "column"])
        var endLine = uint32Value(["end_line", "endLine"])
        var endColumn = uint32Value(["end_column", "endColumn"])

        if let nestedSourceLocation {
            if sourceFile.isEmpty {
                sourceFile = (nestedSourceLocation["relative_file_path"] as? String)
                    ?? (nestedSourceLocation["relativeFilePath"] as? String)
                    ?? (nestedSourceLocation["file"] as? String)
                    ?? ""
            }
            if sourceLine == 0 {
                sourceLine = uint32Value(["start_line", "startLine", "line"], in: nestedSourceLocation)
            }
            if sourceColumn == 0 {
                sourceColumn = uint32Value(["start_column", "startColumn", "column"], in: nestedSourceLocation)
            }
            if endLine == 0 {
                endLine = uint32Value(["end_line", "endLine"], in: nestedSourceLocation)
            }
            if endColumn == 0 {
                endColumn = uint32Value(["end_column", "endColumn"], in: nestedSourceLocation)
            }
        }

        let rawVisualOrigin = stringValue(["visual_origin", "visualOrigin"])
        let rawTextSourceKind = stringValue(["text_source_kind", "textSourceKind"])
        let tokens = (dict["design_token_names"] as? [String])
            ?? (dict["designTokenNames"] as? [String])
            ?? (dict["tokens"] as? [String])
            ?? []

        let isInteractive: Bool?
        if let flag = dict["is_interactive"] as? Bool {
            isInteractive = flag
        } else if let flag = dict["isInteractive"] as? Bool {
            isInteractive = flag
        } else {
            isInteractive = nil
        }

        return StebeNodeAccessibilityMetadata(
            nodeId: nodeId,
            parentNodeId: stringValue(["parent_node_id", "parentNodeId"]),
            copyKey: copyKey,
            controlId: controlId,
            swiftComponentName: component,
            visualOrigin: normalizeVisualOrigin(rawVisualOrigin),
            textSourceKind: normalizeTextSourceKind(rawTextSourceKind, copyKey: copyKey),
            sourceFile: sourceFile,
            sourceLine: sourceLine,
            sourceColumn: sourceColumn,
            endLine: endLine,
            endColumn: endColumn,
            isInteractive: isInteractive,
            designTokenNames: tokens
        )
    }

    public static func normalizeVisualOrigin(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.hasPrefix("ELEMENT_VISUAL_ORIGIN_") {
            return upper
        }
        switch upper {
        case "NATIVE_APPLE_CONTROL", "NATIVE":
            return "ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL"
        case "DESIGN_SYSTEM_LAYOUT", "LAYOUT":
            return "ELEMENT_VISUAL_ORIGIN_DESIGN_SYSTEM_LAYOUT"
        case "REUSABLE_PRODUCT_COMPONENT", "COMPONENT":
            return "ELEMENT_VISUAL_ORIGIN_REUSABLE_PRODUCT_COMPONENT"
        case "SCREEN_LOCAL_COMPOSITION", "SCREEN":
            return "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION"
        case "UNAPPROVED_CUSTOM_CHROME", "UNAPPROVED":
            return "ELEMENT_VISUAL_ORIGIN_UNAPPROVED_CUSTOM_CHROME"
        default:
            return "ELEMENT_VISUAL_ORIGIN_UNSPECIFIED"
        }
    }

    public static func normalizeTextSourceKind(_ raw: String, copyKey: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.hasPrefix("ELEMENT_TEXT_SOURCE_KIND_") {
            return upper
        }
        switch upper {
        case "EDITABLE_COPY", "COPY":
            return "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY"
        case "SCENARIO_DATA", "DATA":
            return "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA"
        case "SYSTEM_LABEL", "SYSTEM":
            return "ELEMENT_TEXT_SOURCE_KIND_SYSTEM_LABEL"
        default:
            return copyKey.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED" : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY"
        }
    }
}

// MARK: - Formatting Helpers

enum ProtoNumberFormatter {
    static func round2(_ value: Double) -> Double {
        guard value.isFinite, abs(value) < 1e9 else { return 0 }
        return (value * 100.0).rounded() / 100.0
    }

    static func compact(_ value: CGFloat, maxFractionDigits: Int = 3) -> String {
        guard value.isFinite else { return "0" }
        if abs(value) < 0.0005 { return "0" }
        let formatted = String(format: "%.\(maxFractionDigits)f", Double(value))
        var trimmed = formatted
        if trimmed.contains(".") {
            while trimmed.last == "0" { trimmed.removeLast() }
            if trimmed.last == "." { trimmed.removeLast() }
        }
        return trimmed == "-0" ? "0" : trimmed
    }

    static func htmlEscape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count + 8)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    static func rgbaCss(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> String {
        let red = Int((min(max(r, 0), 1) * 255.0).rounded())
        let green = Int((min(max(g, 0), 1) * 255.0).rounded())
        let blue = Int((min(max(b, 0), 1) * 255.0).rounded())
        let alpha = min(max(a, 0), 1)
        if alpha >= 0.999 {
            return String(format: "#%02x%02x%02x", red, green, blue)
        }
        return "rgba(\(red),\(green),\(blue),\(compact(alpha, maxFractionDigits: 4)))"
    }

    static func hexCss(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
        let red = Int((min(max(r, 0), 1) * 255.0).rounded())
        let green = Int((min(max(g, 0), 1) * 255.0).rounded())
        let blue = Int((min(max(b, 0), 1) * 255.0).rounded())
        return String(format: "#%02x%02x%02x", red, green, blue)
    }

    static func srgbComponents(of cgColor: CGColor?) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)? {
        guard let cgColor,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
              let comps = converted.components,
              comps.count >= 4
        else {
            return nil
        }
        return (comps[0], comps[1], comps[2], comps[3])
    }
}

// MARK: - PhoneWindow (Simulated iPhone Safe Areas & Traits)

public final class PhoneWindow: UIWindow {
    public var simulatedSafeAreaInsets: UIEdgeInsets = .zero
    public override var safeAreaInsets: UIEdgeInsets { simulatedSafeAreaInsets }
}

// MARK: - View & Accessibility Tree Metadata Harvester

struct HarvestedViewMetadata {
    let layerIdentifier: ObjectIdentifier?
    let accessibilityIdentifier: String?
    let frameInWindowPt: CGRect
    let metadata: StebeNodeAccessibilityMetadata?
    let accessibilityLabel: String
    let accessibilityValue: String
    let isInteractive: Bool
    let isImageOnly: Bool
    let isInsideTabBar: Bool
    let isInsideToolbar: Bool
    let uiLabelText: String?
    let uiLabelFontSizePt: Double
    let uiLabelIntrinsicWidthPt: Double
    let uiLabelIsTruncated: Bool
    let uiViewClassName: String
}

@MainActor
enum ViewAndAccessibilityMetadataHarvester {
    static func topmostPresentedViewController(from root: UIViewController?) -> UIViewController? {
        guard var current = root?.presentedViewController else { return nil }
        while let next = current.presentedViewController {
            current = next
        }
        return current
    }

    static func visibleCompositeWindows(for primaryWindow: UIWindow) -> [UIWindow] {
        guard let sceneWindows = primaryWindow.windowScene?.windows, !sceneWindows.isEmpty else {
            return [primaryWindow]
        }
        let filtered = sceneWindows.filter { candidate in
            if candidate === primaryWindow { return true }
            guard !candidate.isHidden, candidate.alpha > 0.001,
                  candidate.bounds.width > 1, candidate.bounds.height > 1
            else { return false }
            let cls = String(describing: type(of: candidate))
            if cls.contains("Keyboard") || cls.contains("TextEffects") {
                return false
            }
            if candidate.windowLevel > primaryWindow.windowLevel {
                return true
            }
            if candidate.rootViewController is UIAlertController ||
                topmostPresentedViewController(from: candidate.rootViewController) != nil
            {
                return true
            }
            return false
        }
        return filtered.sorted { lhs, rhs in
            if lhs.windowLevel != rhs.windowLevel {
                return lhs.windowLevel < rhs.windowLevel
            }
            if lhs === primaryWindow { return true }
            if rhs === primaryWindow { return false }
            return false
        }
    }

    static func resolveActivePresentationTarget(
        for primaryWindow: UIWindow
    ) -> (activeWindow: UIWindow, foregroundRootView: UIView, isModalPresentation: Bool) {
        let compositeWindows = visibleCompositeWindows(for: primaryWindow)
        for overlayWindow in compositeWindows.reversed() where overlayWindow !== primaryWindow {
            if let topVC = topmostPresentedViewController(from: overlayWindow.rootViewController),
               let presentedView = topVC.view,
               !presentedView.isHidden, presentedView.alpha > 0.001,
               presentedView.bounds.width > 1, presentedView.bounds.height > 1
            {
                return (overlayWindow, presentedView, true)
            }
            if let rootView = overlayWindow.rootViewController?.view,
               !rootView.isHidden, rootView.alpha > 0.001,
               rootView.bounds.width > 1, rootView.bounds.height > 1
            {
                return (overlayWindow, rootView, true)
            }
            return (overlayWindow, overlayWindow, true)
        }

        if let topPresented = topmostPresentedViewController(from: primaryWindow.rootViewController),
           let presentedView = topPresented.view,
           !presentedView.isHidden, presentedView.alpha > 0.001,
           presentedView.bounds.width > 1, presentedView.bounds.height > 1
        {
            return (primaryWindow, presentedView, true)
        }

        return (primaryWindow, primaryWindow, false)
    }

    static func convertRectToPrimaryWindow(
        _ rect: CGRect,
        from view: UIView,
        activeWindow: UIWindow,
        primaryWindow: UIWindow
    ) -> CGRect {
        if activeWindow === primaryWindow {
            return view.convert(rect, to: primaryWindow)
        }
        let inActive = view.convert(rect, to: activeWindow)
        if abs(activeWindow.bounds.width - primaryWindow.bounds.width) < 1 &&
           abs(activeWindow.bounds.height - primaryWindow.bounds.height) < 1
        {
            return inActive
        }
        return activeWindow.convert(inActive, to: primaryWindow)
    }

    static func harvest(from window: UIWindow) -> [HarvestedViewMetadata] {
        harvest(from: window, in: window, primaryWindow: window)
    }

    static func harvest(
        from rootView: UIView,
        in activeWindow: UIWindow,
        primaryWindow: UIWindow,
        clippedScroll: UIScrollView? = nil
    ) -> [HarvestedViewMetadata] {
        var results: [HarvestedViewMetadata] = []
        var visitedAccessibilityObjects = Set<ObjectIdentifier>()

        func isVisible(_ rect: CGRect, in container: UIView) -> Bool {
            guard let scroll = clippedScroll, container.isDescendant(of: scroll) else { return true }
            let viewport = convertRectToPrimaryWindow(scroll.bounds, from: scroll, activeWindow: activeWindow, primaryWindow: primaryWindow)
            return viewport.contains(CGPoint(x: rect.midX, y: rect.midY))
        }

        func isInteractiveTraits(_ traits: UIAccessibilityTraits) -> Bool {
            traits.contains(.button)
                || traits.contains(.link)
                || traits.contains(.adjustable)
                || traits.contains(.keyboardKey)
        }

        func walkView(_ view: UIView, insideTabBar: Bool = false, insideToolbar: Bool = false) {
            let inToolbar = insideToolbar || view is UINavigationBar || view is UIToolbar
            guard !view.isHidden, view.alpha > 0.001 else { return }
            let viewClassName = String(describing: type(of: view))
            let isInTabBar = insideTabBar || (view is UITabBar) || viewClassName.contains("UITabBar") || viewClassName.contains("PlatterTabBar")
            let frameInWindow = convertRectToPrimaryWindow(view.bounds, from: view, activeWindow: activeWindow, primaryWindow: primaryWindow)
            let parsedMeta = StebeNodeAccessibilityMetadata.parse(fromAccessibilityIdentifier: view.accessibilityIdentifier)
            let isControl = view is UIControl
            let interactive = (parsedMeta?.isInteractive ?? (isControl || isInteractiveTraits(view.accessibilityTraits)))
                && (view as? UIControl)?.isEnabled != false && !view.accessibilityTraits.contains(.notEnabled)
            let imageOnly = (view is UIImageView) || (view.accessibilityTraits.contains(.image) && !(view is UILabel))

            var labelText: String?
            var labelFontSizePt: Double = 0
            var labelIntrinsicWidthPt: Double = 0
            var labelIsTruncated = false

            if let label = view as? UILabel {
                let text = label.text ?? label.attributedText?.string ?? ""
                if !text.isEmpty {
                    labelText = text
                    let font = label.font ?? UIFont.systemFont(ofSize: 17)
                    labelFontSizePt = Double(font.pointSize)
                    let unconstrainedSize: CGSize
                    if let attributed = label.attributedText, attributed.length > 0 {
                        unconstrainedSize = attributed.boundingRect(
                            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            context: nil
                        ).size
                    } else {
                        unconstrainedSize = (text as NSString).size(withAttributes: [.font: font])
                    }
                    labelIntrinsicWidthPt = Double(ceil(unconstrainedSize.width))
                    if label.numberOfLines == 1 {
                        labelIsTruncated = Double(unconstrainedSize.width) > Double(label.bounds.width) + 1.0
                    } else if label.numberOfLines > 1 {
                        let fitted = label.sizeThatFits(CGSize(width: max(1, label.bounds.width), height: .greatestFiniteMagnitude))
                        labelIsTruncated = fitted.height > label.bounds.height + 1.0
                    }
                }
            } else if let field = view as? UITextField {
                let text = field.text ?? field.attributedText?.string ?? ""
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    labelText = text
                    let font = field.font ?? UIFont.systemFont(ofSize: 17)
                    labelFontSizePt = Double(font.pointSize)
                    let unconstrainedSize: CGSize
                    if let attributed = field.attributedText, attributed.length > 0 {
                        unconstrainedSize = attributed.boundingRect(
                            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            context: nil
                        ).size
                    } else {
                        unconstrainedSize = (text as NSString).size(withAttributes: [.font: font])
                    }
                    labelIntrinsicWidthPt = Double(ceil(unconstrainedSize.width))
                    let availableWidth = max(1.0, Double(field.textRect(forBounds: field.bounds).width))
                    labelIsTruncated = Double(unconstrainedSize.width) > availableWidth + 1.0
                }
            }

            let hasMeaningfulSignal = parsedMeta != nil || labelText != nil || interactive || !(view.accessibilityLabel ?? "").isEmpty
            if hasMeaningfulSignal && frameInWindow.width > 0 && frameInWindow.height > 0 && isVisible(frameInWindow, in: view) {
                results.append(
                    HarvestedViewMetadata(
                        layerIdentifier: ObjectIdentifier(view.layer),
                        accessibilityIdentifier: view.accessibilityIdentifier,
                        frameInWindowPt: frameInWindow,
                        metadata: parsedMeta,
                        accessibilityLabel: view is UIStepper ? "" : (view.accessibilityLabel ?? ""),
                        accessibilityValue: view.accessibilityValue ?? "",
                        isInteractive: interactive,
                        isImageOnly: imageOnly,
                        isInsideTabBar: isInTabBar,
                        isInsideToolbar: inToolbar,
                        uiLabelText: labelText,
                        uiLabelFontSizePt: labelFontSizePt,
                        uiLabelIntrinsicWidthPt: labelIntrinsicWidthPt,
                        uiLabelIsTruncated: labelIsTruncated,
                        uiViewClassName: viewClassName
                    )
                )
            }

            // A stepper exposes increment/decrement accessibility actions at the
            // same bounds. Its visible label is separate, in SwiftUI's layout.
            if view is UIStepper { return }

            // Walk UIKit / SwiftUI accessibilityElements (SwiftUI puts .accessibilityIdentifier on AccessibilityNode here!)
            harvestAccessibilityChildren(of: view, containerView: view, insideTabBar: isInTabBar, insideToolbar: inToolbar)

            for subview in view.subviews {
                walkView(subview, insideTabBar: isInTabBar, insideToolbar: inToolbar)
            }
        }

        func harvestAccessibilityChildren(of container: NSObject, containerView: UIView, insideTabBar: Bool, insideToolbar: Bool) {
            let elements: [Any]
            if let explicit = container.accessibilityElements, !explicit.isEmpty {
                elements = explicit
            } else {
                let count = container.accessibilityElementCount()
                if count > 0 && count != NSNotFound && count < 2048 {
                    var gathered: [Any] = []
                    gathered.reserveCapacity(count)
                    for idx in 0..<count {
                        if let item = container.accessibilityElement(at: idx) {
                            gathered.append(item)
                        }
                    }
                    elements = gathered
                } else {
                    elements = []
                }
            }

            for item in elements {
                guard let obj = item as? NSObject else { continue }
                let objId = ObjectIdentifier(obj)
                if visitedAccessibilityObjects.contains(objId) { continue }
                visitedAccessibilityObjects.insert(objId)

                if let childView = obj as? UIView {
                    // Handled by the subview walk, avoid duplicating.
                    if childView !== containerView {
                        continue
                    }
                }

                let rawIdentifier: String?
                if let identObj = obj as? UIAccessibilityIdentification {
                    rawIdentifier = identObj.accessibilityIdentifier
                } else if obj.responds(to: NSSelectorFromString("accessibilityIdentifier")) {
                    rawIdentifier = obj.value(forKey: "accessibilityIdentifier") as? String
                } else {
                    rawIdentifier = nil
                }

                let parsedMeta = StebeNodeAccessibilityMetadata.parse(fromAccessibilityIdentifier: rawIdentifier)
                let label = obj.accessibilityLabel ?? ""
                let value = obj.accessibilityValue ?? ""
                let traits = obj.accessibilityTraits
                let interactive = (parsedMeta?.isInteractive ?? isInteractiveTraits(traits)) && !traits.contains(.notEnabled)

                // Compute window-space frame cleanly.
                let frameInWindow = resolveAccessibilityFrameInWindow(
                    for: obj,
                    fallbackContainer: containerView,
                    activeWindow: activeWindow,
                    primaryWindow: primaryWindow
                )

                if (parsedMeta != nil || interactive || !label.isEmpty), isVisible(frameInWindow, in: containerView),
                   frameInWindow.width > 0.5, frameInWindow.height > 0.5,
                   frameInWindow.origin.x.isFinite, frameInWindow.origin.y.isFinite
                {
                    results.append(
                        HarvestedViewMetadata(
                            layerIdentifier: nil,
                            accessibilityIdentifier: rawIdentifier,
                            frameInWindowPt: frameInWindow,
                            metadata: parsedMeta,
                            accessibilityLabel: label,
                            accessibilityValue: value,
                            isInteractive: interactive,
                            isImageOnly: traits.contains(.image) && !traits.contains(.staticText),
                            isInsideTabBar: insideTabBar,
                            isInsideToolbar: insideToolbar,
                            uiLabelText: nil,
                            uiLabelFontSizePt: 0,
                            uiLabelIntrinsicWidthPt: 0,
                            uiLabelIsTruncated: false,
                            uiViewClassName: String(describing: type(of: obj))
                        )
                    )
                }

                harvestAccessibilityChildren(of: obj, containerView: containerView, insideTabBar: insideTabBar, insideToolbar: insideToolbar)
            }
        }

        walkView(rootView, insideTabBar: false)
        return results
    }

    private static func resolveAccessibilityFrameInWindow(
        for element: NSObject,
        fallbackContainer: UIView,
        activeWindow: UIWindow,
        primaryWindow: UIWindow
    ) -> CGRect {
        if let accessElement = element as? UIAccessibilityElement {
            let localRect = accessElement.accessibilityFrameInContainerSpace
            if localRect.width > 0 && localRect.height > 0 {
                if let containerView = accessElement.accessibilityContainer as? UIView {
                    return convertRectToPrimaryWindow(localRect, from: containerView, activeWindow: activeWindow, primaryWindow: primaryWindow)
                }
                return convertRectToPrimaryWindow(localRect, from: fallbackContainer, activeWindow: activeWindow, primaryWindow: primaryWindow)
            }
        }

        let screenRect = element.accessibilityFrame
        if screenRect.width > 0 && screenRect.height > 0 {
            let converted = activeWindow.convert(screenRect, from: nil)
            // On headless Mac Catalyst, accessibilityFrame can already be window-relative
            // or shifted by screen origin; if converted lands cleanly in/near window bounds, use it.
            let expandedWindow = primaryWindow.bounds.insetBy(dx: -40, dy: -40)
            if expandedWindow.intersects(converted) {
                return converted
            }
            if expandedWindow.intersects(screenRect) {
                return screenRect
            }
            return converted
        }
        return .zero
    }
}

// MARK: - Pure Native Swift Quartz PDF -> SVG Extractor (CGPDFScanner + CoreText + PDFKit)


public struct ExportedScreenFragmentResult {
    public let fragmentHtml: String
    public let elementBoxes: ProtoRenderedScreenElementBoxes
    public let referencePngData: Data?
    public let referenceImage: UIImage?
    public let extraPngImages: [(filename: String, image: UIImage)]
    public let missingExpectedTexts: [String]
    public let contentHash: String
    public let vectorTextCount: Int
    public let vectorPathCount: Int
    public let gpuFallbackSliceCount: Int
    public let exportDurationMs: Int

    public init(
        fragmentHtml: String,
        elementBoxes: ProtoRenderedScreenElementBoxes,
        referencePngData: Data?,
        referenceImage: UIImage? = nil,
        extraPngImages: [(filename: String, image: UIImage)] = [],
        missingExpectedTexts: [String],
        contentHash: String,
        vectorTextCount: Int,
        vectorPathCount: Int,
        gpuFallbackSliceCount: Int,
        exportDurationMs: Int
    ) {
        self.fragmentHtml = fragmentHtml
        self.elementBoxes = elementBoxes
        self.referencePngData = referencePngData
        self.referenceImage = referenceImage
        self.extraPngImages = extraPngImages
        self.missingExpectedTexts = missingExpectedTexts
        self.contentHash = contentHash
        self.vectorTextCount = vectorTextCount
        self.vectorPathCount = vectorPathCount
        self.gpuFallbackSliceCount = gpuFallbackSliceCount
        self.exportDurationMs = exportDurationMs
    }
}

@MainActor
public final class LiveLayerToHtmlFragmentExporter {
    /// When set, deduplicates raster photos and slices by SHA-256 into `assets/<sha16>.<ext>` instead of repeating large base64 data URLs.
    public var assetOutputDirectoryUrl: URL?

    public init(assetOutputDirectoryUrl: URL? = nil) {
        self.assetOutputDirectoryUrl = assetOutputDirectoryUrl
    }

    /// Exports the live window as a native 2x composited PNG and foreground-only compiler-anchored element boxes.
    public func export(
        window: UIWindow,
        job: ScreenRenderJob,
        expectedSourceTexts: [String] = [],
        collector: LiveCaptureCollectorBox? = nil
    ) -> ExportedScreenFragmentResult {
        exportNativeOnly(window: window, job: job, collector: collector)
    }

    func compositeNativeWindowsImage(primaryWindow: UIWindow, scale: CGFloat) -> UIImage? {
        let windows = ViewAndAccessibilityMetadataHarvester.visibleCompositeWindows(for: primaryWindow)
        for w in windows {
            prepareLayerScales(w.layer, scale: scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: primaryWindow.bounds.size, format: format).image { ctx in
            for w in windows {
                let drawRect: CGRect
                if w === primaryWindow {
                    drawRect = primaryWindow.bounds
                } else if abs(w.bounds.width - primaryWindow.bounds.width) < 1 &&
                          abs(w.bounds.height - primaryWindow.bounds.height) < 1
                {
                    drawRect = primaryWindow.bounds
                } else {
                    drawRect = w.convert(w.bounds, to: primaryWindow)
                }
                if !w.drawHierarchy(in: drawRect, afterScreenUpdates: true) {
                    ctx.cgContext.saveGState()
                    ctx.cgContext.translateBy(x: drawRect.minX, y: drawRect.minY)
                    w.layer.render(in: ctx.cgContext)
                    ctx.cgContext.restoreGState()
                }
            }
        }
    }

    private func collectFixedChromeRects(
        in activeWindow: UIWindow,
        primaryWindow: UIWindow
    ) -> [CGRect] {
        var rects: [CGRect] = []
        func rectInPrimary(_ view: UIView, from sourceWindow: UIWindow) -> CGRect {
            let inActive = view.convert(view.bounds, to: sourceWindow)
            if sourceWindow === primaryWindow { return inActive }
            if abs(sourceWindow.bounds.width - primaryWindow.bounds.width) < 1 &&
               abs(sourceWindow.bounds.height - primaryWindow.bounds.height) < 1
            {
                return inActive
            }
            return sourceWindow.convert(inActive, to: primaryWindow)
        }
        func walk(_ view: UIView, window sourceWindow: UIWindow) {
            guard !view.isHidden, view.alpha > 0.01, view.bounds.width >= 40, view.bounds.height >= 20 else {
                return
            }
            let cls = String(describing: type(of: view))
            let isFixedBottomBar = (view is UITabBar)
                || (view is UIToolbar)
                || cls.contains("UITabBar")
                || cls.contains("_UIToolbar")
                || cls.contains("TabBarPlatter")
            let isFixedTopNavBar = (view is UINavigationBar) || cls == "UINavigationBar"
            if isFixedBottomBar || isFixedTopNavBar {
                var r = rectInPrimary(view, from: sourceWindow)
                if isFixedTopNavBar {
                    // Pin only the status-bar + compact navigation bar chrome (not the scrolling large title).
                    let topPinnedBottom = min(r.maxY, max(r.minY + 44.0, primaryWindow.safeAreaInsets.top + 46.0))
                    r = CGRect(x: 0, y: 0, width: primaryWindow.bounds.width, height: topPinnedBottom)
                }
                if r.width >= 40 && r.height >= 20 && r.maxY > 0 && r.minY < primaryWindow.bounds.height + 4 {
                    let isDup = rects.contains { existing in
                        abs(existing.minX - r.minX) <= 2 &&
                        abs(existing.minY - r.minY) <= 2 &&
                        abs(existing.width - r.width) <= 2 &&
                        abs(existing.height - r.height) <= 2
                    }
                    if !isDup {
                        rects.append(r)
                    }
                }
                return
            }
            for sub in view.subviews {
                walk(sub, window: sourceWindow)
            }
        }
        walk(activeWindow, window: activeWindow)
        return rects
    }

    private func findPrimaryVerticalScrollView(in rootView: UIView) -> UIScrollView? {
        var best: UIScrollView?
        var bestScore: CGFloat = 0
        func walk(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if let sv = view as? UIScrollView,
               sv.bounds.width >= 100,
               sv.bounds.height >= 100
            {
                let scrollableHeight = sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom + sv.adjustedContentInset.top
                if scrollableHeight > 4.0 {
                    let score = sv.bounds.width * sv.bounds.height + scrollableHeight * 10.0
                    if score > bestScore {
                        bestScore = score
                        best = sv
                    }
                }
            }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(rootView)
        return best
    }

    private func stitchScrollContentImage(
        stepImages: [(offsetY: CGFloat, image: UIImage)],
        frames: [ProtoScrollOffsetFrame],
        viewportRectPt: CGRect,
        windowSizePt: CGSize,
        scale: CGFloat,
        topFixedChromeMaxY: CGFloat = 0,
        bottomFixedChromeMinY: CGFloat? = nil
    ) -> UIImage? {
        guard let first = stepImages.first else { return nil }
        let baseOffsetY = first.offsetY
        let maxDeltaY = stepImages.map { max(0, $0.offsetY - baseOffsetY) }.max() ?? 0
        // The browser maps the captured offset back to this image 1:1.
        // Cropping it would stretch the upper rows and lose the tail. For
        // exceptionally tall lists retain the original tiles instead.
        let totalHeightPt = windowSizePt.height + maxDeltaY
        guard totalHeightPt * scale <= 16_384 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let safeTopPt = min(viewportRectPt.maxY - 1, max(viewportRectPt.minY, topFixedChromeMaxY))
        let safeBottomPt = min(viewportRectPt.maxY, bottomFixedChromeMinY ?? viewportRectPt.maxY)
        guard safeBottomPt > safeTopPt else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: windowSizePt.width, height: totalHeightPt), format: format).image { ctx in
            first.image.draw(in: CGRect(origin: .zero, size: windowSizePt))
            guard stepImages.count > 1 else { return }
            // Work in device pixels. Offsets can be thirds of a point on a
            // 2x capture. Resampling fractional tiles leaves grey seams in text.
            let top = ceil(safeTopPt * scale)
            let bottom = floor(safeBottomPt * scale)
            var paintedThrough = bottom
            for (step, frame) in zip(stepImages.dropFirst(), frames.dropFirst()) {
                let delta = (max(0, step.offsetY - baseOffsetY) * scale).rounded()
                // iOS fades text at scroll edges. Join inside the shared
                // unobscured content, never across that fade or a sticky header.
                let belowHeader = frame.pinned_top_pt.map { ceil(CGFloat($0.y + $0.height) * scale) } ?? top
                let start = max(top, belowHeader)
                let overlap = max(0, paintedThrough - delta - start)
                let sourceTop = start + floor(overlap / 2)
                let stripHeight = bottom - sourceTop
                guard stripHeight > 0 else { continue }
                let srcCropPx = CGRect(
                    x: max(0, floor(viewportRectPt.minX * scale)),
                    y: sourceTop,
                    width: min(CGFloat(step.image.cgImage?.width ?? 0), ceil(viewportRectPt.width * scale)),
                    height: stripHeight
                )
                if let cg = step.image.cgImage,
                   srcCropPx.width > 1,
                   srcCropPx.height > 1,
                   let cropped = cg.cropping(to: srcCropPx)
                {
                    let dstRect = CGRect(
                        x: srcCropPx.minX / scale,
                        y: (sourceTop + delta) / scale,
                        width: CGFloat(cropped.width) / scale,
                        height: CGFloat(cropped.height) / scale
                    )
                    UIImage(cgImage: cropped, scale: scale, orientation: .up).draw(in: dstRect)
                    paintedThrough = bottom + delta
                }
            }
        }
    }

    private func exportNativeOnly(
        window: UIWindow,
        job: ScreenRenderJob,
        collector: LiveCaptureCollectorBox? = nil
    ) -> ExportedScreenFragmentResult {
        let startTime = Date()
        let nativeCaptureScale: CGFloat = 2.0
        let pixelScale = CGFloat(job.deviceProfile.pixelScale)

        let activeTarget = ViewAndAccessibilityMetadataHarvester.resolveActivePresentationTarget(for: window)
        let activeWindow = activeTarget.activeWindow
        let foregroundRootView = activeTarget.foregroundRootView

        // Capture real native composited UIImage at crisp 2x scale across all visible scene windows
        // (including `.sheet` modals and `UIAlertController` alerts living in separate presentation windows).
        // PNG compression and SHA-256 hashing are deferred off the MainActor to a concurrent I/O queue.
        let referenceImage: UIImage? = job.captureReferencePng
            ? compositeNativeWindowsImage(primaryWindow: window, scale: nativeCaptureScale)
            : nil

        let fixedChromeRects = collectFixedChromeRects(in: activeWindow, primaryWindow: window)
        let sheet = activeTarget.isModalPresentation ? SheetCoordinateSpace.find(in: foregroundRootView) : nil
        let activeCollector = activeTarget.isModalPresentation ? sheet?.collector : collector

        func windowRect(_ rect: CGRect) -> CGRect {
            guard let sheet, let origin = activeCollector?.lastRootOriginPt else { return rect }
            // SwiftUI reports sheet-local points. UIKit can translate and scale
            // the sheet, including when a second presentation is stacked.
            return ViewAndAccessibilityMetadataHarvester.convertRectToPrimaryWindow(
                rect.offsetBy(dx: -origin.x, dy: -origin.y), from: sheet,
                activeWindow: activeWindow, primaryWindow: window
            )
        }

        func resolveLayout(_ entry: CapturedTextLayoutEntry) -> CapturedTextLayoutEntry {
            guard sheet != nil else { return entry }
            return CapturedTextLayoutEntry(
                originPt: windowRect(CGRect(origin: entry.originPt, size: .zero)).origin,
                typographicRectPt: entry.typographicRectPt,
                windowRectPt: windowRect(entry.windowRectPt),
                firstBaselineY: entry.firstBaselineY.map { windowRect(CGRect(x: entry.originPt.x, y: $0, width: 0, height: 0)).minY },
                lineCount: entry.lineCount,
                isTruncated: entry.isTruncated
            )
        }
        let initialTextLayouts = (activeCollector?.textLayouts ?? []).map(resolveLayout)
        var initialComponentBounds: [ResolvedComponentInstanceBounds] = (activeCollector?.componentBounds ?? []).map { cb in
            guard sheet != nil else { return cb }
            return ResolvedComponentInstanceBounds(
                instanceId: cb.instanceId,
                componentName: cb.componentName,
                recordId: cb.recordId,
                framePt: windowRect(cb.framePt)
            )
        }
        var initialTrackedTexts: [ResolvedTextBounds] = (activeCollector?.trackedTexts ?? []).map { tt in
            var text = tt
            text.framePt = windowRect(tt.framePt)
            return text
        }
        var initialTrackedControls = activeCollector?.trackedControls ?? []
        let initialSemanticAnchors: [ResolvedSemanticAnchor] = (activeCollector?.semanticAnchors ?? []).map { anchor in
            guard sheet != nil else { return anchor }
            return ResolvedSemanticAnchor(semanticId: anchor.semanticId, framePt: windowRect(anchor.framePt))
        }
        var activeSemanticAnchors = initialSemanticAnchors
        var consumedSemanticAnchors = Set<Int>()
        var consumedTextLayoutIndices = Set<Int>()
        var clippedTextLayoutIndices = Set<Int>()
        let primaryScroll = findPrimaryVerticalScrollView(in: foregroundRootView)
        let clippedScroll = primaryScroll?.clipsToBounds == true ? primaryScroll : nil
        let scrollClip = clippedScroll.map {
            ViewAndAccessibilityMetadataHarvester.convertRectToPrimaryWindow(
                $0.bounds, from: $0, activeWindow: activeWindow, primaryWindow: window
            )
        }

        // A field or picker can report one allocation around its label AND
        // value. A shared rectangle alone cannot identify editable copy.
        func trackedText(for rect: CGRect, displaying text: String) -> ResolvedTextBounds? {
            guard !rect.isEmpty else { return nil }
            var match: ResolvedTextBounds?
            for item in initialTrackedTexts {
                let frame = item.framePt.insetBy(dx: -1, dy: -1)
                guard !item.framePt.isEmpty, frame.contains(CGPoint(x: rect.midX, y: rect.midY)) else { continue }
                let candidate = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !candidate.isEmpty, text.isEmpty || text == candidate else { continue }
                guard match == nil else { return nil }
                match = item
            }
            return match
        }

        func matchTextLayout(for rectPt: CGRect, in layouts: [CapturedTextLayoutEntry], excluding consumed: Set<Int>) -> Int? {
            var bestIdx: Int?
            var bestScore: Double = 0
            let boxArea = max(1.0, Double(rectPt.width * rectPt.height))
            for (idx, entry) in layouts.enumerated() {
                if consumed.contains(idx) { continue }
                let candidate = entry.windowRectPt
                let heightDiff = abs(rectPt.height - candidate.height)
                guard heightDiff <= max(10.0, min(rectPt.height, candidate.height) * 0.65) else { continue }
                let inter = rectPt.intersection(candidate)
                if !inter.isNull && inter.width > 0.5 && inter.height > 0.5 {
                    let interArea = Double(inter.width * inter.height)
                    let candArea = max(1.0, Double(candidate.width * candidate.height))
                    let iou = interArea / max(1.0, boxArea + candArea - interArea)
                    if iou > bestScore && iou >= 0.40 {
                        bestScore = iou
                        bestIdx = idx
                    }
                } else {
                    let dx = abs(rectPt.midX - candidate.midX)
                    let dy = abs(rectPt.midY - candidate.midY)
                    let dw = abs(rectPt.width - candidate.width)
                    if dx <= 6.0 && dy <= 4.0 && dw <= 12.0 {
                        let score = 0.35 / (1.0 + Double(dx + dy))
                        if score > bestScore {
                            bestScore = score
                            bestIdx = idx
                        }
                    }
                }
            }
            return bestIdx
        }

        func isRectInsideFixedChrome(_ rectPt: CGRect) -> Bool {
            for bar in fixedChromeRects {
                if bar.insetBy(dx: -2.0, dy: -2.0).contains(rectPt) {
                    return true
                }
            }
            return false
        }

        func takeSemanticAnchorId(for rectPt: CGRect) -> String? {
            guard !rectPt.isEmpty, !activeSemanticAnchors.isEmpty else { return nil }
            var bestIdx: Int?
            var bestScore: Double = 0
            let rectArea = max(1.0, Double(rectPt.width * rectPt.height))
            let rectCenter = CGPoint(x: rectPt.midX, y: rectPt.midY)
            for (idx, anchor) in activeSemanticAnchors.enumerated() {
                if consumedSemanticAnchors.contains(idx) { continue }
                let candidate = anchor.framePt
                if candidate.isEmpty { continue }
                let intersection = rectPt.intersection(candidate)
                let intersectionArea = intersection.isNull ? 0.0 : max(0.0, Double(intersection.width * intersection.height))
                let candidateArea = max(1.0, Double(candidate.width * candidate.height))
                let iou = intersectionArea / max(1.0, rectArea + candidateArea - intersectionArea)
                let areaRatio = min(rectArea, candidateArea) / max(rectArea, candidateArea)
                let containsCenter = candidate.insetBy(dx: -2.0, dy: -2.0).contains(rectCenter)
                let centerAligned = abs(rectPt.midX - candidate.midX) <= 2.0 && abs(rectPt.midY - candidate.midY) <= 2.0
                let score: Double
                if iou >= 0.50 {
                    score = iou
                } else if containsCenter && areaRatio >= 0.65 {
                    score = 0.45 + iou * 0.5
                } else if centerAligned && areaRatio >= 0.50 {
                    score = 0.50 + areaRatio * 0.4
                } else {
                    continue
                }
                if score > bestScore {
                    bestScore = score
                    bestIdx = idx
                }
            }
            if let bestIdx {
                consumedSemanticAnchors.insert(bestIdx)
                return activeSemanticAnchors[bestIdx].semanticId
            }
            return nil
        }

        func matchComponentInstanceId(for rectPt: CGRect, isFixedChrome: Bool = false) -> String {
            if isFixedChrome { return "" }
            var bestId = ""
            var bestArea = Double.greatestFiniteMagnitude
            let center = CGPoint(x: rectPt.midX, y: rectPt.midY)
            for comp in initialComponentBounds {
                let expanded = comp.framePt.insetBy(dx: -2.0, dy: -2.0)
                if expanded.contains(center) {
                    let area = Double(comp.framePt.width * comp.framePt.height)
                    if area > 0 && area < bestArea {
                        bestArea = area
                        bestId = comp.instanceId
                    }
                }
            }
            return bestId
        }

        // Harvest UIView + SwiftUI accessibility tree strictly from the active foreground presentation subtree
        // (never mixing dimmed background elements behind a sheet or alert).
        let harvestedMetadata = ViewAndAccessibilityMetadataHarvester.harvest(
            from: foregroundRootView,
            in: activeWindow,
            primaryWindow: window, clippedScroll: clippedScroll
        )

        var directLayerMetadataMap: [ObjectIdentifier: Int] = [:]
        for (idx, item) in harvestedMetadata.enumerated() {
            if let layerId = item.layerIdentifier, directLayerMetadataMap[layerId] == nil || item.metadata != nil {
                directLayerMetadataMap[layerId] = idx
            }
        }

        func convertLayerRectToPrimaryWindow(_ layer: CALayer, rect: CGRect? = nil) -> CGRect {
            let inActive = layer.convert(rect ?? layer.bounds, to: activeWindow.layer)
            if activeWindow === window {
                return inActive
            }
            if abs(activeWindow.bounds.width - window.bounds.width) < 1 &&
               abs(activeWindow.bounds.height - window.bounds.height) < 1
            {
                return inActive
            }
            return activeWindow.convert(inActive, to: window)
        }

        func classifyHorizontalAlignment(framePt: CGRect) -> String {
            let screenW = CGFloat(job.deviceProfile.logicalWidthPt)
            if framePt.width >= screenW * 0.92 && framePt.minX <= 8.0 {
                return "full_bleed"
            }
            let centerOffset = abs(framePt.midX - screenW / 2.0)
            if centerOffset <= 4.0 && framePt.minX > 24.0 {
                return "center"
            }
            let trailingGap = screenW - framePt.maxX
            if trailingGap < framePt.minX - 12.0 && framePt.minX > screenW * 0.35 {
                return "trailing"
            }
            return "leading"
        }

        var emittedElementBoxes: [ProtoRenderedElementBox] = []
        var emittedTextRects: [CGRect] = []
        var consumedHarvestedIndices = Set<Int>()
        var autoNodeCounter = 0

        func nextNodeId(_ explicit: String?) -> String {
            if let explicit, !explicit.isEmpty { return explicit }
            autoNodeCounter += 1
            return "layer-\(autoNodeCounter)"
        }

        func matchHarvestedForRect(
            _ layer: CALayer,
            windowFramePt: CGRect,
            hasText: Bool,
            extractedText: String
        ) -> (index: Int, item: HarvestedViewMetadata)? {
            let layerId = ObjectIdentifier(layer)
            if let directIdx = directLayerMetadataMap[layerId], !consumedHarvestedIndices.contains(directIdx) {
                let item = harvestedMetadata[directIdx]
                if item.metadata != nil || item.uiLabelText != nil || item.isInteractive || item.isImageOnly {
                    return (directIdx, item)
                }
            }
            var bestIdx: Int?
            var bestScore: Double = 0
            let layerArea = max(1.0, Double(windowFramePt.width * windowFramePt.height))
            let trimmedExtracted = extractedText.trimmingCharacters(in: .whitespacesAndNewlines)

            for (idx, item) in harvestedMetadata.enumerated() {
                if consumedHarvestedIndices.contains(idx) { continue }
                // Interactive accessibility nodes have their own frames.
                // Never transfer their identity to a nearby glyph or background.
                if item.isInteractive || item.metadata != nil || item.isInsideTabBar { continue }
                let targetRect = item.frameInWindowPt
                let inter = windowFramePt.intersection(targetRect)
                guard !inter.isNull, inter.width > 0.5, inter.height > 0.5 else { continue }
                let interArea = Double(inter.width * inter.height)
                let targetArea = max(1.0, Double(targetRect.width * targetRect.height))
                let iou = interArea / max(1.0, layerArea + targetArea - interArea)
                let containment = interArea / layerArea
                var score = iou
                if hasText {
                    let accLabel = (item.uiLabelText ?? item.accessibilityLabel).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedExtracted.isEmpty && !accLabel.isEmpty &&
                        (accLabel == trimmedExtracted || accLabel.contains(trimmedExtracted) || trimmedExtracted.contains(accLabel))
                        && containment >= 0.70
                    {
                        score = max(score, 0.85 + iou * 0.15)
                    }
                }
                if score > bestScore && score >= 0.50 {
                    bestScore = score
                    bestIdx = idx
                }
            }
            if let bestIdx {
                return (bestIdx, harvestedMetadata[bestIdx])
            }
            return nil
        }

        func walkNativeLayer(_ layer: CALayer, isRoot: Bool, parentNodeId: String, inTabBar: Bool = false, inScroll: Bool = false) {
            let isTabChrome = inTabBar || layer.delegate is UITabBar
            guard !layer.isHidden, layer.opacity > 0.001, layer.bounds.width > 0.5, layer.bounds.height > 0.5 else {
                return
            }
            let windowFramePt = convertLayerRectToPrimaryWindow(layer)
            let layerClassName = String(describing: type(of: layer))
            if inScroll, let scrollClip {
                guard scrollClip.intersects(windowFramePt) else { return }
                // A few pixels at a scroll boundary don't establish that a
                // caption was visible. Measure it when it comes into view.
                if layerClassName == "CGDrawingLayer" || layer.delegate is UILabel {
                    guard scrollClip.contains(CGPoint(x: windowFramePt.midX, y: windowFramePt.midY)) else { return }
                }
            }
            let delegateClassName = layer.delegate.map { String(describing: type(of: $0)) } ?? ""

            if !isRoot && (
                windowFramePt.maxX < -1000
                || windowFramePt.maxY < -1000
                || layerClassName.contains("ScrollPocket")
                || layerClassName.contains("EdgeEffect")
                || delegateClassName.contains("ScrollPocket")
                || delegateClassName.contains("EdgeEffect")
                || delegateClassName == "UISDFBackdropView"
                || delegateClassName == "UISDFView"
            ) {
                return
            }

            var resolvedText = ""
            var fontSizePt: Double = 0
            var intrinsicWidthPt: Double = Double(windowFramePt.width)
            var isTruncated = false
            var isClipped = false
            var reportedBoxRect = windowFramePt
            var spokenFallback = false

            if let field = layer.delegate as? UITextField {
                let text = (field.text ?? field.attributedText?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    resolvedText = text
                    let font = field.font ?? UIFont.systemFont(ofSize: 17)
                    fontSizePt = Double(font.pointSize)
                    let unconstrainedSize: CGSize
                    if let attributed = field.attributedText, attributed.length > 0 {
                        unconstrainedSize = attributed.boundingRect(
                            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            context: nil
                        ).size
                    } else {
                        unconstrainedSize = (text as NSString).size(withAttributes: [.font: font])
                    }
                    intrinsicWidthPt = Double(ceil(unconstrainedSize.width))
                    let textRect = field.textRect(forBounds: field.bounds)
                    let availableWidth = max(1.0, Double(textRect.width))
                    isTruncated = Double(unconstrainedSize.width) > availableWidth + 1.0
                    if Double(unconstrainedSize.height) > max(1.0, Double(textRect.height)) + 1.0 {
                        isClipped = true
                    }
                }
            } else if let label = layer.delegate as? UILabel {
                let text = (label.text ?? label.attributedText?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    resolvedText = text
                    let font = label.font ?? UIFont.systemFont(ofSize: 17)
                    fontSizePt = Double(font.pointSize)
                    let unconstrained = (text as NSString).size(withAttributes: [.font: font])
                    intrinsicWidthPt = Double(ceil(unconstrained.width))
                    if label.numberOfLines == 1 {
                        isTruncated = Double(unconstrained.width) > Double(label.bounds.width) + 1.0
                    } else if label.numberOfLines > 1 {
                        let fitted = label.sizeThatFits(CGSize(width: max(1, label.bounds.width), height: .greatestFiniteMagnitude))
                        isTruncated = fitted.height > label.bounds.height + 1.0
                    }
                }
            } else if layerClassName == "CGDrawingLayer",
                      class_getMethodImplementation(type(of: layer), #selector(CALayer.draw(in:)))
                      != class_getMethodImplementation(CALayer.self, #selector(CALayer.draw(in:)))
            {
                // Find tight UIKit/SwiftUI accessibility text as a companion fallback for private CTLine
                // constructors that omit UTF-8 strings on truncated prefix runs.
                var fastMatchedText = ""
                var fastTextIsSpoken = false
                var fastFontPt: Double = 0
                var fastTruncated = false
                var fastScore: Double = 0
                let layerArea = max(1.0, Double(windowFramePt.width * windowFramePt.height))
                for item in harvestedMetadata {
                    if item.isImageOnly && item.uiLabelText == nil { continue }
                    let cand = (item.uiLabelText?.isEmpty == false ? item.uiLabelText! : item.accessibilityLabel)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cand.isEmpty else { continue }
                    if item.isInteractive && item.uiLabelText == nil &&
                        (item.frameInWindowPt.height > windowFramePt.height * 1.4 || item.frameInWindowPt.width > windowFramePt.width * 1.4)
                    {
                        continue
                    }
                    let inter = windowFramePt.intersection(item.frameInWindowPt)
                    guard !inter.isNull, !inter.isEmpty else { continue }
                    let interArea = Double(inter.width * inter.height)
                    let unionArea = layerArea + Double(item.frameInWindowPt.width * item.frameInWindowPt.height) - interArea
                    let iou = interArea / max(1.0, unionArea)
                    if iou >= 0.58 && iou > fastScore {
                        fastScore = iou
                        fastMatchedText = cand
                        fastTextIsSpoken = item.uiLabelText?.isEmpty != false
                        fastFontPt = item.uiLabelFontSizePt
                        fastTruncated = item.uiLabelIsTruncated
                    }
                }

                // Redraw each CGDrawingLayer through the CoreText interposer whenever available so we capture
                // lossless UTF-8 text runs, exact font size, and ellipsis truncation directly from CTLineDraw.
                var capturedViaCoreText = false
                if CoreTextCaptureBridge.isAvailable {
                    let pdfRect = CGRect(x: 0, y: 0, width: layer.bounds.width * pixelScale, height: layer.bounds.height * pixelScale)
                    CoreTextCaptureBridge.beginCapture(layerHeightPx: pdfRect.height, pixelScale: pixelScale)
                    let pdfRenderer = UIGraphicsPDFRenderer(bounds: pdfRect)
                    let drawTraits = UITraitCollection(userInterfaceStyle: job.appearance.uiInterfaceStyle)
                    _ = pdfRenderer.pdfData { ctx in
                        drawTraits.performAsCurrent {
                            ctx.beginPage()
                            ctx.cgContext.scaleBy(x: pixelScale, y: pixelScale)
                            UIGraphicsPushContext(ctx.cgContext)
                            ctx.cgContext.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
                            layer.draw(in: ctx.cgContext)
                            UIGraphicsPopContext()
                        }
                    }
                    let rawRuns = CoreTextCaptureBridge.endCapture()
                    if !rawRuns.isEmpty {
                        capturedViaCoreText = true
                        let directRuns = rawRuns.filter { $0.hasText && !$0.text.isEmpty && !($0.truncated && $0.text == "…") }
                        if !directRuns.isEmpty {
                            resolvedText = directRuns.reduce(into: "") { acc, run in
                                if acc.isEmpty {
                                    acc = run.text
                                } else if acc.last?.isWhitespace == true || run.text.first?.isWhitespace == true {
                                    acc += run.text
                                } else {
                                    acc += " " + run.text
                                }
                            }.trimmingCharacters(in: .whitespacesAndNewlines)
                        } else if !fastMatchedText.isEmpty {
                            resolvedText = fastMatchedText
                            spokenFallback = fastTextIsSpoken
                        }
                        if let first = rawRuns.first {
                            fontSizePt = ProtoNumberFormatter.round2(first.fontSizePx / Double(max(1.0, pixelScale)))
                            let minGlyphXPt = CGFloat(rawRuns.map { $0.xPx }.min() ?? 0) / max(1.0, pixelScale)
                            if minGlyphXPt > 0.5 && minGlyphXPt < 8.0 {
                                reportedBoxRect.origin.x += minGlyphXPt
                                reportedBoxRect.size.width = max(0, reportedBoxRect.size.width - minGlyphXPt)
                            }
                        }
                        let maxRunWidthPt = rawRuns.map { $0.widthPx / Double(max(1.0, pixelScale)) }.reduce(0.0, +)
                        intrinsicWidthPt = max(Double(reportedBoxRect.width), maxRunWidthPt)
                        isTruncated = rawRuns.contains(where: { $0.truncated }) || fastTruncated
                    }
                }
                let isLikelySfSymbolIcon = windowFramePt.width <= 34 && windowFramePt.height <= 34 && abs(windowFramePt.width - windowFramePt.height) <= 8
                if !capturedViaCoreText && !fastMatchedText.isEmpty && !isLikelySfSymbolIcon {
                    resolvedText = fastMatchedText
                    spokenFallback = fastTextIsSpoken
                    fontSizePt = fastFontPt > 0 ? fastFontPt : ProtoNumberFormatter.round2(Double(min(windowFramePt.height * 0.78, 34.0)))
                    isTruncated = fastTruncated
                    intrinsicWidthPt = Double(reportedBoxRect.width)
                }
            }

            // Some SwiftUI layers expose no CoreText string. Require both
            // a real text layout and one source anchor before filling it in.
            let canContainText = !isTabChrome && (!resolvedText.isEmpty || layerClassName == "CGDrawingLayer")
            let layoutIndex = canContainText ? matchTextLayout(for: reportedBoxRect, in: initialTextLayouts, excluding: consumedTextLayoutIndices) : nil
            // A button's spoken hint is not its painted caption. A unique
            // source anchor plus a measured layout outrank that fallback.
            let useAnchor = resolvedText.isEmpty || (spokenFallback && layoutIndex != nil)
            let source = !isTabChrome && (!resolvedText.isEmpty || layoutIndex != nil)
                ? trackedText(for: reportedBoxRect, displaying: useAnchor ? "" : resolvedText) : nil
            if useAnchor, let source {
                resolvedText = source.text.trimmingCharacters(in: .whitespacesAndNewlines)
                fontSizePt = ProtoNumberFormatter.round2(Double(min(reportedBoxRect.height * 0.78, 34.0)))
            }
            if !resolvedText.isEmpty, let layoutIndex {
                consumedTextLayoutIndices.insert(layoutIndex)
                let layoutMatch = initialTextLayouts[layoutIndex]
                if layoutMatch.isTruncated {
                    isTruncated = true
                }
                // Text.Layout reports local line metrics. Both the tracked
                // allocation and the glyph layer frame are in window points.
                // Convert through the layer so ancestor scales apply to both.
                let localLines = CGRect(origin: layer.bounds.origin, size: layoutMatch.typographicRectPt.size)
                let lines = convertLayerRectToPrimaryWindow(layer, rect: localLines)
                intrinsicWidthPt = max(intrinsicWidthPt, Double(lines.width))
                let allocated = source?.framePt ?? reportedBoxRect
                if lines.width > allocated.width + 2.0 || lines.height > allocated.height + 2.0 {
                    isClipped = true
                }
            }
            if !resolvedText.isEmpty, layerClassName == "CGDrawingLayer" {
                // A wide sibling (e.g. a filled photograph) can push a
                // correctly laid-out line through its cell's clipping mask.
                var ancestor = layer.superlayer
                while let parent = ancestor {
                    if let scroll = parent.delegate as? UIScrollView,
                       scroll.contentSize.width > scroll.bounds.width + 1 { break }
                    if parent.masksToBounds || parent.mask != nil {
                        let bounds = convertLayerRectToPrimaryWindow(parent)
                        if bounds.intersects(reportedBoxRect),
                           reportedBoxRect.minX < bounds.minX - 2 || reportedBoxRect.maxX > bounds.maxX + 2 {
                            isClipped = true
                            break
                        }
                    }
                    ancestor = parent.superlayer
                }
            }

            let hasText = !resolvedText.isEmpty
            let matched = !isRoot ? matchHarvestedForRect(layer, windowFramePt: windowFramePt, hasText: hasText, extractedText: resolvedText) : nil
            if let matched {
                consumedHarvestedIndices.insert(matched.index)
            }
            let matchedItem = matched?.item
            let meta = matchedItem?.metadata
            if resolvedText.isEmpty, let matchedItem, matchedItem.isInteractive, !(matchedItem.isImageOnly && matchedItem.uiLabelText == nil) {
                let fallbackLabel = (matchedItem.uiLabelText?.isEmpty == false ? matchedItem.uiLabelText! : matchedItem.accessibilityLabel)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                // UIKit can expose a spoken title on multiple wrappers of
                // the same painted label (notably UIAlertController).
                func hasPaintedLabel(_ view: UIView) -> Bool {
                    if view.isHidden || view.alpha <= 0.001 { return false }
                    if let label = view as? UILabel, label.text == fallbackLabel { return true }
                    return view.subviews.contains(where: hasPaintedLabel)
                }
                if !fallbackLabel.isEmpty, (layer.delegate as? UIView).map({ !hasPaintedLabel($0) }) ?? true {
                    resolvedText = fallbackLabel
                }
            }
            let effectiveHasText = !resolvedText.isEmpty

            let isDivider = !isRoot && !effectiveHasText && windowFramePt.height > 0 && windowFramePt.height <= 1.5 && windowFramePt.width >= 120
            let isIcon = !isRoot && !effectiveHasText && (
                (layer.delegate is UIImageView)
                || (matchedItem?.isImageOnly == true)
                || (layer.contents != nil && windowFramePt.width >= 10 && windowFramePt.width <= 44 && windowFramePt.height >= 10 && windowFramePt.height <= 44)
            )
            let isInteractive = matchedItem?.isInteractive ?? ((layer.delegate as? UIControl)?.isEnabled == true)

            var currentNodeIdForChildren = parentNodeId
            if !isRoot && (effectiveHasText || isDivider || isIcon || isInteractive || meta != nil) {
                let nodeId = nextNodeId(meta?.nodeId)
                currentNodeIdForChildren = nodeId

                let componentName = (meta?.swiftComponentName.isEmpty == false)
                    ? meta!.swiftComponentName
                    : ((matchedItem?.uiViewClassName.isEmpty == false) ? matchedItem!.uiViewClassName : layerClassName)

                let visualOrigin = (layer.delegate is UILabel || layer.delegate is UIControl)
                    ? "ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL"
                    : (meta?.visualOrigin ?? "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION")

                let sourceLocation: ProtoSourceCodeLocation? = {
                    guard let meta, (!meta.sourceFile.isEmpty || meta.sourceLine > 0) else { return nil }
                    return ProtoSourceCodeLocation(
                        relativeFilePath: meta.sourceFile,
                        startLine: meta.sourceLine,
                        startColumn: meta.sourceColumn,
                        endLine: meta.endLine,
                        endColumn: meta.endColumn
                    )
                }()

                let effectiveCopyKey = !effectiveHasText ? "" :
                    (meta?.copyKey.isEmpty == false ? meta!.copyKey : source?.copyKey ?? "")
                let effectiveTextSourceKind: String = {
                    if !effectiveHasText {
                        return "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED"
                    }
                    if let metaKind = meta?.textSourceKind, metaKind != "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED" {
                        return metaKind
                    }
                    if !hasText { return "ELEMENT_TEXT_SOURCE_KIND_SYSTEM_LABEL" }
                    return effectiveCopyKey.isEmpty
                        ? "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA"
                        : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY"
                }()

                let resolvedNodeId = takeSemanticAnchorId(for: reportedBoxRect) ?? nodeId
                emittedElementBoxes.append(
                    ProtoRenderedElementBox(
                        node_id: resolvedNodeId,
                        parent_node_id: (meta?.parentNodeId.isEmpty == false) ? meta!.parentNodeId : parentNodeId,
                        frame_pt: ProtoRectPoints(rect: reportedBoxRect),
                        swift_component_name: componentName,
                        visual_origin: visualOrigin,
                        text_source_kind: effectiveTextSourceKind,
                        copy_key: effectiveCopyKey,
                        rendered_text: resolvedText,
                        intrinsic_text_width_pt: ProtoNumberFormatter.round2(intrinsicWidthPt),
                        is_text_truncated: isTruncated,
                        corner_radius_pt: ProtoNumberFormatter.round2(Double(layer.cornerRadius)),
                        font_size_pt: ProtoNumberFormatter.round2(fontSizePt),
                        is_interactive: isInteractive,
                        horizontal_alignment_mode: classifyHorizontalAlignment(framePt: reportedBoxRect),
                        design_token_names: (meta?.designTokenNames ?? []) + (source?.designTokens ?? []),
                        source_location: sourceLocation,
                        is_clipped: isClipped,
                        component_instance_id: source?.componentInstanceId ?? matchComponentInstanceId(
                            for: reportedBoxRect,
                            isFixedChrome: isTabChrome || (matchedItem?.isInsideTabBar == true)
                                || (isRectInsideFixedChrome(reportedBoxRect) && (layer.delegate is UILabel || layerClassName == "_UILabelLayer" || layerClassName == "_UIMultiLayer"))
                        ),
                        control_id: meta?.controlId ?? "",
                        first_baseline_y_pt: layoutIndex.flatMap { initialTextLayouts[$0].firstBaselinePt }
                    )
                )
                if hasText {
                    emittedTextRects.append(reportedBoxRect)
                }
            }

            if layer.delegate is UIStepper { return }
            // Once a UILabel has emitted its own text box, skip internal _UILabelLayer / _UIMultiLayer
            // backing sublayers to prevent duplicate text entries and inflated rail counts (e.g. on alerts).
            if (layer.delegate is UILabel || layer.delegate is UITextField) && effectiveHasText {
                return
            }

            let visibleSublayers = (layer.sublayers ?? [])
                .filter { !$0.isHidden && $0.opacity > 0.001 && $0.bounds.width > 0.5 && $0.bounds.height > 0.5 }
                .sorted { $0.zPosition < $1.zPosition }
            for sub in visibleSublayers {
                walkNativeLayer(sub, isRoot: false, parentNodeId: currentNodeIdForChildren, inTabBar: isTabChrome,
                                inScroll: inScroll || layer === clippedScroll?.layer)
            }
        }

        walkNativeLayer(foregroundRootView.layer, isRoot: true, parentNodeId: "")

        // A control's identity belongs to its compiler anchor, never to an
        // overlapping label, glyph or native control. UIKit can establish
        // that the tab bar intercepts the centre, but a hosting view hit
        // does not establish which SwiftUI recogniser would handle a tap.
        func hitInterceptedByTabBar(_ frame: CGRect) -> Bool {
            guard activeWindow === window else { return false }
            var hit = window.hitTest(CGPoint(x: frame.midX, y: frame.midY), with: nil)
            while let view = hit {
                if view is UITabBar { return true }
                hit = view.superview
            }
            return false
        }

        func emitControls(_ controls: [ResolvedControlBounds], step: UInt32, viewport: CGRect,
                          native: [HarvestedViewMetadata]) {
            let byIdentifier = Dictionary(grouping: native.filter {
                $0.isInteractive && !$0.isInsideTabBar && $0.accessibilityIdentifier != nil
            }, by: { $0.accessibilityIdentifier! })
            for ctrl in controls where !ctrl.controlId.isEmpty {
                let layout = windowRect(ctrl.framePt)
                var r = layout
                // A toolbar uses its own hosting space. UIKit can expose
                // both a button and its enclosing item with the same ID.
                let matches = byIdentifier[ctrl.accessibilityIdentifier] ?? []
                let bars = matches.filter(\.isInsideToolbar)
                let inToolbar = !bars.isEmpty
                if let outer = bars.first(where: { item in
                    bars.allSatisfy { item.frameInWindowPt.insetBy(dx: -1, dy: -1).contains($0.frameInWindowPt) }
                }) {
                    r = outer.frameInWindowPt
                } else if matches.count == 1, let frame = matches.first?.frameInWindowPt,
                          frame.insetBy(dx: -1, dy: -1).contains(layout) {
                    r = frame
                }
                let centre = CGPoint(x: r.midX, y: r.midY)
                guard r.width > 1, r.height > 1, viewport.intersects(r) else { continue }
                let interactive = ctrl.isEnabled && viewport.contains(centre) && !hitInterceptedByTabBar(r)
                let resolvedControlId = takeSemanticAnchorId(for: r) ?? nextNodeId(nil)
                emittedElementBoxes.append(
                    ProtoRenderedElementBox(
                        node_id: resolvedControlId,
                        parent_node_id: "",
                        frame_pt: ProtoRectPoints(rect: r),
                        swift_component_name: inToolbar ? "_UIBarButtonItem" : "SwiftUI.Control",
                        visual_origin: "ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL",
                        text_source_kind: "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED",
                        copy_key: "",
                        rendered_text: "",
                        intrinsic_text_width_pt: 0,
                        is_text_truncated: false,
                        corner_radius_pt: 0,
                        font_size_pt: 0,
                        is_interactive: interactive,
                        horizontal_alignment_mode: classifyHorizontalAlignment(framePt: r),
                        design_token_names: [],
                        source_location: nil,
                        component_instance_id: ctrl.componentInstanceId,
                        control_id: ctrl.controlId,
                        record_id: ctrl.recordId,
                        trailing_guide: StebeExporterJobRegistry.trailingGuides.contains(ctrl.controlId),
                        layout_frame_pt: inToolbar || r == layout ? nil : ProtoRectPoints(rect: layout),
                        scroll_step_index: step
                    )
                )
            }
        }

        func coalesceComponentInstances(
            _ bounds: [ResolvedComponentInstanceBounds],
            scrollStepIndex: UInt32
        ) -> [ProtoComponentInstanceBounds] {
            var order: [String] = []
            var grouped: [String: (name: String, recordId: String, rect: CGRect)] = [:]
            for cb in bounds {
                if let existing = grouped[cb.instanceId] {
                    grouped[cb.instanceId] = (
                        name: existing.name,
                        recordId: existing.recordId.isEmpty ? cb.recordId : existing.recordId,
                        rect: existing.rect.union(cb.framePt)
                    )
                } else {
                    order.append(cb.instanceId)
                    grouped[cb.instanceId] = (name: cb.componentName, recordId: cb.recordId, rect: cb.framePt)
                }
            }
            return order.compactMap { id in
                guard let g = grouped[id] else { return nil }
                return ProtoComponentInstanceBounds(
                    instance_id: id,
                    component_name: g.name,
                    record_id: g.recordId,
                    frame_pt: ProtoRectPoints(rect: g.rect),
                    scroll_step_index: scrollStepIndex
                )
            }
        }

        // Record step 0 component instance bounds and run dynamic multi-offset ScrollGeometry capture when scrollable.
        var allComponentInstances: [ProtoComponentInstanceBounds] = coalesceComponentInstances(
            initialComponentBounds,
            scrollStepIndex: 0
        )
        var scrollRegions: [ProtoScrollRegionCapture] = []
        var extraPngImages: [(filename: String, image: UIImage)] = []
        let initialConsumedSemanticAnchors = consumedSemanticAnchors

        if let sv = primaryScroll {
            let viewportInActive = sv.convert(sv.bounds, to: activeWindow)
            let viewportFramePt = (activeWindow === window)
                ? viewportInActive
                : activeWindow.convert(viewportInActive, to: window)
            let minY = -sv.adjustedContentInset.top
            let originalOffset = sv.contentOffset
            var currentOffsetY = originalOffset.y
            var dynamicMaxY = max(minY, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
            // Cover the *visible* band, including lists that end above a
            // separate action row. A viewport-sized stride leaves blind seams.
            let visibleBand = viewportFramePt.inset(by: sv.adjustedContentInset)
            let stepDelta = max(1.0, visibleBand.height * 0.85)
            let maxScrollSteps = 20

            if dynamicMaxY > minY + 4.0 {
                var offsetFrames: [ProtoScrollOffsetFrame] = []
                var stepImages: [(offsetY: CGFloat, image: UIImage)] = []
                var pinnedBottom: CGRect?
                var coverage = ScrollTextCoverage()
                var header: ResolvedComponentInstanceBounds?
                for text in initialTrackedTexts where text.framePt.maxY > visibleBand.maxY {
                    let match = matchTextLayout(for: text.framePt, in: initialTextLayouts, excluding: [])
                    _ = coverage.observe(text, frame: text.framePt, delta: 0, visible: visibleBand,
                                         truncated: match.map { initialTextLayouts[$0].isTruncated } ?? false)
                }
                var seenContentText = emittedElementBoxes.compactMap { box -> (String, String, Double, Double)? in
                    let f = box.frame_pt
                    guard !box.rendered_text.isEmpty,
                          viewportFramePt.contains(CGPoint(x: f.x + f.width / 2, y: f.y + f.height / 2)) else { return nil }
                    return (box.rendered_text, box.component_instance_id, f.x, f.y)
                }

                let step0File = "\(job.artifactStem).reference.png"
                if let refImg = referenceImage {
                    stepImages.append((offsetY: currentOffsetY, image: refImg))
                }
                offsetFrames.append(
                    ProtoScrollOffsetFrame(
                        step_index: 0,
                        offset_y_pt: ProtoNumberFormatter.round2(Double(max(0, currentOffsetY - minY))),
                        frame_png_path: referenceImage != nil ? step0File : ""
                    )
                )

                var stepIdx: UInt32 = 0
                while currentOffsetY < dynamicMaxY - 1.0 && Int(stepIdx) < maxScrollSteps {
                    stepIdx += 1
                    // A long paragraph can straddle two captures without ever
                    // fitting either. Advance less when the next cut would
                    // lose its first lines, preserving the usual top overlap.
                    let contentTop = max(visibleBand.minY, header?.framePt.maxY ?? visibleBand.minY)
                    var advance = min(stepDelta, max(1, visibleBand.maxY - contentTop - 2))
                    for text in activeCollector?.trackedTexts ?? [] {
                        let frame = windowRect(text.framePt)
                        let height = visibleBand.maxY - contentTop
                        guard frame.minY > contentTop, frame.minY < visibleBand.maxY,
                              frame.maxY > visibleBand.maxY + 1, frame.height < height else { continue }
                        let overlap = height - max(stepDelta, frame.height)
                        let shift = frame.minY - contentTop - max(0, overlap)
                        if shift > 1 { advance = min(advance, shift) }
                    }
                    let targetY = min(dynamicMaxY, currentOffsetY + advance)
                    let previousBounds = activeCollector?.componentBounds ?? []
                    let previousControls = activeCollector?.trackedControls ?? []
                    let previousTexts = activeCollector?.trackedTexts ?? []
                    sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: targetY), animated: false)
                    window.setNeedsLayout()
                    window.layoutIfNeeded()
                    CATransaction.flush()
                    RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
                    window.layoutIfNeeded()
                    CATransaction.flush()

                    // UIKit updates contentOffset before SwiftUI publishes its
                    // anchors. A stale snapshot makes every row appear pinned.
                    // Never infer that a particular row moved from the offset.
                    let hasPreviousScrollSnapshot = !previousBounds.isEmpty
                        || !previousControls.isEmpty
                        || !previousTexts.isEmpty
                    if let activeCollector, hasPreviousScrollSnapshot,
                       abs(sv.contentOffset.y - currentOffsetY) > 1 {
                        let deadline = Date(timeIntervalSinceNow: max(0.15, job.settleDelaySeconds))
                        while activeCollector.componentBounds == previousBounds && activeCollector.trackedControls == previousControls
                                && activeCollector.trackedTexts == previousTexts && Date() < deadline {
                            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))
                            window.layoutIfNeeded()
                            CATransaction.flush()
                        }
                    } else if !hasPreviousScrollSnapshot {
                        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.008))
                    }

                    // A tab or sheet has its own hosting view. Its new anchors
                    // can arrive before lazy rows or a pinned bar have painted.
                    // Invalidate the actual chain that owns the scrolled view.
                    var ancestor: UIView? = sv
                    while let view = ancestor {
                        view.setNeedsLayout()
                        ancestor = view.superview
                    }
                    activeWindow.layoutIfNeeded()
                    window.layoutIfNeeded()
                    CATransaction.flush()
                    let actualY = sv.contentOffset.y
                    dynamicMaxY = max(minY, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)

                    let stepFile = "\(job.artifactStem).scroll_step_\(stepIdx).png"
                    let stepImg = job.captureReferencePng
                        ? compositeNativeWindowsImage(primaryWindow: window, scale: nativeCaptureScale)
                        : nil
                    if let stepImg {
                        stepImages.append((offsetY: actualY, image: stepImg))
                    }
                    offsetFrames.append(
                        ProtoScrollOffsetFrame(
                            step_index: stepIdx,
                            offset_y_pt: ProtoNumberFormatter.round2(Double(max(0, actualY - minY))),
                            frame_png_path: stepImg != nil ? stepFile : ""
                        )
                    )

                    if let activeCollector {
                        activeSemanticAnchors = activeCollector.semanticAnchors.map { anchor in
                            sheet == nil
                                ? anchor
                                : ResolvedSemanticAnchor(semanticId: anchor.semanticId, framePt: windowRect(anchor.framePt))
                        }
                        consumedSemanticAnchors = []
                        // Root preferences flatten the scroll content and its siblings.
                        // Outside the scroll clip only keep anchors that stayed put
                        // when we observed the next viewport. Do this before using
                        // those preferences to fill gaps in the native layer tree.
                        if stepIdx == 1, let clip = scrollClip, abs(actualY - originalOffset.y) > 1 {
                            func outside(_ frame: CGRect) -> Bool {
                                !clip.contains(CGPoint(x: frame.midX, y: frame.midY))
                            }
                            let nextTexts = activeCollector.trackedTexts
                            initialTrackedTexts.removeAll { item in
                                outside(item.framePt) && !nextTexts.contains {
                                    $0.text == item.text && $0.componentInstanceId == item.componentInstanceId &&
                                        windowRect($0.framePt) == item.framePt
                                }
                            }
                            initialTrackedControls.removeAll { item in
                                outside(windowRect(item.framePt)) && !activeCollector.trackedControls.contains(item)
                            }
                            // Keep all component positions in the scroll history,
                            // but never use a clipped one to identify a sibling.
                            initialComponentBounds.removeAll { item in
                                !clip.intersects(item.framePt) && !activeCollector.componentBounds.contains {
                                    $0.instanceId == item.instanceId && windowRect($0.framePt) == item.framePt
                                }
                            }
                            let nextLayouts = activeCollector.textLayouts.map { windowRect($0.windowRectPt) }
                            for (i, entry) in initialTextLayouts.enumerated() where outside(entry.windowRectPt) {
                                if !nextLayouts.contains(entry.windowRectPt) { clippedTextLayoutIndices.insert(i) }
                            }
                        }
                        let shiftedStepComponents = activeCollector.componentBounds.map { cb in
                            sheet == nil
                                ? cb
                                : ResolvedComponentInstanceBounds(
                                    instanceId: cb.instanceId,
                                    componentName: cb.componentName,
                                    recordId: cb.recordId,
                                    framePt: windowRect(cb.framePt)
                                )
                        }
                        allComponentInstances.append(
                            contentsOf: coalesceComponentInstances(shiftedStepComponents, scrollStepIndex: stepIdx)
                        )
                        header = pinnedHeader(in: viewportFramePt, initial: initialComponentBounds,
                                              current: shiftedStepComponents, initialControls: initialTrackedControls,
                                              controls: activeCollector.trackedControls)
                        if let header, let image = stepImg?.cgImage {
                            let pixels = header.framePt.applying(CGAffineTransform(scaleX: nativeCaptureScale, y: nativeCaptureScale))
                            if let bar = image.cropping(to: pixels.integral) {
                                let path = "\(job.artifactStem).header_\(stepIdx).png"
                                extraPngImages.append((filename: path, image: UIImage(cgImage: bar, scale: nativeCaptureScale, orientation: .up)))
                                offsetFrames[Int(stepIdx)].pinned_top_pt = ProtoRectPoints(rect: header.framePt)
                                offsetFrames[Int(stepIdx)].pinned_top_png_path = path
                                offsetFrames[Int(stepIdx)].pinned_instance_id = header.instanceId
                            }
                        }
                        if !activeCollector.trackedControls.isEmpty {
                            let stepMetadata = ViewAndAccessibilityMetadataHarvester.harvest(
                                from: foregroundRootView, in: activeWindow, primaryWindow: window
                            )
                            emitControls(activeCollector.trackedControls, step: stepIdx,
                                         viewport: visibleBand.intersection(window.bounds), native: stepMetadata)
                        }
                    }

                    // Capture below-the-fold lazily virtualized text elements that materialize on scroll.
                    let scrollDeltaY = actualY - originalOffset.y
                    if scrollDeltaY > 1.0, let activeCollector {
                        let layouts = activeCollector.textLayouts.map(resolveLayout)
                        var consumed = Set<Int>()
                        for tt in activeCollector.trackedTexts {
                            let trimmed = tt.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { continue }
                            let shifted = windowRect(tt.framePt)
                            guard shifted.width > 1, shifted.height > 1, shifted.intersects(viewportFramePt) else { continue }
                            // Text fixed by safeAreaInset doesn't travel with
                            // its list. Keep the original label and pin its
                            // measured strip in the viewer and the stitcher.
                            if initialTrackedTexts.contains(where: {
                                $0.text == tt.text && $0.componentInstanceId == tt.componentInstanceId &&
                                    abs($0.framePt.minY - shifted.minY) < 1 &&
                                    abs($0.framePt.minX - shifted.minX) < 1
                            }) {
                                if shifted.minY >= visibleBand.maxY - 1, shifted.midY < viewportFramePt.maxY,
                                   !fixedChromeRects.contains(where: { $0.minY <= visibleBand.maxY + 1 && $0.maxY >= shifted.maxY }) {
                                    let strip = CGRect(x: viewportFramePt.minX, y: visibleBand.maxY,
                                                       width: viewportFramePt.width, height: sv.adjustedContentInset.bottom)
                                    pinnedBottom = strip
                                }
                                continue
                            }
                            let unscrolled = CGRect(
                                x: shifted.minX,
                                y: shifted.minY + scrollDeltaY,
                                width: shifted.width,
                                height: shifted.height
                            )
                            let dup = seenContentText.contains { ex in
                                ex.0 == trimmed && ex.1 == tt.componentInstanceId &&
                                    abs(ex.2 - unscrolled.minX) <= 1 && abs(ex.3 - unscrolled.minY) <= 8
                            }
                            if dup { continue }
                            // A pinned title can overlap a paragraph. Only its
                            // own layout supplies a caption's truncation flag.
                            let index = matchTextLayout(for: shifted, in: layouts, excluding: consumed)
                            if let index { consumed.insert(index) }
                            var visible = visibleBand
                            if let header, tt.componentInstanceId != header.instanceId,
                               !tt.componentInstanceId.hasPrefix(header.instanceId + "/") {
                                visible = visible.divided(atDistance: max(0, header.framePt.maxY - visible.minY), from: .minYEdge).remainder
                            }
                            guard let observation = coverage.observe(tt, frame: shifted, delta: scrollDeltaY, visible: visible,
                                                                    truncated: index.map { layouts[$0].isTruncated } ?? false)
                            else { continue }
                            seenContentText.append((trimmed, tt.componentInstanceId, unscrolled.minX, unscrolled.minY))
                            emittedElementBoxes.append(
                                ProtoRenderedElementBox(
                                    node_id: takeSemanticAnchorId(for: observation.frame) ?? nextNodeId(nil),
                                    parent_node_id: "",
                                    frame_pt: ProtoRectPoints(rect: observation.frame),
                                    swift_component_name: "SwiftUI.Text",
                                    visual_origin: "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION",
                                    text_source_kind: tt.copyKey.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA" : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY",
                                    copy_key: tt.copyKey,
                                    rendered_text: trimmed,
                                    intrinsic_text_width_pt: ProtoNumberFormatter.round2(Double(unscrolled.width)),
                                    is_text_truncated: observation.truncated,
                                    corner_radius_pt: 0,
                                    font_size_pt: ProtoNumberFormatter.round2(Double(min(unscrolled.height * 0.78, 34.0))),
                                    is_interactive: false,
                                    horizontal_alignment_mode: classifyHorizontalAlignment(framePt: unscrolled),
                                    design_token_names: tt.designTokens,
                                    source_location: nil,
                                    is_clipped: false,
                                    component_instance_id: tt.componentInstanceId,
                                    control_id: "",
                                    first_baseline_y_pt: index.flatMap { layouts[$0].firstBaselinePt },
                                    scroll_step_index: stepIdx
                                )
                            )
                        }
                    }

                    if abs(actualY - currentOffsetY) < 1.0 {
                        break
                    }
                    currentOffsetY = actualY
                }

                var fullContentPngPath = ""
                let topBar: CGFloat = fixedChromeRects
                    .filter { $0.midY < window.bounds.height * 0.5 }
                    .map { $0.maxY }
                    .max() ?? 0
                let bottomFixedChromeMinY: CGFloat? = fixedChromeRects
                    .filter { $0.midY >= window.bounds.height * 0.5 }
                    .map { $0.minY }
                    .min()
                if stepImages.count == offsetFrames.count && currentOffsetY >= dynamicMaxY - 1,
                   let stitched = stitchScrollContentImage(
                       stepImages: stepImages,
                       frames: offsetFrames,
                       viewportRectPt: viewportFramePt,
                       windowSizePt: window.bounds.size,
                       scale: nativeCaptureScale,
                       // The inset includes native search drawers. Using just
                       // the navigation bar stamps a new drawer on every tile.
                       topFixedChromeMaxY: max(topBar, visibleBand.minY),
                       bottomFixedChromeMinY: pinnedBottom?.minY ?? bottomFixedChromeMinY
                   )
                {
                    fullContentPngPath = "\(job.artifactStem).scroll_full.png"
                    extraPngImages.append((filename: fullContentPngPath, image: stitched))
                    // The single continuous image and the recorded offsets
                    // also supply every below-the-fold component crop.
                    for i in offsetFrames.indices where i > 0 { offsetFrames[i].frame_png_path = "" }
                } else {
                    for (step, frame) in zip(stepImages.dropFirst(), offsetFrames.dropFirst().filter({ !$0.frame_png_path.isEmpty })) {
                        extraPngImages.append((filename: frame.frame_png_path, image: step.image))
                    }
                }

                let finalContentWidth = Double(sv.contentSize.width)
                let finalContentHeight = Double(sv.contentSize.height)
                let finalMaxOffsetY = Double(max(0, dynamicMaxY - minY))
                let finalInsets = sv.adjustedContentInset

                sv.setContentOffset(originalOffset, animated: false)
                window.layoutIfNeeded()
                CATransaction.flush()

                scrollRegions.append(
                    ProtoScrollRegionCapture(
                        scroll_id: "scroll-0",
                        viewport_frame_pt: ProtoRectPoints(rect: viewportFramePt),
                        content_width_pt: ProtoNumberFormatter.round2(finalContentWidth),
                        content_height_pt: ProtoNumberFormatter.round2(finalContentHeight),
                        max_offset_y_pt: ProtoNumberFormatter.round2(finalMaxOffsetY),
                        content_insets_pt: ProtoEdgeInsetsPoints(insets: finalInsets),
                        offset_frames: offsetFrames,
                        full_content_png_path: fullContentPngPath,
                        pinned_bottom_pt: pinnedBottom.map { ProtoRectPoints(rect: $0) }
                    )
                )
            }
        }

        activeSemanticAnchors = initialSemanticAnchors
        consumedSemanticAnchors = initialConsumedSemanticAnchors

        let topSafeFloorPt: CGFloat = job.deviceProfile.safeAreaInsetsPt.top > 0
            ? CGFloat(max(0, job.deviceProfile.safeAreaInsetsPt.top - 8.0))
            : 0
        func hasPushedNavigationStack(in view: UIView) -> Bool {
            var stack: [UIView] = [view]
            while let v = stack.popLast() {
                if let vc = v.next as? UINavigationController, vc.viewControllers.count > 1 {
                    return true
                }
                stack.append(contentsOf: v.subviews)
            }
            return false
        }
        let isPushedNavScreen = hasPushedNavigationStack(in: foregroundRootView)
        // On Mac Catalyst, SwiftUI populates foreground AccessibilityNodes; on iOS Simulator without VoiceOver,
        // SwiftUI accessibilityElements are empty so we must never discard Text.LayoutKey entries for lack of AX text.
        let hasForegroundSwiftUIAccessibility = harvestedMetadata.contains {
            !$0.isInsideTabBar && $0.uiLabelText == nil && !$0.accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        // Surface unmatched foreground Text.LayoutKey entries (e.g. Metal-rendered RBLayer SwiftUI Text
        // whose text lives in harvested accessibility metadata, or any truncated/clipped SwiftUI Text)
        // while excluding occluded root-view ghosts that NavigationStack keeps off-left / under topViewController.
        var foregroundVisibleTextLayoutIndices = Set<Int>()
        for (idx, entry) in initialTextLayouts.enumerated() {
            if clippedTextLayoutIndices.contains(idx) { continue }
            let r = entry.windowRectPt
            guard r.width > 1, r.height > 1,
                  r.minX >= -1, r.maxX <= window.bounds.width + 1,
                  r.minY >= topSafeFloorPt, r.maxY <= window.bounds.height + 1
            else { continue }

            if consumedTextLayoutIndices.contains(idx) {
                foregroundVisibleTextLayoutIndices.insert(idx)
                continue
            }

            // Check if a harvested accessibility text node matches this exact Text.LayoutKey rect
            // (either tight IoU, tight single-row container, or smallest enclosing combined accessibility element).
            var matchedText = ""
            var bestTextScore: Double = 0
            var fallbackContainingText = ""
            var fallbackContainingArea = Double.greatestFiniteMagnitude
            let rArea = max(1.0, Double(r.width * r.height))
            for (itemIdx, item) in harvestedMetadata.enumerated() {
                if item.isInsideTabBar { continue }
                if isPushedNavScreen && consumedHarvestedIndices.contains(itemIdx) { continue }
                if item.isImageOnly && item.uiLabelText == nil { continue }
                if item.isInteractive && item.uiLabelText == nil
                    && item.frameInWindowPt.width <= 48 && item.frameInWindowPt.height <= 48
                {
                    continue
                }
                let cand = (item.uiLabelText?.isEmpty == false ? item.uiLabelText! : item.accessibilityLabel)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cand.isEmpty, cand != "Toolbar", item.frameInWindowPt.minY >= topSafeFloorPt else { continue }
                let ir = r.intersection(item.frameInWindowPt)
                guard !ir.isNull, ir.width > 1, ir.height > 1 else { continue }
                let interArea = Double(ir.width * ir.height)
                let candArea = max(1.0, Double(item.frameInWindowPt.width * item.frameInWindowPt.height))
                let iou = interArea / max(1.0, rArea + candArea - interArea)
                let contain = interArea / rArea
                let isSingleRowContainer = contain >= 0.85
                    && item.frameInWindowPt.height <= max(72.0, r.height * 2.5)
                    && candArea <= rArea * 40.0
                if iou >= 0.35 || isSingleRowContainer {
                    let score = iou * 0.7 + contain * 0.3 + (1.0 / (1.0 + candArea / 1000.0)) * 0.1
                    if score > bestTextScore {
                        bestTextScore = score
                        matchedText = cand
                    }
                } else if contain >= 0.85 && candArea < fallbackContainingArea {
                    fallbackContainingArea = candArea
                    fallbackContainingText = cand
                }
            }
            if matchedText.isEmpty && !fallbackContainingText.isEmpty {
                matchedText = fallbackContainingText
            }

            // On a pushed NavigationStack screen when SwiftUI accessibility nodes are populated (Mac Catalyst),
            // occluded previous view controllers still bubble Text.LayoutKey preferences up to the root host;
            // skip entries that have no foreground accessibility/layer match on the active topViewController.
            if isPushedNavScreen && hasForegroundSwiftUIAccessibility && matchedText.isEmpty {
                continue
            }

            let trackedTextMatch = trackedText(for: r, displaying: matchedText)
            let allocated = trackedTextMatch?.framePt ?? r
            let entryClipped = r.width > allocated.width + 2 || r.height > allocated.height + 2
            let finalText = trackedTextMatch?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? matchedText
            let finalCopyKey = trackedTextMatch?.copyKey ?? ""

            foregroundVisibleTextLayoutIndices.insert(idx)
            consumedTextLayoutIndices.insert(idx)
            let nodeId = takeSemanticAnchorId(for: r) ?? nextNodeId(nil)
            let boxText = !finalText.isEmpty
                ? finalText
                : (entry.isTruncated ? "…" : (entryClipped ? "[clipped text]" : "SwiftUI.Text"))
            emittedElementBoxes.append(
                ProtoRenderedElementBox(
                    node_id: nodeId,
                    parent_node_id: "",
                    frame_pt: ProtoRectPoints(rect: r),
                    swift_component_name: "SwiftUI.Text",
                    visual_origin: "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION",
                    text_source_kind: finalCopyKey.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA" : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY",
                    copy_key: finalCopyKey,
                    rendered_text: boxText,
                    intrinsic_text_width_pt: ProtoNumberFormatter.round2(Double(entry.typographicRectPt.width)),
                    is_text_truncated: entry.isTruncated,
                    corner_radius_pt: 0,
                    font_size_pt: ProtoNumberFormatter.round2(Double(min(entry.typographicRectPt.height * 0.78, 34.0))),
                    is_interactive: false,
                    horizontal_alignment_mode: classifyHorizontalAlignment(framePt: r),
                    design_token_names: trackedTextMatch?.designTokens ?? [],
                    source_location: nil,
                    is_clipped: entryClipped,
                    component_instance_id: trackedTextMatch?.componentInstanceId ?? "",
                    first_baseline_y_pt: entry.firstBaselinePt
                )
            )
            emittedTextRects.append(r)
        }

        // Emit any onscreen tracked SwiftUI text anchor that wasn't already covered by a CGDrawingLayer,
        // UILabel, or Text.LayoutKey box so compiler-tracked UTF-8 text and copy_key are never lost.
        for tt in initialTrackedTexts {
            let trimmed = tt.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let r = tt.framePt
            guard !trimmed.isEmpty,
                  r.width > 1, r.height > 1,
                  r.minX >= -1, r.maxX <= window.bounds.width + 1,
                  r.minY >= topSafeFloorPt, r.maxY <= window.bounds.height + 1
            else { continue }
            if isPushedNavScreen && hasForegroundSwiftUIAccessibility {
                let hasForegroundOverlap = harvestedMetadata.contains { item in
                    !item.isInsideTabBar && !r.intersection(item.frameInWindowPt).isNull
                }
                if !hasForegroundOverlap { continue }
            }
            let rArea = max(1.0, Double(r.width * r.height))
            let alreadyCovered = emittedTextRects.contains { existing in
                let inter = r.intersection(existing)
                guard !inter.isNull, inter.width > 1, inter.height > 1 else { return false }
                let interArea = Double(inter.width * inter.height)
                let exArea = max(1.0, Double(existing.width * existing.height))
                let iou = interArea / max(1.0, rArea + exArea - interArea)
                return iou >= 0.35 || (interArea / rArea) >= 0.70 || (interArea / exArea) >= 0.70
            }
            if alreadyCovered { continue }
            let nodeId = takeSemanticAnchorId(for: r) ?? nextNodeId(nil)
            emittedElementBoxes.append(
                ProtoRenderedElementBox(
                    node_id: nodeId,
                    parent_node_id: "",
                    frame_pt: ProtoRectPoints(rect: r),
                    swift_component_name: "SwiftUI.Text",
                    visual_origin: "ELEMENT_VISUAL_ORIGIN_SCREEN_LOCAL_COMPOSITION",
                    text_source_kind: tt.copyKey.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_SCENARIO_DATA" : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY",
                    copy_key: tt.copyKey,
                    rendered_text: trimmed,
                    intrinsic_text_width_pt: ProtoNumberFormatter.round2(Double(r.width)),
                    is_text_truncated: false,
                    corner_radius_pt: 0,
                    font_size_pt: ProtoNumberFormatter.round2(Double(min(r.height * 0.78, 34.0))),
                    is_interactive: false,
                    horizontal_alignment_mode: classifyHorizontalAlignment(framePt: r),
                    design_token_names: tt.designTokens,
                    source_location: nil,
                    is_clipped: false,
                    component_instance_id: tt.componentInstanceId
                )
            )
            emittedTextRects.append(r)
        }

        // Emit unconsumed interactive accessibility controls (e.g. SwiftUI Buttons / NavigationLinks / alert actions)
        // strictly from the foreground subtree so hit-target checks and canvas hotspots stay accurate without
        // duplicating inner text labels as overlapping text boxes.
        for (idx, item) in harvestedMetadata.enumerated() where !consumedHarvestedIndices.contains(idx) {
            guard item.isInteractive || item.metadata != nil else { continue }
            let framePt = item.frameInWindowPt
            guard framePt.width > 1, framePt.height > 1,
                  framePt.maxX >= 0, framePt.minX <= window.bounds.width,
                  framePt.maxY >= 0, framePt.minY <= window.bounds.height
            else { continue }

            let overlapsEmittedText = emittedTextRects.contains { r in
                let inter = r.intersection(framePt)
                return !inter.isNull && inter.width > 4 && inter.height > 4
            }
            // A floating toolbar can cover a scrolling row. Its native
            // spoken label is independent of the text underneath.
            let owner = initialTrackedControls.first { $0.accessibilityIdentifier == item.accessibilityIdentifier }
            let isToolbarButton = owner != nil && item.isInsideToolbar
            let boxText = (!isToolbarButton && (overlapsEmittedText || (item.isImageOnly && item.uiLabelText == nil)))
                ? ""
                : (item.uiLabelText ?? item.accessibilityLabel).trimmingCharacters(in: .whitespacesAndNewlines)
            let nodeId = takeSemanticAnchorId(for: framePt) ?? nextNodeId(item.metadata?.nodeId)
            let itemCopyKey = boxText.isEmpty ? "" : item.metadata?.copyKey ?? ""
            emittedElementBoxes.append(
                ProtoRenderedElementBox(
                    node_id: nodeId,
                    parent_node_id: item.metadata?.parentNodeId ?? "",
                    frame_pt: ProtoRectPoints(rect: framePt),
                    swift_component_name: item.metadata?.swiftComponentName.isEmpty == false ? item.metadata!.swiftComponentName : item.uiViewClassName,
                    visual_origin: item.metadata?.visualOrigin ?? "ELEMENT_VISUAL_ORIGIN_NATIVE_APPLE_CONTROL",
                    text_source_kind: boxText.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_UNSPECIFIED" : (itemCopyKey.isEmpty ? "ELEMENT_TEXT_SOURCE_KIND_SYSTEM_LABEL" : "ELEMENT_TEXT_SOURCE_KIND_EDITABLE_COPY"),
                    copy_key: itemCopyKey,
                    rendered_text: boxText,
                    intrinsic_text_width_pt: ProtoNumberFormatter.round2(item.uiLabelIntrinsicWidthPt),
                    is_text_truncated: item.uiLabelIsTruncated,
                    corner_radius_pt: 0,
                    font_size_pt: ProtoNumberFormatter.round2(item.uiLabelFontSizePt),
                    is_interactive: item.isInteractive && (item.isInsideTabBar || !hitInterceptedByTabBar(framePt)),
                    horizontal_alignment_mode: classifyHorizontalAlignment(framePt: framePt),
                    design_token_names: item.metadata?.designTokenNames ?? [],
                    source_location: nil,
                    is_clipped: false,
                    component_instance_id: owner?.componentInstanceId ?? matchComponentInstanceId(for: framePt, isFixedChrome: item.isInsideTabBar),
                    control_id: item.metadata?.controlId ?? ""
                )
            )
        }

        emitControls(initialTrackedControls, step: 0, viewport: window.bounds, native: harvestedMetadata)
        emittedElementBoxes.sort { $0.scroll_step_index < $1.scroll_step_index }
        let visibleTextLayouts = initialTextLayouts.enumerated().filter { idx, _ in
            foregroundVisibleTextLayoutIndices.contains(idx)
        }
        let realTextBoxes = emittedElementBoxes.filter {
            let t = $0.rendered_text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t != "SwiftUI.Text" && t != "[clipped text]"
        }
        let observedTextCount = UInt32(realTextBoxes.count)
        let expectedTextCount = max(job.expectedTextCount, UInt32(visibleTextLayouts.count))
        let textLayoutCaptured = (activeCollector?.hasReceivedTextLayoutCallback ?? false)
            || !initialTextLayouts.isEmpty
            || (activeTarget.isModalPresentation && sheet == nil && job.expectedSheetDepth == 0)

        let elementBoxes = ProtoRenderedScreenElementBoxes(
            screen_site_id: job.screenSiteId,
            state_id: job.stateId,
            device_profile_id: job.deviceProfile.profileId,
            appearance: job.appearance.rawValue,
            dynamic_type_size: job.dynamicTypePreset.rawValue,
            scenario_id: job.scenarioId,
            logical_width_pt: job.deviceProfile.logicalWidthPt,
            logical_height_pt: job.deviceProfile.logicalHeightPt,
            elements: emittedElementBoxes,
            component_instances: allComponentInstances,
            scroll_regions: scrollRegions,
            fixed_chrome_rects_pt: fixedChromeRects.map { ProtoRectPoints(rect: $0) },
            text_layout_captured: textLayoutCaptured,
            expected_text_count: expectedTextCount,
            observed_text_count: observedTextCount
        )

        let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)

        return ExportedScreenFragmentResult(
            fragmentHtml: "",
            elementBoxes: elementBoxes,
            referencePngData: nil,
            referenceImage: referenceImage,
            extraPngImages: extraPngImages,
            missingExpectedTexts: [],
            contentHash: "",
            vectorTextCount: 0,
            vectorPathCount: 0,
            gpuFallbackSliceCount: 0,
            exportDurationMs: elapsedMs
        )
    }

    private func prepareLayerScales(_ layer: CALayer, scale: CGFloat) {
        let scaleChanged = abs(layer.contentsScale - scale) > 0.001
            || abs(layer.rasterizationScale - scale) > 0.001
        if scaleChanged {
            layer.contentsScale = scale
            layer.rasterizationScale = scale
            if layer.delegate is UILabel || layer.delegate is UITextField
                || String(describing: type(of: layer)) == "CGDrawingLayer"
            {
                layer.setNeedsDisplay()
                layer.displayIfNeeded()
            }
        }
        layer.sublayers?.forEach { prepareLayerScales($0, scale: scale) }
    }
}
