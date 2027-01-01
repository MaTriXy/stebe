// Stebe Optical & Alignment Redliner
// Evaluates rendered iOS screens against principal-designer optical invariants:
//   0. Measurement coverage honesty (never award a clean verdict on blind/incomplete captures)
//   1. Minimal vertical rails & sibling leading-edge drift (excluding native iOS DatePicker / nav chrome)
//   2. Leading icon alignment to first text line (not multi-line block center)
//   3. Horizontal divider alignment to text rail
//   4. Scroll-aware floating bar clearance (OK_SCROLLABLE_CLEARED vs BAR_OVERLAP) & text overlap
//   5. Text truncation (TEXT_TRUNCATED), narrow-glyph clipping (TEXT_CLIPPED), & sub-44pt interactive targets
// Emits:
//   - Dense plain-text LLM critique (stdout -> layout.txt)
//   - Visual redline overlay PNG (layout.png)
//   - Structured Protobuf-compatible JSON report (--report-json -> layout_audit.pb via stebe.v1.LayoutAuditReport)
//
// Usage: optical-redline <export_dir> <output_png> [cols] [--report-json <path>] [--build-id <id>] [--expected-screens <path>] [--expected-appearances <csv>] [--cache-file <path>] [--no-contact-sheet]

import AppKit
import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct RectPt: Codable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var midX: Double { x + width / 2.0 }
    var midY: Double { y + height / 2.0 }
}

struct EdgeInsetsPt: Decodable {
    let top: Double?
    let leading: Double?
    let bottom: Double?
    let trailing: Double?
}

struct ComponentInstanceBox: Decodable {
    let instance_id: String?
    let component_name: String?
    let record_id: String?
    let frame_pt: RectPt
    let scroll_step_index: UInt32?
}

struct ScrollOffsetFrameBox: Decodable {
    let step_index: UInt32?
    let offset_y_pt: Double?
    let frame_png_path: String?
    let pinned_instance_id: String?
}

struct ScrollRegionBox: Decodable {
    let scroll_id: String?
    let viewport_frame_pt: RectPt
    let content_width_pt: Double?
    let content_height_pt: Double?
    let max_offset_y_pt: Double?
    let content_insets_pt: EdgeInsetsPt?
    let offset_frames: [ScrollOffsetFrameBox]?
    let full_content_png_path: String?
    let pinned_bottom_pt: RectPt?
}

struct ElementBox: Decodable {
    let node_id: String
    let parent_node_id: String?
    let frame_pt: RectPt
    let swift_component_name: String?
    let rendered_text: String?
    let is_text_truncated: Bool?
    let is_clipped: Bool?
    let font_size_pt: Double?
    let is_interactive: Bool?
    let component_instance_id: String?
    let control_id: String?
    let trailing_guide: Bool?
    let layout_frame_pt: RectPt?
    let first_baseline_y_pt: Double?
    let copy_key: String?
    let record_id: String?
    let scroll_step_index: UInt32?
    let design_token_names: [String]?

    var text: String { (rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var step: UInt32 { scroll_step_index ?? 0 }

    func belongsToComponent(_ id: String) -> Bool {
        component_instance_id == id || component_instance_id?.hasPrefix(id + "/") == true
    }
}

struct ScreenBoxes: Decodable {
    let screen_site_id: String
    let state_id: String?
    let device_profile_id: String?
    let appearance: String?
    let dynamic_type_size: String?
    let scenario_id: String?
    let logical_width_pt: Double
    let logical_height_pt: Double
    let elements: [ElementBox]
    let component_instances: [ComponentInstanceBox]?
    let scroll_regions: [ScrollRegionBox]?
    let fixed_chrome_rects_pt: [RectPt]?
    let text_layout_captured: Bool?
    let expected_text_count: UInt32?
    let observed_text_count: UInt32?
}

struct FlexibleManifestString: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else if let double = try? container.decode(Double.self) {
            value = String(double)
        } else {
            value = ""
        }
    }
}

struct ManifestEntry: Decodable {
    let screen_site_id: String
    let state_id: String?
    let device_profile_id: String?
    let appearance: String?
    let dynamic_type_size: String?
    let scenario_id: String?
    let element_boxes_json_path: String
    let reference_png_path: String?
    let capture_schema_version: FlexibleManifestString?
    let content_hash: String?
    let element_boxes_sha256: String?
}

struct ExpectedScreenSpec: Codable {
    let screen_site_id: String
    let state_id: String?
    let expected_text_count: UInt32?
    let expected_components: [String]?
    let expected_component_records: [String]?
    let expected_texts: [String]?
    let text_alternatives: [[String]]?
}

struct ExpectedScreensEnvelope: Decodable {
    let expected_appearances: [String]?
    let screens: [ExpectedScreenSpec]
}

// MARK: - Protobuf JSON Report Schema (stebe.v1.LayoutAuditReport)

struct AlignmentRailJSON: Encodable {
    let x_pt: Double
    let member_count: UInt32
    let min_y_pt: Double
    let max_y_pt: Double
    let member_node_ids: [String]
}

struct OpticalAuditFindingJSON: Encodable {
    let finding_id: String
    let severity: String
    let code: String
    let frame_pt: RectPt
    let affected_node_id: String
    let affected_component_name: String
    let summary: String
    let measured_value: String
    let expected_value: String
    let suggested_fix: String
    let scroll_step_index: UInt32
    let control_id: String
    let human_label: String
}

struct ScreenLayoutAuditJSON: Encodable {
    let screen_site_id: String
    let state_id: String
    let device_profile_id: String
    let appearance: String
    let dynamic_type_size: String
    let scenario_id: String
    let coverage_status: String
    let coverage_note: String
    let rails: [AlignmentRailJSON]
    let findings: [OpticalAuditFindingJSON]
}

struct LayoutAuditReportJSON: Encodable {
    let schema_version: UInt32
    let build_id: String
    let total_screens: UInt32
    let error_count: UInt32
    let warning_count: UInt32
    let incomplete_count: UInt32
    let screens: [ScreenLayoutAuditJSON]
}

// MARK: - Internal Audit Models

enum CoverageStatus: String, Codable {
    case complete = "MEASUREMENT_COVERAGE_STATUS_COMPLETE"
    case incomplete = "MEASUREMENT_COVERAGE_STATUS_INCOMPLETE"
    case blind = "MEASUREMENT_COVERAGE_STATUS_BLIND"
}

struct OpticalFinding: Codable {
    enum Severity: String, Codable {
        case error = "ERROR"
        case warn = "WARN"

        var protoName: String {
            switch self {
            case .error: return "AUDIT_SEVERITY_ERROR"
            case .warn: return "AUDIT_SEVERITY_WARNING"
            }
        }
    }

    let severity: Severity
    let code: String
    let rect: RectPt
    let affectedNodeId: String
    let affectedComponentName: String
    let detail: String
    let measuredValue: String
    let expectedValue: String
    let fix: String
    let scrollStepIndex: UInt32
    var controlID = ""
    var humanLabel = ""
}

struct Rail: Codable {
    let x: Double
    let count: Int
    let minY: Double
    let maxY: Double
    let memberNodeIds: [String]
}

struct ScreenAudit: Codable {
    let screenId: String
    let screenSiteId: String
    let stateId: String
    let deviceProfileId: String
    let appearance: String
    let dynamicTypeSize: String
    let scenarioId: String
    let titleLine: String
    let subtitleLine: String
    let widthPt: Double
    let heightPt: Double
    var pngPath: URL
    let coverageStatus: CoverageStatus
    let coverageNote: String
    let scrollableClearedCount: Int
    let rails: [Rail]
    var findings: [OpticalFinding]
}

func formatDeviceTag(_ profileId: String?) -> String? {
    guard let raw = profileId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    switch raw {
    case "iphone-17-pro": return "17 Pro"
    case "iphone-12-mini": return "12 mini"
    case "iphone-13-mini": return "13 mini"
    default: return raw
    }
}

func formatAppearanceTag(_ appearance: String?) -> String? {
    guard let raw = appearance?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    switch raw.lowercased() {
    case "light": return "Light"
    case "dark": return "Dark"
    default: return raw
    }
}

func formatDynamicTypeTag(_ dyn: String?) -> String? {
    guard let raw = dyn?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    switch raw.lowercased() {
    case "default": return "100%"
    case "accessibility_large": return "AX1"
    default: return raw
    }
}

func buildTileHeaderLines(for entry: ManifestEntry) -> (title: String, subtitle: String, logId: String) {
    let site = entry.screen_site_id
    let state = (entry.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let lastSiteSegment = site.split(separator: ".").last.map(String.init) ?? site
    let title: String
    if !state.isEmpty && state != lastSiteSegment && state != site {
        title = "\(site) · \(state)"
    } else {
        title = site
    }

    var metaParts: [String] = []
    if let dev = formatDeviceTag(entry.device_profile_id) { metaParts.append(dev) }
    if let app = formatAppearanceTag(entry.appearance) { metaParts.append(app) }
    if let dyn = formatDynamicTypeTag(entry.dynamic_type_size) { metaParts.append(dyn) }
    let subtitle = metaParts.joined(separator: " · ")

    let logId = subtitle.isEmpty ? title : "\(title) [\(subtitle)]"
    return (title, subtitle, logId)
}

func overlapRect(_ a: RectPt, _ b: RectPt) -> RectPt? {
    let ox = max(a.x, b.x)
    let oy = max(a.y, b.y)
    let rx = min(a.maxX, b.maxX)
    let ry = min(a.maxY, b.maxY)
    if rx - ox > 0 && ry - oy > 0 {
        return RectPt(x: ox, y: oy, width: rx - ox, height: ry - oy)
    }
    return nil
}

func rectContains(_ outer: RectPt, _ inner: RectPt, tolerance: Double = 2.0) -> Bool {
    inner.x >= outer.x - tolerance
        && inner.y >= outer.y - tolerance
        && inner.maxX <= outer.maxX + tolerance
        && inner.maxY <= outer.maxY + tolerance
}

func isNativeBarButtonChrome(_ componentName: String?) -> Bool {
    guard let name = componentName, !name.isEmpty else { return false }
    return name.contains("_UIButtonBarButton")
        || name.contains("_UIModernBarButton")
        || name.contains("UINavigationButton")
        || name.contains("UINavigationBar")
        || name.contains("_UIBackButtonContainerView")
        || name.contains("_UINavigationBarBackIndicatorView")
        || name.contains("_UINavigationBarTitleControl")
        || name.contains("_UINavigationBarModernPromptView")
        || name.contains("_UIBarButtonItem")
        || name.contains("UIAccessibilityBackButtonElement")
        || name.contains("_UITabButton")
        || name.contains("UITabBar")
        || name.contains("_UIToolbar")
        || name.contains("UIToolbar")
}

func isDatePickerClassName(_ name: String?) -> Bool {
    guard let name, !name.isEmpty else { return false }
    return name.contains("UIDatePicker")
        || name.contains("_UIDatePicker")
        || name.contains("_UICalendarDateView")
        || name.contains("CompactDateLabel")
        || name.contains("CompactTimeLabel")
        || name.contains("DatePicker")
}

func isNativeDatePickerElement(
    _ el: ElementBox,
    byId: [String: ElementBox],
    datePickerRects: [RectPt]
) -> Bool {
    if isDatePickerClassName(el.swift_component_name) {
        return true
    }
    var curParent = el.parent_node_id ?? ""
    var hops = 0
    while !curParent.isEmpty && hops < 5 {
        if let parent = byId[curParent] {
            if isDatePickerClassName(parent.swift_component_name) {
                return true
            }
            curParent = parent.parent_node_id ?? ""
        } else {
            break
        }
        hops += 1
    }
    for dpRect in datePickerRects {
        if rectContains(dpRect, el.frame_pt, tolerance: 0.5) {
            return true
        }
    }
    return false
}

func isNativeFormOrSystemInputChrome(_ el: ElementBox, byId: [String: ElementBox], datePickerRects: [RectPt]) -> Bool {
    if isNativeBarButtonChrome(el.swift_component_name) { return true }
    if isNativeDatePickerElement(el, byId: byId, datePickerRects: datePickerRects) { return true }
    let cls = el.swift_component_name ?? ""
    if cls.contains("UIKitTextField")
        || cls.contains("UITextField")
        // The text field inside SwiftUI's native .searchable bar is
        // shorter than the bar. UIKit owns its intrinsic height.
        || cls == "UISearchTextField" || cls == "UISearchBarTextField"
        || cls.contains("UISlider")
        || cls.contains("UIStepper")
        || cls.contains("UISwitch")
        // UIKit supplies both the control and private segment layers. Their
        // intrinsic chrome is 31/32pt and is not an app-sized button.
        || cls == "UISegmentedControl" || cls == "UISegment"
        || cls.contains("UIKitIconPreferringButton")
    {
        return true
    }
    let txt = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if txt.isEmpty && cls == "CALayer" && !(el.parent_node_id ?? "").isEmpty {
        return true
    }
    return false
}

func isNativeBackButtonInnerElement(_ el: ElementBox, allElements: [ElementBox]) -> Bool {
    let txt = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let isBackGlyphOrText = txt == "Back" || txt == "<" || txt == "‹" || txt == "chevron.backward" || txt == "chevron.left"
    if isBackGlyphOrText && el.frame_pt.y < 112 && el.frame_pt.x < 96 && el.frame_pt.height <= 48 {
        return true
    }
    guard el.frame_pt.y < 112 && el.frame_pt.x < 96 else { return false }
    return allElements.contains { other in
        let ocls = other.swift_component_name ?? ""
        let isBackHost = ocls.contains("UIAccessibilityBackButtonElement")
            || ocls.contains("_UIBackButtonContainerView")
            || ocls.contains("_UINavigationBarBackIndicatorView")
            || (ocls.contains("_UIButtonBarButton") && other.frame_pt.x < 96 && other.frame_pt.y < 112)
        return isBackHost && overlapRect(other.frame_pt, el.frame_pt) != nil
    }
}

func canScrollClearAboveBar(_ rect: RectPt, bar: RectPt, scrollRegions: [ScrollRegionBox]) -> Bool {
    for region in scrollRegions {
        let maxOffsetY = region.max_offset_y_pt ?? 0.0
        guard maxOffsetY > 0.5 else { continue }
        let vp = region.viewport_frame_pt
        guard let ov = overlapRect(rect, vp) else { continue }
        // A row just entering the viewport can be almost entirely offscreen.
        // Check whether there is an offset at which the whole row fits.
        guard ov.width > 0, ov.height > 0, rect.height <= bar.y - vp.y + 1.0 else { continue }
        let maxYAtMaxScroll = rect.maxY - maxOffsetY
        if maxYAtMaxScroll <= bar.y + 1.0 {
            return true
        }
    }
    return false
}

// No two visible pixels inside a text box can have more contrast than
// its darkest and lightest pixels. A low upper bound warrants inspection.
// A high bound proves nothing, particularly over photographs or materials.
private struct TextContrast {
    private static let linear = (0...255).map { value -> Double in
        let c = Double(value) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    private let bitmap: CGContext
    private let scale: Double

    init?(_ file: URL, width: Double, height: Double) {
        guard width > 0, height > 0,
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              abs(Double(image.width) / width - Double(image.height) / height) < 0.01,
              Double(image.width) >= width,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let buffer = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                  bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        buffer.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        bitmap = buffer
        scale = Double(image.width) / width
    }

    func lowRange(in f: RectPt) -> Double? {
        guard let data = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let left = Int(f.x * scale), right = Int(ceil(f.maxX * scale))
        let top = Int(f.y * scale), bottom = Int(ceil(f.maxY * scale))
        guard left >= 0, right <= bitmap.width, top >= 0, bottom <= bitmap.height,
              left < right, top < bottom else { return nil }
        var high = 0.0, low = 1.0
        for y in top..<bottom {
            var pixel = data.advanced(by: y * bitmap.bytesPerRow + 4 * left)
            for _ in left..<right {
                guard pixel[3] == 255 else { return nil }
                let lum = 0.2126 * Self.linear[Int(pixel[0])] + 0.7152 * Self.linear[Int(pixel[1])]
                    + 0.0722 * Self.linear[Int(pixel[2])]
                high = max(high, lum)
                low = min(low, lum)
                if high + 0.05 >= 2 * (low + 0.05) { return nil }
                pixel += 4
            }
        }
        return (high + 0.05) / (low + 0.05)
    }
}

func auditScreen(
    _ entry: ManifestEntry,
    baseDir: URL,
    expectedSpec: ExpectedScreenSpec? = nil,
    prefetchedBoxData: Data? = nil,
    prefetchedScreen: ScreenBoxes? = nil
) throws -> ScreenAudit {
    let boxData = try prefetchedBoxData ?? Data(contentsOf: baseDir.appendingPathComponent(entry.element_boxes_json_path))
    let screen = try prefetchedScreen ?? JSONDecoder().decode(ScreenBoxes.self, from: boxData)
    let W = screen.logical_width_pt
    let H = screen.logical_height_pt
    var findings: [OpticalFinding] = []
    var scrollableClearedCount = 0

    var elementById: [String: ElementBox] = [:]
    for el in screen.elements {
        elementById[el.node_id] = el
    }

    let datePickerRects: [RectPt] = screen.elements.compactMap { el in
        isDatePickerClassName(el.swift_component_name) ? el.frame_pt : nil
    }

    var fixedChromeRects: [RectPt] = screen.fixed_chrome_rects_pt ?? []
    for el in screen.elements {
        let cls = el.swift_component_name ?? ""
        if cls.contains("_UITabButton") || cls.contains("UITabBar") || cls.contains("_UIToolbar") || cls.contains("UIToolbar") {
            let r = el.frame_pt
            if r.width >= 20 && r.height >= 20 {
                let isDup = fixedChromeRects.contains { existing in
                    abs(existing.x - r.x) <= 2 && abs(existing.y - r.y) <= 2
                        && abs(existing.width - r.width) <= 2 && abs(existing.height - r.height) <= 2
                }
                if !isDup {
                    fixedChromeRects.append(r)
                }
            }
        }
    }

    func isElementPartOfFixedChrome(_ el: ElementBox) -> Bool {
        if (el.control_id ?? "").contains(".ToolbarButton.") {
            return true
        }
        if isNativeBarButtonChrome(el.swift_component_name) {
            return true
        }
        var curParent = el.parent_node_id ?? ""
        var hops = 0
        while !curParent.isEmpty && hops < 6 {
            if let parent = elementById[curParent] {
                if isNativeBarButtonChrome(parent.swift_component_name) {
                    return true
                }
                curParent = parent.parent_node_id ?? ""
            } else {
                break
            }
            hops += 1
        }
        // Only treat unattributed elements inside fixed chrome as chrome when they do not belong to a
        // tracked user component and are either non-interactive or unlabeled internal bar/tab sub-controls.
        let hasText = !(el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if (el.component_instance_id ?? "").isEmpty && (el.is_interactive != true || !hasText) {
            for tr in fixedChromeRects {
                if rectContains(tr, el.frame_pt, tolerance: 2.0) {
                    return true
                }
            }
        }
        return false
    }

    let scrollRegions = screen.scroll_regions ?? []
    let componentInstances = screen.component_instances ?? []
    let components = Dictionary(componentInstances.compactMap { instance -> (String, ComponentInstanceBox)? in
        guard let id = instance.instance_id, !id.isEmpty else { return nil }
        return (id, instance)
    }, uniquingKeysWith: { first, _ in first })

    func componentName(_ element: ElementBox) -> String {
        components[element.component_instance_id ?? ""]?.component_name ?? element.swift_component_name ?? ""
    }

    func context(_ element: ElementBox) -> String {
        var parts = [componentName(element)]
        let row = components[element.component_instance_id ?? ""]?.record_id
        if let record = element.record_id?.isEmpty == false ? element.record_id : row, !record.isEmpty {
            parts.append("record \(record)")
        }
        parts += element.design_token_names ?? []
        if element.step > 0 { parts.append("scroll step \(element.step)") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // Measure collisions in a common frame. A lazy row from a later scroll
    // offset never occupies the same screen as the initial set of rows.
    let initialElements = screen.elements.filter { ($0.scroll_step_index ?? 0) == 0 }
    let rawTextBoxes = screen.elements.filter { el in
        guard !el.text.isEmpty && el.text != "SwiftUI.Text" && el.text != "[clipped text]"
            && el.swift_component_name != "SwiftUI.Control"
            && el.frame_pt.width > 2 && el.frame_pt.height > 2
            && el.frame_pt.y >= 0 && el.frame_pt.maxY <= H + 2 else { return false }
        if isElementPartOfFixedChrome(el)
            || isNativeBackButtonInnerElement(el, allElements: screen.elements)
        {
            return false
        }
        return true
    }

    // SwiftUI can insert a native button between the accessibility wrapper
    // and its painted label. Follow the actual hierarchy through that layer.
    func isDescendant(_ child: ElementBox, of ancestor: ElementBox) -> Bool {
        var current = child
        var seen = Set<String>()
        while let id = current.parent_node_id, !id.isEmpty, seen.insert(id).inserted,
              let parent = elementById[id] {
            if id == ancestor.node_id { return true }
            current = parent
        }
        return false
    }

    // A row's accessibility label includes its child text, often with a
    // value or hint appended. Its touch rectangle isn't a second glyph box.
    let spokenLabels = Set(rawTextBoxes.filter { el in
        guard el.is_interactive == true, el.swift_component_name == "AccessibilityNode",
              el.is_text_truncated != true, el.is_clipped != true else {
            return false
        }
        let combined = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let f = el.frame_pt
        let enclosedChildren = rawTextBoxes.filter { other in
            guard other.step == el.step, other.node_id != el.node_id, other.is_interactive != true else { return false }
            let ot = (other.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ot.isEmpty, combined.contains(ot) else { return false }
            return rectContains(f, other.frame_pt, tolerance: 2.0)
        }
        return enclosedChildren.count >= 2 || enclosedChildren.contains {
            isDescendant($0, of: el) || (el.control_id?.isEmpty == false && $0.control_id == el.control_id)
                || (el.component_instance_id?.isEmpty == false && $0.component_instance_id == el.component_instance_id)
        }
    }.map(\.node_id))
    let measuredText = screen.elements.filter {
        $0.swift_component_name != "SwiftUI.Control" && !spokenLabels.contains($0.node_id)
    }
    let textBoxes = rawTextBoxes.filter { !spokenLabels.contains($0.node_id) }

    // 0. Measurement coverage honesty — recompute observed elements directly from `elements[]`,
    //    NEVER trust JSON counters or unattributed placeholder strings!
    let trimmedElementTexts = measuredText.map(\.text)
    let realTexts = trimmedElementTexts.filter {
        !$0.isEmpty && $0 != "SwiftUI.Text" && $0 != "[clipped text]"
    }
    let actualRealTextCount = UInt32(realTexts.count)
    let placeholderTextCount = UInt32(trimmedElementTexts.filter {
        $0 == "SwiftUI.Text"
    }.count)
    let clippedPlaceholderCount = UInt32(trimmedElementTexts.filter {
        $0 == "[clipped text]"
    }.count)
    let compilerExpectedTextCount = expectedSpec?.expected_text_count ?? 0
    let jsonExpectedTextCount = screen.expected_text_count ?? 0
    let expectedTextCount = max(compilerExpectedTextCount, jsonExpectedTextCount)

    var coverageStatus: CoverageStatus
    var coverageNote: String
    if screen.text_layout_captured == false {
        coverageStatus = .blind
        coverageNote = "Text.LayoutKey capture inactive (text_layout_captured=false, real_text=\(actualRealTextCount), expected=\(expectedTextCount))"
        findings.append(OpticalFinding(
            severity: .error,
            code: "E_CAPTURE_BLIND",
            rect: RectPt(x: 0, y: 0, width: W, height: H),
            affectedNodeId: "",
            affectedComponentName: "",
            detail: "blind capture: \(coverageNote)",
            measuredValue: "text_layout_captured=false, real_text=\(actualRealTextCount)",
            expectedValue: "text_layout_captured=true, real_text>=\(max(1, expectedTextCount))",
            fix: "ensure StebeExporterHarnessMain attaches Text.LayoutKey and CoreText interposer dylib is loaded",
            scrollStepIndex: 0
        ))
    } else if screen.elements.isEmpty
        || (compilerExpectedTextCount > 0 && actualRealTextCount == 0)
        || (actualRealTextCount == 0 && placeholderTextCount == 0 && clippedPlaceholderCount == 0)
    {
        coverageStatus = .blind
        let reportedCounter = screen.observed_text_count ?? 0
        let spoofSuffix = reportedCounter > 0 ? " (ignored spoofed JSON observed_text_count=\(reportedCounter))" : ""
        coverageNote = "zero real text elements in elements[] (elements=\(screen.elements.count), placeholders=\(placeholderTextCount), expected=\(expectedTextCount))\(spoofSuffix); refusing clean verdict"
        findings.append(OpticalFinding(
            severity: .error,
            code: "E_CAPTURE_BLIND",
            rect: RectPt(x: 0, y: 0, width: W, height: H),
            affectedNodeId: "",
            affectedComponentName: "",
            detail: "blind capture: \(coverageNote)",
            measuredValue: "actual_real_text_count=0, elements=\(screen.elements.count)",
            expectedValue: "actual_real_text_count>=\(max(1, expectedTextCount))",
            fix: "verify StebeTextBoundsKey / CoreText interposer / Text.LayoutKey emit real UTF-8 text elements",
            scrollStepIndex: 0
        ))
    } else if expectedTextCount > 0 && actualRealTextCount < expectedTextCount {
        coverageStatus = .incomplete
        let placeholderSuffix = placeholderTextCount > 0 ? " (\(placeholderTextCount) unattributed SwiftUI.Text placeholder(s))" : ""
        coverageNote = "incomplete text capture: observed \(actualRealTextCount) real text element(s) of \(expectedTextCount) expected\(placeholderSuffix)"
        findings.append(OpticalFinding(
            severity: .error,
            code: "E_CAPTURE_BLIND",
            rect: RectPt(x: 0, y: 0, width: W, height: H),
            affectedNodeId: "",
            affectedComponentName: "",
            detail: coverageNote,
            measuredValue: "actual_real_text_count=\(actualRealTextCount), placeholders=\(placeholderTextCount)",
            expectedValue: "actual_real_text_count>=\(expectedTextCount), placeholders=0",
            fix: "ensure all mounted SwiftUI Text views, CGDrawingLayers, and UILabels emit real UTF-8 text boxes",
            scrollStepIndex: 0
        ))
    } else if placeholderTextCount > 0 {
        coverageStatus = .incomplete
        coverageNote = "incomplete text attribution: \(placeholderTextCount) unattributed SwiftUI.Text placeholder(s) alongside \(actualRealTextCount) real text element(s)"
        findings.append(OpticalFinding(
            severity: .warn,
            code: "UNATTRIBUTED_TEXT_PLACEHOLDER",
            rect: RectPt(x: 0, y: 0, width: W, height: H),
            affectedNodeId: "",
            affectedComponentName: "",
            detail: coverageNote,
            measuredValue: "placeholders=\(placeholderTextCount), real_text=\(actualRealTextCount)",
            expectedValue: "placeholders=0",
            fix: "wire StebeTextBoundsKey anchorPreference attribution so every Text.LayoutKey entry resolves to real UTF-8 text",
            scrollStepIndex: 0
        ))
    } else {
        coverageStatus = .complete
        coverageNote = "complete: observed \(actualRealTextCount) real text element(s)"
    }

    let expectedComponents = (expectedSpec?.expected_components ?? [])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    if !expectedComponents.isEmpty {
        var requiredCounts: [String: Int] = [:]
        var orderedRequired: [String] = []
        for exp in expectedComponents {
            let shortExp = exp.split(separator: ".").last.map(String.init) ?? exp
            if requiredCounts[shortExp] == nil {
                orderedRequired.append(shortExp)
            }
            requiredCounts[shortExp, default: 0] += 1
        }
        var observedCompCounts: [String: Int] = [:]
        var counted = Set<String>()
        for inst in componentInstances {
            if let id = inst.instance_id, !id.isEmpty, !counted.insert(id).inserted { continue }
            if let cname = inst.component_name?.trimmingCharacters(in: .whitespacesAndNewlines), !cname.isEmpty {
                let shortObs = cname.split(separator: ".").last.map(String.init) ?? cname
                observedCompCounts[shortObs, default: 0] += 1
            }
        }
        var missingComps: [String] = []
        for shortExp in orderedRequired {
            let need = requiredCounts[shortExp] ?? 1
            let got = observedCompCounts[shortExp] ?? 0
            if got < need {
                missingComps.append(need > 1 ? "\(shortExp) (got \(got)/\(need))" : shortExp)
            }
        }
        if !missingComps.isEmpty {
            if coverageStatus == .complete {
                coverageStatus = .incomplete
            }
            let compNote = "missing expected component(s): \(missingComps.joined(separator: ", "))"
            coverageNote = coverageNote.isEmpty ? compNote : "\(coverageNote); \(compNote)"
            findings.append(OpticalFinding(
                severity: .error,
                code: "MISSING_COMPONENT_ATTRIBUTION",
                rect: RectPt(x: 0, y: 0, width: W, height: H),
                affectedNodeId: "",
                affectedComponentName: orderedRequired.first ?? "",
                detail: "compiler expected component(s) [\(missingComps.joined(separator: ", "))] missing from component_instances",
                measuredValue: "observed=[\(observedCompCounts.keys.sorted().map { "\($0):\(observedCompCounts[$0] ?? 0)" }.joined(separator: ", "))]",
                expectedValue: "expected=[\(orderedRequired.map { "\($0):\(requiredCounts[$0] ?? 1)" }.joined(separator: ", "))]",
                fix: "ensure StebeComponentBoundsKey and StebeExportModalHook.wrapSheet capture component bounds on primary screens and sheets",
                scrollStepIndex: 0
            ))
        }
    }

    let expectedCompRecords = (expectedSpec?.expected_component_records ?? [])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    if !expectedCompRecords.isEmpty {
        var reqRecCounts: [String: Int] = [:]
        var orderedRecs: [String] = []
        for rec in expectedCompRecords {
            if reqRecCounts[rec] == nil { orderedRecs.append(rec) }
            reqRecCounts[rec, default: 0] += 1
        }
        var obsRecCounts: [String: Int] = [:]
        var seenInstIds = Set<String>()
        for inst in componentInstances {
            let iid = (inst.instance_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !iid.isEmpty && !seenInstIds.insert(iid).inserted { continue }
            guard let cname = inst.component_name?.trimmingCharacters(in: .whitespacesAndNewlines), !cname.isEmpty,
                  let rid = inst.record_id?.trimmingCharacters(in: .whitespacesAndNewlines), !rid.isEmpty
            else { continue }
            let shortObs = cname.split(separator: ".").last.map(String.init) ?? cname
            obsRecCounts["\(shortObs)#\(rid)", default: 0] += 1
        }
        var missingRecs: [String] = []
        for rec in orderedRecs {
            let need = reqRecCounts[rec] ?? 1
            let got = obsRecCounts[rec] ?? 0
            if got < need { missingRecs.append(need > 1 ? "\(rec) (got \(got)/\(need))" : rec) }
        }
        if !missingRecs.isEmpty {
            if coverageStatus == .complete { coverageStatus = .incomplete }
            let recNote = "missing expected record-bound component(s): \(missingRecs.joined(separator: ", "))"
            coverageNote = coverageNote.isEmpty ? recNote : "\(coverageNote); \(recNote)"
            findings.append(OpticalFinding(
                severity: .error,
                code: "MISSING_COMPONENT_ATTRIBUTION",
                rect: RectPt(x: 0, y: 0, width: W, height: H),
                affectedNodeId: "",
                affectedComponentName: orderedRecs.first ?? "",
                detail: "compiler expected record-bound component(s) [\(missingRecs.joined(separator: ", "))] missing from component_instances",
                measuredValue: "observed_records=[\(obsRecCounts.keys.sorted().joined(separator: ", "))]",
                expectedValue: "expected_records=[\(orderedRecs.joined(separator: ", "))]",
                fix: "ensure rendered component instances match the exact record identities resolved for this screen",
                scrollStepIndex: 0
            ))
        }
    }

    let expectedTexts = (expectedSpec?.expected_texts ?? [])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    let alternatives = expectedSpec?.text_alternatives ?? []
    if !expectedTexts.isEmpty || !alternatives.isEmpty {
        let obsLower = Set(realTexts.map { $0.lowercased() })
        var missingTexts: [String] = []
        for expT in expectedTexts {
            let low = expT.lowercased()
            if !obsLower.contains(low) {
                missingTexts.append(expT)
            }
        }
        for group in alternatives {
            let names = group.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !names.contains(where: { obsLower.contains($0.lowercased()) }) {
                missingTexts.append("one of [" + names.joined(separator: " | ") + "]")
            }
        }
        if !missingTexts.isEmpty {
            if coverageStatus == .complete { coverageStatus = .incomplete }
            let txtNote = "missing expected text(s): \(missingTexts.joined(separator: ", "))"
            coverageNote = coverageNote.isEmpty ? txtNote : "\(coverageNote); \(txtNote)"
            findings.append(OpticalFinding(
                severity: .error,
                code: "E_MISSING_EXPECTED_TEXT",
                rect: RectPt(x: 0, y: 0, width: W, height: H),
                affectedNodeId: "",
                affectedComponentName: "",
                detail: "rendered screen is missing compiler-expected text(s): [\(missingTexts.joined(separator: ", "))]",
                measuredValue: "observed_count=\(actualRealTextCount)",
                expectedValue: "missing=[\(missingTexts.joined(separator: ", "))]",
                fix: "verify the rendered capture matches the resolved state for this screen or journey step",
                scrollStepIndex: 0
            ))
        }
    }

    // A scroll view may lay out a truncated row below the initial viewport.
    // The native layout flags remain evidence there. An authored ellipsis
    // (e.g. "Search…") does not by itself establish truncation.
    for tb in measuredText where tb.is_text_truncated == true || tb.is_clipped == true {
        let f = tb.frame_pt
        let box = "\(Int(f.width))x\(Int(f.height))pt"
        let label = tb.text.isEmpty || tb.text == "SwiftUI.Text" ? "unattributed text" : "\"\(tb.text)\""
        let subject = [context(tb), label].filter { !$0.isEmpty }.joined(separator: " · ")
        if tb.is_text_truncated == true {
            // Give the agent the nearest inline neighbour in this row.
            // Geometry alone cannot say which view caused the constraint.
            let neighbour = measuredText.filter { other in
                guard let id = tb.component_instance_id, !id.isEmpty, id == other.component_instance_id,
                      other.node_id != tb.node_id, other.step == tb.step, !other.text.isEmpty, other.text != "SwiftUI.Text",
                      other.frame_pt.x >= f.maxX - 0.5 else { return false }
                return min(f.maxY, other.frame_pt.maxY) - max(f.y, other.frame_pt.y) > 2
            }.min { $0.frame_pt.x < $1.frame_pt.x }
            let beside = neighbour.map { " beside \"\($0.text.prefix(48))\" (\(Int($0.frame_pt.width))pt)" } ?? ""
            findings.append(OpticalFinding(
                severity: .error,
                code: "TEXT_TRUNCATED",
                rect: f,
                affectedNodeId: tb.node_id,
                affectedComponentName: componentName(tb),
                detail: "\(subject) truncated in \(box) at (\(Int(f.x)),\(Int(f.y)))\(beside)",
                measuredValue: box,
                expectedValue: "full text",
                fix: isElementPartOfFixedChrome(tb)
                    ? "move the full title into wrapping content or free space in the bar"
                    : "use overflow: wrap on the role and let the row grow, or stack the inline content when it cannot fit",
                scrollStepIndex: tb.step
            ))
        }
        if tb.is_clipped == true {
            findings.append(OpticalFinding(
                severity: .error,
                code: "TEXT_CLIPPED",
                rect: f,
                affectedNodeId: tb.node_id,
                affectedComponentName: componentName(tb),
                detail: "\(subject) clipped inside \(box) at (\(Int(f.x)),\(Int(f.y)))",
                measuredValue: box,
                expectedValue: "full glyph bounds",
                fix: "remove the constraining frame or allow the text to grow vertically",
                scrollStepIndex: tb.step
            ))
        }
    }

    // Toolbar overflow detection: UIKit collapses overflowing toolbar actions into a system "…" / "More" button.
    for el in initialElements {
        let trimmed = el.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let inBar = isElementPartOfFixedChrome(el)
            || (el.swift_component_name?.contains("_UIBarButtonItem") == true)
            || (el.swift_component_name?.contains("ButtonBar") == true)
            || (el.swift_component_name?.contains("NavigationBar") == true)
        if inBar && el.is_interactive == true && (trimmed == "…" || trimmed == "..." || trimmed == "More") {
            let f = el.frame_pt
            findings.append(OpticalFinding(
                severity: .error,
                code: "TOOLBAR_OVERFLOW",
                rect: f,
                affectedNodeId: el.node_id,
                affectedComponentName: componentName(el),
                detail: "toolbar action(s) overflowed into a system \"\(trimmed)\" menu at (\(Int(f.x)),\(Int(f.y)))",
                measuredValue: trimmed,
                expectedValue: "all toolbar actions visible without overflow",
                fix: "shorten toolbar labels or move secondary actions into an explicit menu",
                scrollStepIndex: 0
            ))
        }
    }

    let contrastCandidates = textBoxes.filter { label in
        label.step == 0 && label.design_token_names?.isEmpty == false
            && (label.swift_component_name == "CGDrawingLayer" || label.swift_component_name == "_UILabelLayer")
    }
    if !contrastCandidates.isEmpty, let file = entry.reference_png_path,
       let pixels = TextContrast(baseDir.appendingPathComponent(file), width: W, height: H) {
        for label in contrastCandidates {
            // Accessibility frames and SwiftUI layout anchors describe
            // control or proposal bounds. Only measure painted layers.
            // The first viewport cannot measure the unobscured colour
            // of a row under a floating bar, or a native input's placeholder.
            if let parent = elementById[label.parent_node_id ?? ""], label.copy_key?.isEmpty == false,
               parent.swift_component_name?.contains("TextField") == true { continue }
            if fixedChromeRects.contains(where: { overlapRect(label.frame_pt, $0) != nil }) { continue }
            guard label.is_interactive != true, let ratio = pixels.lowRange(in: label.frame_pt) else { continue }
            let bound = String(format: "%.2f:1", ratio)
            // A weak contrast bound is advisory. A measured text layer
            // with no luminance variation has no visible lettering.
            let blank = ratio == 1
            if blank && coverageStatus == .complete { coverageStatus = .incomplete }
            findings.append(OpticalFinding(
                severity: blank ? .error : .warn, code: blank ? "E_CAPTURE_BLIND" : "LOW_VISIBLE_CONTRAST", rect: label.frame_pt,
                affectedNodeId: label.node_id, affectedComponentName: componentName(label),
                detail: "\(context(label)) · “\(label.text.prefix(48))” has at most \(bound) visible contrast",
                measuredValue: bound, expectedValue: "review below 2:1",
                fix: "check the actual foreground, background and any covering view in this appearance",
                scrollStepIndex: 0, humanLabel: label.text
            ))
        }
    }

    // A lazy stack can publish all of its anchors and still paint a blank
    // screen. Inspect the delivered scroll pixels in content coordinates.
    // A pinned header has a separate image and never travels with the list.
    let hasScrollStepText = textBoxes.contains { $0.step > 0 && $0.swift_component_name == "SwiftUI.Text" }
    if hasScrollStepText {
        for region in scrollRegions {
            guard let file = region.full_content_png_path, !file.isEmpty,
                  let offsets = region.offset_frames, let extent = region.max_offset_y_pt,
                  let pixels = TextContrast(baseDir.appendingPathComponent(file), width: W, height: H + extent)
            else { continue }
            for label in textBoxes where label.step > 0 && label.swift_component_name == "SwiftUI.Text" {
                guard let frame = offsets.first(where: { $0.step_index == label.step }),
                      let offset = frame.offset_y_pt, let owner = label.component_instance_id, !owner.isEmpty else { continue }
                if let header = frame.pinned_instance_id, !header.isEmpty,
                   owner == header || owner.hasPrefix(header + "/") { continue }
                let r = label.frame_pt
                let content = RectPt(x: r.x, y: r.y + offset, width: r.width, height: r.height)
                guard r.height >= (label.font_size_pt ?? 0), pixels.lowRange(in: content) == 1 else { continue }
                if coverageStatus == .complete { coverageStatus = .incomplete }
                findings.append(OpticalFinding(
                    severity: .error, code: "E_CAPTURE_BLIND", rect: r,
                    affectedNodeId: label.node_id, affectedComponentName: componentName(label),
                    detail: "\(context(label)) · no visible text pixels for “\(label.text.prefix(48))”",
                    measuredValue: "uniform luminance", expectedValue: "visible text at the measured position",
                    fix: "check that the row is mounted and its text is visible at this scroll position",
                    scrollStepIndex: label.step, humanLabel: label.text
                ))
            }
        }
    }

    // A wrapping policy can avoid ellipses by stacking one letter per
    // line. Flag the measured shape, leaving deliberate display type to
    // design review. Font sizes here are estimates, not glyph counts.
    for el in textBoxes where el.design_token_names?.isEmpty == false {
        let f = el.frame_pt
        guard let size = el.font_size_pt, size > 0, f.width < size * 1.6,
              f.height > max(4 * size, 4 * f.width), el.text.count >= 6,
              !el.text.contains("\n") else { continue }
        findings.append(OpticalFinding(
            severity: .warn, code: "NARROW_TEXT_COLUMN", rect: f,
            affectedNodeId: el.node_id, affectedComponentName: componentName(el),
            detail: "\(context(el)) · “\(el.text.prefix(48))” wraps into a \(Int(f.width))pt column",
            measuredValue: "\(Int(f.width))×\(Int(f.height))pt", expectedValue: "readable line length",
            fix: "offer a vertical stack with ViewThatFits or give the text more width",
            scrollStepIndex: el.step, humanLabel: el.text
        ))
    }

    // 2. Dominant leading vertical rails in content area (leading half of screen; excluding native DatePicker
    //    inline pills, nav bar chrome, and square icon-only accessibility buttons like SF Symbol checkboxes)
    let bodyTexts = textBoxes.filter { el in
        let f = el.frame_pt
        guard el.step == 0 && f.y > 48 && f.y < H - 80 && f.x < W * 0.48 else {
            return false
        }
        if el.is_interactive == true && el.swift_component_name != "UILabel" && f.width <= 48 && f.height <= 64 {
            return false
        }
        // Exclude square SF Symbol icon glyphs whose accessibility label is the symbol name (e.g. "Circle").
        if el.swift_component_name != "UILabel"
            && f.width >= 16 && f.width <= 32 && f.height >= 16 && f.height <= 32
            && abs(f.width - f.height) <= 6
        {
            return false
        }
        if isNativeDatePickerElement(el, byId: elementById, datePickerRects: datePickerRects) {
            return false
        }
        return true
    }

    let controlFrames = initialElements.compactMap { element -> RectPt? in
        guard element.control_id?.isEmpty == false else { return nil }
        return element.frame_pt
    }
    // Centred captions can share a button's axis while their leading
    // edges differ. They neither establish nor drift from a leading rail.
    let railTexts = bodyTexts.filter { text in
        let frame = text.frame_pt
        return !controlFrames.contains { control in
            rectContains(control, frame) && control.width > frame.width + 4
                && abs(control.midX - frame.midX) <= 0.5
        }
    }

    struct RailCluster {
        var sum: Double
        var count: Int
        var minY: Double
        var maxY: Double
        var nodeIds: [String]
    }
    var clusters: [RailCluster] = []
    for tb in railTexts.sorted(by: { $0.frame_pt.x < $1.frame_pt.x }) {
        if let idx = clusters.firstIndex(where: { abs(($0.sum / Double($0.count)) - tb.frame_pt.x) <= 2.0 }) {
            clusters[idx].sum += tb.frame_pt.x
            clusters[idx].count += 1
            clusters[idx].minY = min(clusters[idx].minY, tb.frame_pt.y)
            clusters[idx].maxY = max(clusters[idx].maxY, tb.frame_pt.maxY)
            clusters[idx].nodeIds.append(tb.node_id)
        } else {
            clusters.append(RailCluster(
                sum: tb.frame_pt.x,
                count: 1,
                minY: tb.frame_pt.y,
                maxY: tb.frame_pt.maxY,
                nodeIds: [tb.node_id]
            ))
        }
    }
    var dominantRails = clusters
        .filter { $0.count >= 2 }
        .map {
            Rail(
                x: ($0.sum / Double($0.count)).rounded(),
                count: $0.count,
                minY: $0.minY,
                maxY: $0.maxY,
                memberNodeIds: $0.nodeIds
            )
        }
        .sorted(by: { $0.x < $1.x })

    if dominantRails.count > 5 {
        let xs = dominantRails.map { "\(Int($0.x))pt(\($0.count))" }.joined(separator: ", ")
        findings.append(OpticalFinding(
            severity: .warn,
            code: "EXCESSIVE_RAILS",
            rect: RectPt(x: 8, y: 56, width: W - 16, height: H - 120),
            affectedNodeId: "",
            affectedComponentName: "",
            detail: "\(dominantRails.count) leading text rails [\(xs)] (aim for 2-4 clean axes)",
            measuredValue: "\(dominantRails.count) rails",
            expectedValue: "<=5 rails",
            fix: "align sibling rows to shared outer margin and fixed-width optical icon slot",
            scrollStepIndex: 0
        ))
    }

    // Flag jittery rail drift (2.5pt .. 7.5pt off a strong rail of count >= 3)
    let strongRails = dominantRails.filter { $0.count >= 3 }
    for tb in railTexts where !isNativeBarButtonChrome(tb.swift_component_name) {
        if let nearest = strongRails.min(by: { abs($0.x - tb.frame_pt.x) < abs($1.x - tb.frame_pt.x) }) {
            let delta = abs(tb.frame_pt.x - nearest.x)
            // An inset on an unrelated component (e.g. a transient notice)
            // isn't evidence that another component's rows are misaligned.
            let related = nearest.memberNodeIds.contains { id in
                guard let peer = elementById[id] else { return false }
                return componentName(peer) == componentName(tb)
                    || !(Set(peer.design_token_names ?? []).isDisjoint(with: tb.design_token_names ?? []))
            }
            if related && delta >= 2.5 && delta <= 7.5 {
                let txt = String((tb.rendered_text ?? "").prefix(28))
                findings.append(OpticalFinding(
                    severity: .warn,
                    code: "RAIL_DRIFT",
                    rect: tb.frame_pt,
                    affectedNodeId: tb.node_id,
                    affectedComponentName: tb.swift_component_name ?? "",
                    detail: "\"\(txt)\" starts at x=\(Int(tb.frame_pt.x))pt (\(String(format: "%.1f", delta))pt off \(Int(nearest.x))pt rail)",
                    measuredValue: "\(String(format: "%.1f", tb.frame_pt.x))pt",
                    expectedValue: "\(Int(nearest.x))pt",
                    fix: "snap leading edge to \(Int(nearest.x))pt rail or use fixed-width icon slot / Label",
                    scrollStepIndex: 0
                ))
            }
        }
    }

    // 3. Leading icon alignment
    let iconBoxes = initialElements.filter { el in
        // A button's control anchor measures its layout, not its glyph.
        guard el.is_interactive != true, el.swift_component_name != "SwiftUI.Control" else { return false }
        let f = el.frame_pt
        return el.text.isEmpty && f.width >= 10 && f.width <= 44 && f.height >= 10 && f.height <= 44
            && abs(f.width - f.height) <= 12 && f.y > 54 && f.y < H - 80
            && !fixedChromeRects.contains(where: { rectContains($0, f) })
            && !isElementPartOfFixedChrome(el)
            && !isNativeBackButtonInnerElement(el, allElements: screen.elements)
    }
    // Native menus can own a trailing chevron without a Stebe control ID.
    // It isn't a leading icon for the caption outside the menu.
    let iconControls = initialElements.filter { $0.is_interactive == true || $0.control_id?.isEmpty == false }
    func canLead(_ icon: ElementBox, _ text: ElementBox) -> Bool {
        (1...28).contains(text.frame_pt.x - icon.frame_pt.maxX) && !iconControls.contains {
            rectContains($0.frame_pt, icon.frame_pt) && !rectContains($0.frame_pt, text.frame_pt)
        }
    }

    // A thumbnail can centre on a column whose title, amount and detail
    // are sibling components. Use their nearest shared row with the image.
    func centredOnColumn(_ icon: ElementBox, beside text: ElementBox) -> Bool {
        guard let id = text.component_instance_id, !id.isEmpty else { return false }
        let record = components[id]?.record_id
        let row = components.lazy.filter { key, component in
            guard text.belongsToComponent(key), component.record_id == record else { return false }
            if icon.component_instance_id?.isEmpty == false { return icon.belongsToComponent(key) }
            return rectContains(component.frame_pt, icon.frame_pt)
        }.max { $0.key.count < $1.key.count }?.key ?? id
        let column = bodyTexts.filter { peer in
            abs(peer.frame_pt.x - text.frame_pt.x) <= 1 && peer.belongsToComponent(row)
                && components[peer.component_instance_id ?? ""]?.record_id == record
        }
        guard column.count > 1, let top = column.map({ $0.frame_pt.y }).min(),
              let bottom = column.map({ $0.frame_pt.maxY }).max() else { return false }
        return abs(icon.frame_pt.midY - (top + bottom) / 2) <= 4.5
    }
    for tb in bodyTexts {
        let fs = max(11.0, tb.font_size_pt ?? 15.0)
        let isMultiLine = tb.frame_pt.height >= fs * 2.1
        let targetMidY = isMultiLine ? (tb.frame_pt.y + fs * 0.65) : tb.frame_pt.midY
        for ic in iconBoxes {
            if canLead(ic, tb) && ic.frame_pt.maxY >= tb.frame_pt.y - 4 && ic.frame_pt.y <= tb.frame_pt.maxY + 4 {
                if centredOnColumn(ic, beside: tb) { continue }
                let dy = abs(ic.frame_pt.midY - targetMidY)
                let belongsToCloserLine = bodyTexts.contains { other in
                    other.node_id != tb.node_id
                        && abs(other.frame_pt.x - tb.frame_pt.x) <= 4.0
                        && abs(ic.frame_pt.midY - other.frame_pt.midY) + 1.0 < dy && canLead(ic, other)
                }
                if belongsToCloserLine { continue }
                if isMultiLine && dy > 9.0 {
                    let txt = String((tb.rendered_text ?? "").prefix(26))
                    findings.append(OpticalFinding(
                        severity: .warn,
                        code: "ICON_OFF_FIRST_LINE",
                        rect: ic.frame_pt,
                        affectedNodeId: ic.node_id,
                        affectedComponentName: ic.swift_component_name ?? "",
                        detail: "icon midY=\(Int(ic.frame_pt.midY))pt is \(Int(dy))pt off line 1 of \"\(txt)\" (midY=\(Int(targetMidY))pt)",
                        measuredValue: "dy=\(String(format: "%.1f", dy))pt",
                        expectedValue: "<=9.0pt",
                        fix: "align leading icon to .firstTextBaseline or top of title instead of vertically centering on multi-line row",
                        scrollStepIndex: 0
                    ))
                    break
                } else if !isMultiLine && dy > 4.5 {
                    let txt = String((tb.rendered_text ?? "").prefix(26))
                    findings.append(OpticalFinding(
                        severity: .warn,
                        code: "ICON_TEXT_MISALIGNED",
                        rect: ic.frame_pt,
                        affectedNodeId: ic.node_id,
                        affectedComponentName: ic.swift_component_name ?? "",
                        detail: "icon beside \"\(txt)\" is \(String(format: "%.1f", dy))pt off the label’s vertical centre",
                        measuredValue: "dy=\(String(format: "%.1f", dy))pt",
                        expectedValue: "dy<=4.5pt",
                        fix: "use native Label or HStack(alignment: .center) to align the icon with its label",
                        scrollStepIndex: 0
                    ))
                    break
                }
            }
        }
    }

    // 3b. Interactive hit target floor (< 44pt), excluding native iOS navigation bar and Form row sub-controls
    let targets = screen.elements.filter { el in
        el.is_interactive == true
            && !isNativeFormOrSystemInputChrome(el, byId: elementById, datePickerRects: datePickerRects)
            && !isNativeBackButtonInnerElement(el, allElements: screen.elements)
    }
    // The accessibility node can wrap the native button or be its child.
    // Count that hit rectangle once, keeping the accessible name. Siblings,
    // different control bindings and smaller nested targets remain distinct.
    let targetIds = Set(targets.map(\.node_id))
    var duplicateTargets = Set<String>()
    for child in targets {
        guard let id = child.parent_node_id, targetIds.contains(id), let parent = elementById[id],
              parent.frame_pt == child.frame_pt, parent.scroll_step_index == child.scroll_step_index,
              parent.control_id == child.control_id else { continue }
        let (wrapper, button) = parent.swift_component_name == "AccessibilityNode" ? (parent, child) : (child, parent)
        if wrapper.swift_component_name == "AccessibilityNode",
           button.swift_component_name?.hasPrefix("ViewBasedUIButton") == true,
           (button.rendered_text ?? "").isEmpty {
            duplicateTargets.insert(button.node_id)
        }
    }
    let anchors = targets.filter { $0.swift_component_name == "SwiftUI.Control" }
    for el in targets where !duplicateTargets.contains(el.node_id) {
        let f = el.frame_pt
        guard f.width > 1, f.height > 1, f.y >= 44, f.maxY <= H + 2,
              f.width < 43.5 || f.height < 43.5 else { continue }
        let cls = el.swift_component_name ?? ""
        let unbound = (el.control_id ?? "").isEmpty
        if unbound && (cls == "AccessibilityNode" || cls.contains("UIButton")),
           anchors.contains(where: { $0.step == el.step && $0.frame_pt == f }) { continue }
        // A spoken label's accessibility bounds can be smaller than its
        // button. Neither rectangle establishes the recogniser's hit area.
        let smallAX = unbound && cls == "AccessibilityNode" && anchors.contains {
            $0.step == el.step && rectContains($0.frame_pt, f, tolerance: 0)
        }
        let label = el.text.isEmpty ? (el.control_id ?? "") : String(el.text.prefix(36))
        let subject = [context(el), label].filter { !$0.isEmpty }.joined(separator: " · ")
        let size = "\(Int(f.width))x\(Int(f.height))pt"
        let kind = smallAX ? "accessibility frame inside a larger control (hit area unverified)" : "control bounds (hit area unverified)"
        findings.append(OpticalFinding(
            severity: smallAX ? .warn : .error,
            code: smallAX ? "SMALL_ACCESSIBILITY_FRAME" : "SMALL_HIT_TARGET",
            rect: f,
            affectedNodeId: el.node_id,
            affectedComponentName: componentName(el),
            detail: "\(subject) \(kind) \(size) at (\(Int(f.x)),\(Int(f.y)))",
            measuredValue: size,
            expectedValue: ">=44x44pt",
            fix: smallAX ? "check the accessibility frame separately from the tappable area" :
                "give the button label a 44pt minimum frame and include that frame in its content shape",
            scrollStepIndex: el.step,
            controlID: el.control_id ?? "",
            humanLabel: el.text
        ))
    }

    // Geometry alone cannot distinguish a compact badge from a label
    // deliberately wrapped by its role. Keep this as a design suggestion.
    for tb in bodyTexts where (tb.font_size_pt ?? 0) > 0 && !isNativeBarButtonChrome(tb.swift_component_name) {
        let txt = (tb.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fs = tb.font_size_pt ?? 13.0
        // Anomaly layout_lint-inspired advisory craft check: sub-11pt text violates Apple HIG legibility floor.
        if !txt.isEmpty && fs > 0.1 && fs < 11.0 {
            findings.append(OpticalFinding(
                severity: .warn,
                code: "TINY_TEXT",
                rect: tb.frame_pt,
                affectedNodeId: tb.node_id,
                affectedComponentName: tb.swift_component_name ?? "",
                detail: "text \"\(String(txt.prefix(32)))\" rendered at \(String(format: "%.1f", fs))pt (< 11pt Apple HIG legibility floor)",
                measuredValue: "\(String(format: "%.1f", fs))pt",
                expectedValue: ">= 11pt",
                fix: "use a Dynamic Type token at caption2 (11pt) or larger",
                scrollStepIndex: tb.step
            ))
        }
        let clampedFs = max(9.0, fs)
        if txt.count >= 4 && txt.count <= 16 && tb.frame_pt.width < 96 && tb.frame_pt.height > clampedFs * 2.0 {
            findings.append(OpticalFinding(
                severity: .warn,
                code: "WRAPPED_BADGE",
                rect: tb.frame_pt,
                affectedNodeId: tb.node_id,
                affectedComponentName: tb.swift_component_name ?? "",
                detail: "compact label \"\(txt)\" wrapped into \(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt box",
                measuredValue: "\(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt",
                expectedValue: "single-line height <= \(Int(clampedFs * 2.0))pt",
                fix: "if this is a single-line badge, give it more room or move it below the title",
                scrollStepIndex: 0
            ))
        }
    }

    // The compiler provides a stable source site for every repeated button.
    // Compare records in a column, never two columns of a grid or different
    // sites that happen to have similar labels. Keep visual bounds separate
    // from the enlarged hit rectangle supplied by the accessibility system.
    let repeated = Dictionary(grouping: initialElements.filter {
        $0.is_interactive == true && $0.control_id?.isEmpty == false && $0.record_id?.isEmpty == false
    }, by: { $0.control_id ?? "" })
    for site in repeated.keys.sorted() {
        let group = repeated[site] ?? []
        guard group.count >= 2, Set(group.map(\.record_id)).count == group.count else { continue }
        let frames = group.map { $0.layout_frame_pt ?? $0.frame_pt }
        let ordered = frames.sorted { $0.y < $1.y }
        let required = group.contains { $0.trailing_guide == true }
        if !required {
            guard !zip(ordered, ordered.dropFirst()).contains(where: { $0.maxY > $1.y + 1 }),
                  frames.allSatisfy({ $0.width < W * 0.4 && abs($0.width - frames[0].width) < 1 }) else { continue }
        }
        let trailing = frames.map(\.maxX).sorted()
        let x = trailing[trailing.count / 2]
        let aligned = group.indices.filter { abs(frames[$0].maxX - x) <= 1 }
        guard required || aligned.count >= 2 else { continue }
        dominantRails.append(Rail(x: x, count: aligned.count, minY: ordered.first!.y, maxY: ordered.last!.maxY,
                                  memberNodeIds: aligned.map { group[$0].node_id }))
        for i in group.indices where abs(frames[i].maxX - x) > 2 {
            let delta = abs(frames[i].maxX - x)
            findings.append(OpticalFinding(severity: required ? .error : .warn, code: "CONTROL_RAIL_DRIFT", rect: frames[i],
                affectedNodeId: group[i].node_id, affectedComponentName: componentName(group[i]),
                detail: "\(site) trailing edge differs by \(Int(delta.rounded()))pt between rows",
                measuredValue: "\(frames[i].maxX)pt", expectedValue: "\(x)pt",
                fix: "Keep the primary action on a common axis when an accessory appears.",
                scrollStepIndex: 0, controlID: site))
        }
    }

    // 4. Horizontal dividers starting halfway under leading icons
    let dividers = initialElements.filter { el in
        let t = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let f = el.frame_pt
        return t.isEmpty && f.height > 0 && f.height <= 1.5 && f.width >= 120 && f.width < W - 4 && f.y > 60 && f.y < H - 60
    }
    for dv in dividers {
        // A centred button label can sit near a separator without defining
        // the row's leading edge. Require an actual leading icon and label.
        let iconLabels = bodyTexts.filter { text in
            let label = text.frame_pt
            guard abs(label.maxY - dv.frame_pt.y) < 36 else { return false }
            return iconBoxes.contains { icon in
                let f = icon.frame_pt
                return abs(f.midY - label.midY) <= 5 && abs(f.x - dv.frame_pt.x) < 8 &&
                    canLead(icon, text)
            }
        }
        if let textRail = iconLabels.map({ $0.frame_pt.x }).min(), abs(dv.frame_pt.x - textRail) > 8 {
            findings.append(OpticalFinding(
                severity: .warn,
                code: "DIVIDER_OFF_RAIL",
                rect: dv.frame_pt,
                affectedNodeId: dv.node_id,
                affectedComponentName: dv.swift_component_name ?? "",
                detail: "divider starts at x=\(Int(dv.frame_pt.x))pt under icon column (text rail is \(Int(textRail))pt)",
                measuredValue: "x=\(Int(dv.frame_pt.x))pt",
                expectedValue: "x=\(Int(textRail))pt",
                fix: "use native SwiftUI List separators or align divider to text rail (\(Int(textRail))pt)",
                scrollStepIndex: 0
            ))
            break
        }
    }

    // 4b. Scroll-aware bottom fixed-chrome bar clearance (OK_SCROLLABLE_CLEARED vs BAR_OVERLAP)
    let bottomFixedBars = fixedChromeRects.filter { $0.y > H * 0.5 }
    var evaluatedComponentIds = Set<String>()
    if !bottomFixedBars.isEmpty && !componentInstances.isEmpty {
        var grouped: [String: [ComponentInstanceBox]] = [:]
        var groupOrder: [String] = []
        for inst in componentInstances {
            let key = (inst.instance_id?.isEmpty == false) ? inst.instance_id! : (inst.component_name ?? "component")
            if grouped[key] == nil {
                groupOrder.append(key)
            }
            grouped[key, default: []].append(inst)
        }
        for key in groupOrder {
            guard let obs = grouped[key], !obs.isEmpty else { continue }
            evaluatedComponentIds.insert(key)
            var overlappedSteps: [(ComponentInstanceBox, RectPt)] = []
            var clearedAtAnyStep = false
            for inst in obs {
                var hitsBar: RectPt? = nil
                for bar in bottomFixedBars {
                    if let ov = overlapRect(inst.frame_pt, bar), ov.width > 4 && ov.height > 4 {
                        hitsBar = bar
                        break
                    }
                }
                if let bar = hitsBar {
                    overlappedSteps.append((inst, bar))
                } else {
                    clearedAtAnyStep = true
                }
            }
            guard let lastOverlap = overlappedSteps.last else { continue }
            if clearedAtAnyStep {
                scrollableClearedCount += 1
            } else if obs.count == 1 && canScrollClearAboveBar(lastOverlap.0.frame_pt, bar: lastOverlap.1, scrollRegions: scrollRegions) {
                scrollableClearedCount += 1
            } else {
                let inst = lastOverlap.0
                let bar = lastOverlap.1
                let compName = inst.component_name ?? key
                let stepIdx = inst.scroll_step_index ?? 0
                findings.append(OpticalFinding(
                    severity: .error,
                    code: "BAR_OVERLAP",
                    rect: overlapRect(inst.frame_pt, bar) ?? inst.frame_pt,
                    affectedNodeId: inst.instance_id ?? key,
                    affectedComponentName: compName,
                    detail: "component \"\(compName)\" trapped behind fixed bar at y=\(Int(bar.y))pt across all observed scroll steps",
                    measuredValue: "maxY=\(Int(inst.frame_pt.maxY))pt overlaps bar minY=\(Int(bar.y))pt",
                    expectedValue: "maxY<=\(Int(bar.y))pt at max scroll offset",
                    fix: "add bottom safe-area inset or place control inside scrollable content that clears the fixed bar",
                    scrollStepIndex: stepIdx
                ))
            }
        }
    }

    if !bottomFixedBars.isEmpty {
        var reportedBarOverlapNodes = Set<String>()
        for el in initialElements {
            if isElementPartOfFixedChrome(el) {
                continue
            }
            if let cid = el.component_instance_id, !cid.isEmpty, evaluatedComponentIds.contains(cid) {
                continue
            }
            let hasVisibleText = !(el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard hasVisibleText || el.is_interactive == true else { continue }
            for bar in bottomFixedBars {
                if let ov = overlapRect(el.frame_pt, bar), ov.width > 4 && ov.height > 4 {
                    if canScrollClearAboveBar(el.frame_pt, bar: bar, scrollRegions: scrollRegions) {
                        scrollableClearedCount += 1
                    } else if reportedBarOverlapNodes.insert(el.node_id).inserted {
                        let label = (el.rendered_text ?? el.swift_component_name ?? el.node_id)
                        findings.append(OpticalFinding(
                            severity: .error,
                            code: "BAR_OVERLAP",
                            rect: ov,
                            affectedNodeId: el.node_id,
                            affectedComponentName: el.swift_component_name ?? "",
                            detail: "\"\(String(label.prefix(24)))\" trapped behind fixed bar at y=\(Int(bar.y))pt",
                            measuredValue: "maxY=\(Int(el.frame_pt.maxY))pt overlaps bar minY=\(Int(bar.y))pt",
                            expectedValue: "maxY<=\(Int(bar.y))pt at max scroll offset",
                            fix: "add bottom safe-area inset or use native List/ScrollView inset behind floating TabView/Toolbar",
                            scrollStepIndex: 0
                        ))
                    }
                    break
                }
            }
        }
    }

    // 5. Compare text within one scroll observation at a time.
    for i in 0..<textBoxes.count {
        for j in (i + 1)..<textBoxes.count {
            let a = textBoxes[i], b = textBoxes[j]
            guard a.step == b.step, let ov = overlapRect(a.frame_pt, b.frame_pt),
                  ov.width > 6, ov.height > 6 else { continue }
            // A painted label and its accessibility mirror can differ in
            // size. Two separate rows can genuinely show the same string.
            if a.text == b.text && a.component_instance_id == b.component_instance_id { continue }
            if a.parent_node_id == b.node_id || b.parent_node_id == a.node_id { continue }
            if isNativeFormOrSystemInputChrome(a, byId: elementById, datePickerRects: datePickerRects)
                || isNativeFormOrSystemInputChrome(b, byId: elementById, datePickerRects: datePickerRects)
            {
                continue
            }
            if scrollRegions.contains(where: { region in
                guard let bar = region.pinned_bottom_pt else { return false }
                let pinnedA = rectContains(bar, a.frame_pt)
                let pinnedB = rectContains(bar, b.frame_pt)
                guard pinnedA != pinnedB else { return false }
                return canScrollClearAboveBar(pinnedA ? b.frame_pt : a.frame_pt, bar: bar, scrollRegions: [region])
            }) { continue }
            findings.append(OpticalFinding(
                severity: .error,
                code: "TEXT_OVERLAP",
                rect: ov,
                affectedNodeId: a.node_id,
                affectedComponentName: componentName(a),
                detail: "\(context(a)) · \"\(a.text.prefix(24))\" overlaps \"\(b.text.prefix(24))\" (\(Int(ov.width))x\(Int(ov.height))pt)",
                measuredValue: "\(Int(ov.width))x\(Int(ov.height))pt overlap",
                expectedValue: "0pt overlap",
                fix: "check that both layers should be visible together, then separate their frames",
                scrollStepIndex: a.step
            ))
        }
    }

    let header = buildTileHeaderLines(for: entry)
    return ScreenAudit(
        screenId: header.logId,
        screenSiteId: entry.screen_site_id,
        stateId: entry.state_id ?? screen.state_id ?? "",
        deviceProfileId: entry.device_profile_id ?? screen.device_profile_id ?? "",
        appearance: entry.appearance ?? screen.appearance ?? "",
        dynamicTypeSize: entry.dynamic_type_size ?? screen.dynamic_type_size ?? "",
        scenarioId: entry.scenario_id ?? screen.scenario_id ?? "",
        titleLine: header.title,
        subtitleLine: header.subtitle,
        widthPt: W,
        heightPt: H,
        pngPath: baseDir.appendingPathComponent(entry.reference_png_path ?? ""),
        coverageStatus: coverageStatus,
        coverageNote: coverageNote,
        scrollableClearedCount: scrollableClearedCount,
        rails: dominantRails,
        findings: findings
    )
}

func buildStructuredReport(_ audits: [ScreenAudit], buildId: String) -> LayoutAuditReportJSON {
    var totalErrors: UInt32 = 0
    var totalWarnings: UInt32 = 0
    var incompleteCount: UInt32 = 0
    var screenReports: [ScreenLayoutAuditJSON] = []

    for (sIdx, audit) in audits.enumerated() {
        if audit.coverageStatus != .complete {
            incompleteCount += 1
        }
        let railsJSON = audit.rails.map { r in
            AlignmentRailJSON(
                x_pt: r.x,
                member_count: UInt32(r.count),
                min_y_pt: r.minY,
                max_y_pt: r.maxY,
                member_node_ids: r.memberNodeIds
            )
        }
        var findingsJSON: [OpticalAuditFindingJSON] = []
        for (fIdx, f) in audit.findings.enumerated() {
            if f.severity == .error {
                totalErrors += 1
            } else {
                totalWarnings += 1
            }
            findingsJSON.append(OpticalAuditFindingJSON(
                finding_id: "f-\(sIdx + 1)-\(fIdx + 1)-\(f.code.lowercased())",
                severity: f.severity.protoName,
                code: f.code,
                frame_pt: f.rect,
                affected_node_id: f.affectedNodeId,
                affected_component_name: f.affectedComponentName,
                summary: f.detail,
                measured_value: f.measuredValue,
                expected_value: f.expectedValue,
                suggested_fix: f.fix,
                scroll_step_index: f.scrollStepIndex,
                control_id: f.controlID,
                human_label: f.humanLabel
            ))
        }
        screenReports.append(ScreenLayoutAuditJSON(
            screen_site_id: audit.screenSiteId,
            state_id: audit.stateId,
            device_profile_id: audit.deviceProfileId,
            appearance: audit.appearance,
            dynamic_type_size: audit.dynamicTypeSize,
            scenario_id: audit.scenarioId,
            coverage_status: audit.coverageStatus.rawValue,
            coverage_note: audit.coverageNote,
            rails: railsJSON,
            findings: findingsJSON
        ))
    }

    return LayoutAuditReportJSON(
        schema_version: 1,
        build_id: buildId,
        total_screens: UInt32(audits.count),
        error_count: totalErrors,
        warning_count: totalWarnings,
        incomplete_count: incompleteCount,
        screens: screenReports
    )
}

func drawFittedHeaderText(_ text: String, in rect: NSRect, baseSize: CGFloat, minSize: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingMiddle
    var fontSize = baseSize
    var attrs: [NSAttributedString.Key: Any] = [:]
    while fontSize >= minSize {
        attrs = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        let measured = (text as NSString).size(withAttributes: attrs)
        if measured.width <= rect.width {
            break
        }
        fontSize -= 0.5
    }
    (text as NSString).draw(in: rect, withAttributes: attrs)
}

func renderRedlineSheet(_ audits: [ScreenAudit], cols: Int, destPath: String) throws {
    guard !audits.isEmpty else { return }
    let effectiveCols = max(1, min(cols, audits.count))
    let tw: CGFloat = 340
    let ratio = CGFloat(audits[0].heightPt / max(1.0, audits[0].widthPt))
    let th = round(tw * ratio)
    let pad: CGFloat = 24
    let hdr: CGFloat = 58
    let ftr: CGFloat = 28
    let rows = (audits.count + effectiveCols - 1) / effectiveCols
    let W = CGFloat(effectiveCols) * tw + CGFloat(effectiveCols + 1) * pad
    let H = CGFloat(rows) * (th + hdr + ftr) + CGFloat(rows + 1) * pad

    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx

    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()

    let titleColor = NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.99, alpha: 1)
    let subtitleColor = NSColor(calibratedRed: 0.64, green: 0.70, blue: 0.80, alpha: 1)
    let tickAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .medium),
        .foregroundColor: NSColor(calibratedRed: 0.35, green: 0.85, blue: 0.98, alpha: 0.95),
    ]

    for (idx, a) in audits.enumerated() {
        let r = idx / effectiveCols
        let c = idx % effectiveCols
        let x = pad + CGFloat(c) * (tw + pad)
        let topY = H - pad - CGFloat(r) * (th + hdr + ftr + pad)

        drawFittedHeaderText(
            a.titleLine,
            in: NSRect(x: x + 2, y: topY - 21, width: tw - 4, height: 20),
            baseSize: 13.5,
            minSize: 9.5,
            weight: .semibold,
            color: titleColor
        )
        if !a.subtitleLine.isEmpty {
            drawFittedHeaderText(
                a.subtitleLine,
                in: NSRect(x: x + 2, y: topY - 37, width: tw - 4, height: 15),
                baseSize: 10.5,
                minSize: 8.5,
                weight: .medium,
                color: subtitleColor
            )
        }
        let imgRect = NSRect(x: x, y: topY - hdr - th, width: tw, height: th)
        let scaleX = tw / CGFloat(max(1.0, a.widthPt))
        let scaleY = th / CGFloat(max(1.0, a.heightPt))

        let clipPath = NSBezierPath(roundedRect: imgRect, xRadius: 24, yRadius: 24)
        NSGraphicsContext.saveGraphicsState()
        clipPath.addClip()
        if let img = NSImage(contentsOf: a.pngPath) {
            img.draw(in: imgRect)
        }

        let railColor = NSColor(calibratedRed: 0.15, green: 0.82, blue: 0.98, alpha: 0.55)
        railColor.setStroke()
        for rail in a.rails {
            let rx = imgRect.minX + CGFloat(rail.x) * scaleX
            let line = NSBezierPath()
            line.move(to: NSPoint(x: rx, y: imgRect.minY + 12))
            line.line(to: NSPoint(x: rx, y: imgRect.maxY - 20))
            line.setLineDash([4, 3], count: 2, phase: 0)
            line.lineWidth = 1.0
            line.stroke()
        }

        for f in a.findings where f.scrollStepIndex == 0 {
            let fx = imgRect.minX + CGFloat(f.rect.x) * scaleX
            let fy = imgRect.maxY - CGFloat(f.rect.maxY) * scaleY
            let fw = max(6, CGFloat(f.rect.width) * scaleX)
            let fh = max(6, CGFloat(f.rect.height) * scaleY)
            let box = NSRect(x: fx, y: fy, width: fw, height: fh)
            let strokeCol = f.severity == .error
                ? NSColor(calibratedRed: 1.0, green: 0.22, blue: 0.28, alpha: 0.95)
                : NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.80, alpha: 0.90)
            strokeCol.withAlphaComponent(0.18).setFill()
            box.fill()
            strokeCol.setStroke()
            let bp = NSBezierPath(rect: box)
            bp.lineWidth = 1.6
            bp.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        for rail in a.rails.prefix(5) {
            let rx = imgRect.minX + CGFloat(rail.x) * scaleX
            ("\(Int(rail.x))" as NSString).draw(at: NSPoint(x: rx - 6, y: imgRect.maxY + 4), withAttributes: tickAttrs)
        }

        NSColor(calibratedWhite: 1.0, alpha: 0.18).setStroke()
        clipPath.lineWidth = 1.2
        clipPath.stroke()

        let errs = a.findings.filter { $0.severity == .error }.count
        let warns = a.findings.filter { $0.severity == .warn }.count
        let statusText: String
        if a.coverageStatus == .blind {
            statusText = "BLIND · \(errs) err"
        } else if a.coverageStatus == .incomplete {
            statusText = "INCOMPLETE · \(errs) err"
        } else if errs == 0 && warns == 0 {
            statusText = "CLEAN · \(a.rails.count) rails"
        } else {
            statusText = "\(errs) err, \(warns) warn · \(a.rails.count) rails"
        }
        let statusCol = (errs > 0 || a.coverageStatus != .complete)
            ? NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.45, alpha: 1)
            : (warns > 0 ? NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.32, alpha: 1) : NSColor(calibratedRed: 0.35, green: 0.90, blue: 0.56, alpha: 1))
        let ftrAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: statusCol,
        ]
        (statusText as NSString).draw(in: NSRect(x: x + 4, y: imgRect.minY - 22, width: tw - 8, height: 18), withAttributes: ftrAttrs)
    }

    NSGraphicsContext.restoreGraphicsState()
    if let cgImg = rep.cgImage,
       let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: destPath) as CFURL, UTType.png.identifier as CFString, 1, nil)
    {
        let opts: [CFString: Any] = [
            kCGImagePropertyPNGDictionary: [
                kCGImagePropertyPNGCompressionFilter: 0x08,
            ],
        ]
        CGImageDestinationAddImage(dest, cgImg, opts as CFDictionary)
        if !CGImageDestinationFinalize(dest) {
            let png = rep.representation(using: .png, properties: [:])!
            try png.write(to: URL(fileURLWithPath: destPath))
        }
    } else {
        let png = rep.representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: destPath))
    }
}

// Parse positional and optional flag arguments.
var positionalArgs: [String] = []
var reportJsonPath: String? = nil
var expectedScreensPath: String? = nil
var expectedAppearancesFlag: String? = nil
var cacheFilePath: String? = nil
var auditorKeyFlag: String = ""
var noContactSheet = false
var buildId: String = ""

var argIdx = 1
let allArgs = CommandLine.arguments
while argIdx < allArgs.count {
    let arg = allArgs[argIdx]
    if arg == "--report-json" && argIdx + 1 < allArgs.count {
        reportJsonPath = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--build-id" && argIdx + 1 < allArgs.count {
        buildId = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--expected-screens" && argIdx + 1 < allArgs.count {
        expectedScreensPath = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--expected-appearances" && argIdx + 1 < allArgs.count {
        expectedAppearancesFlag = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--cache-file" && argIdx + 1 < allArgs.count {
        cacheFilePath = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--auditor-key" && argIdx + 1 < allArgs.count {
        auditorKeyFlag = allArgs[argIdx + 1]
        argIdx += 2
    } else if arg == "--no-contact-sheet" {
        noContactSheet = true
        argIdx += 1
    } else {
        positionalArgs.append(arg)
        argIdx += 1
    }
}

guard positionalArgs.count >= 2 else {
    fputs("usage: optical-redline <export_dir> <output_png> [cols] [--report-json <path>] [--build-id <id>] [--expected-screens <path>] [--expected-appearances <csv>] [--cache-file <path>] [--no-contact-sheet]\n", stderr)
    exit(2)
}
let exportDir = URL(fileURLWithPath: positionalArgs[0])
let outPng = positionalArgs[1]
let cols = positionalArgs.count >= 3 ? (Int(positionalArgs[2]) ?? 4) : 4

var expectedScreens: [ExpectedScreenSpec] = []
var expectedBySiteState: [String: ExpectedScreenSpec] = [:]
var expectedBySite: [String: ExpectedScreenSpec] = [:]
var declaredAppearances: [String] = []
if let expectedScreensPath {
    let expData = try Data(contentsOf: URL(fileURLWithPath: expectedScreensPath))
    if let env = try? JSONDecoder().decode(ExpectedScreensEnvelope.self, from: expData) {
        expectedScreens = env.screens
        if let apps = env.expected_appearances {
            for a in apps {
                let norm = a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !norm.isEmpty && !declaredAppearances.contains(norm) {
                    declaredAppearances.append(norm)
                }
            }
        }
    } else {
        expectedScreens = try JSONDecoder().decode([ExpectedScreenSpec].self, from: expData)
    }
    for spec in expectedScreens {
        let st = (spec.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !st.isEmpty {
            expectedBySiteState["\(spec.screen_site_id)|\(st)"] = spec
        }
        if expectedBySite[spec.screen_site_id] == nil {
            expectedBySite[spec.screen_site_id] = spec
        }
    }
}
if let flagApps = expectedAppearancesFlag, !flagApps.isEmpty {
    var parsed: [String] = []
    for part in flagApps.split(separator: ",") {
        let norm = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !norm.isEmpty && !parsed.contains(norm) {
            parsed.append(norm)
        }
    }
    if !parsed.isEmpty {
        declaredAppearances = parsed
    }
}

let manifestData = try Data(contentsOf: exportDir.appendingPathComponent("render_manifest.json"))

func loadRenderManifest(_ data: Data) throws -> (entries: [ManifestEntry], captureSchemaVersion: String?) {
    let decoder = JSONDecoder()
    if let entries = try? decoder.decode([ManifestEntry].self, from: data) {
        let entryVersion = entries.compactMap {
            $0.capture_schema_version?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }.first { !$0.isEmpty }
        return (entries, entryVersion)
    }
    if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        var topVersion: String? = nil
        for key in ["capture_schema_version", "captureSchemaVersion", "schema_version"] {
            if let string = object[key] as? String, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                topVersion = string.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
            if let number = object[key] as? NSNumber {
                topVersion = number.stringValue
                break
            }
        }
        for key in ["screens", "entries", "manifest", "renders", "render_manifest_entries"] {
            if let rawEntries = object[key] as? [Any] {
                let entriesData = try JSONSerialization.data(withJSONObject: rawEntries)
                let entries = try decoder.decode([ManifestEntry].self, from: entriesData)
                let entryVersion = entries.compactMap {
                    $0.capture_schema_version?.value.trimmingCharacters(in: .whitespacesAndNewlines)
                }.first { !$0.isEmpty }
                return (entries, topVersion ?? entryVersion)
            }
        }
    }
    let entries = try decoder.decode([ManifestEntry].self, from: data)
    return (entries, nil)
}

let loadedManifest = try loadRenderManifest(manifestData)
let manifest = loadedManifest.entries
let manifestCaptureSchemaVersion = loadedManifest.captureSchemaVersion

func isNonEmptyFile(_ url: URL, fm: FileManager) -> Bool {
    guard fm.fileExists(atPath: url.path),
          let attrs = try? fm.attributesOfItem(atPath: url.path),
          let size = attrs[.size] as? NSNumber
    else {
        return false
    }
    return size.int64Value > 0
}

func makeMissingCaptureAudit(
    screenSiteId: String,
    stateId: String = "",
    deviceProfileId: String = "iphone-17-pro",
    appearance: String = "light",
    dynamicTypeSize: String = "default",
    scenarioId: String = "",
    reason: String
) -> ScreenAudit {
    let W = 402.0
    let H = 874.0
    let finding = OpticalFinding(
        severity: .error,
        code: "E_MISSING_CAPTURE",
        rect: RectPt(x: 0, y: 0, width: W, height: H),
        affectedNodeId: "",
        affectedComponentName: "",
        detail: reason,
        measuredValue: "missing_or_empty_capture",
        expectedValue: "non-empty reference PNG and element_boxes.json in render_manifest.json",
        fix: "ensure StebeStoryboardHost renders and exports every compiler-declared screen_site_id",
        scrollStepIndex: 0
    )
    return ScreenAudit(
        screenId: screenSiteId,
        screenSiteId: screenSiteId,
        stateId: stateId,
        deviceProfileId: deviceProfileId,
        appearance: appearance,
        dynamicTypeSize: dynamicTypeSize,
        scenarioId: scenarioId,
        titleLine: screenSiteId,
        subtitleLine: "MISSING CAPTURE",
        widthPt: W,
        heightPt: H,
        pngPath: URL(fileURLWithPath: "/nonexistent"),
        coverageStatus: .blind,
        coverageNote: reason,
        scrollableClearedCount: 0,
        rails: [],
        findings: [finding]
    )
}

let redlineVersion = auditorKeyFlag.isEmpty ? "redline-v5" : "redline-v5:\(auditorKeyFlag)"

struct CachedRedlineScreen: Codable {
    let redline_version: String
    let capture_schema_version: String
    let screen_id: String
    let reference_png_path: String
    let element_boxes_json_path: String
    let content_hash: String
    let element_boxes_sha256: String
    let scroll_image_hashes: [String: String]
    let expected_screens_hash: String
    let audit: ScreenAudit
}

struct RedlineCacheFile: Codable {
    let schema_version: UInt32
    let redline_version: String
    var screens: [String: CachedRedlineScreen]
}

struct ScreenCacheLookup {
    let identity: String
    let redlineVersion: String
    let captureSchemaVersion: String
    let referencePngPath: String
    let elementBoxesJsonPath: String
    let contentHash: String
    let elementBoxesSHA: String
    let scrollImageHashes: [String: String]
    let expectedScreensHash: String

    func matches(_ cached: CachedRedlineScreen) -> Bool {
        cached.redline_version == redlineVersion
            && cached.capture_schema_version == captureSchemaVersion
            && cached.screen_id == identity
            && cached.reference_png_path == referencePngPath
            && cached.element_boxes_json_path == elementBoxesJsonPath
            && cached.content_hash == contentHash
            && cached.element_boxes_sha256 == elementBoxesSHA
            && cached.scroll_image_hashes == scrollImageHashes
            && cached.expected_screens_hash == expectedScreensHash
    }
}

func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func normalizedAppearance(_ value: String?) -> String {
    let raw = (value ?? "light").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return raw.isEmpty ? "light" : raw
}

func screenIdentity(_ entry: ManifestEntry) -> String {
    let state = (entry.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return [
        entry.screen_site_id,
        state,
        entry.device_profile_id ?? "",
        normalizedAppearance(entry.appearance),
        entry.dynamic_type_size ?? "",
        entry.scenario_id ?? ""
    ].joined(separator: "|")
}

func scrollImageHashes(for screen: ScreenBoxes, baseDir: URL) -> [String: String] {
    var hashes: [String: String] = [:]
    for region in screen.scroll_regions ?? [] {
        guard let rawPath = region.full_content_png_path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawPath.isEmpty, hashes[rawPath] == nil else { continue }
        let url = baseDir.appendingPathComponent(rawPath)
        if let data = try? Data(contentsOf: url) {
            hashes[rawPath] = sha256Hex(data)
        } else {
            hashes[rawPath] = "missing"
        }
    }
    return hashes
}

func expectedScreensHash(_ spec: ExpectedScreenSpec?) -> String {
    guard let spec else { return "none" }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(spec) else { return "unencodable" }
    return sha256Hex(data)
}

func writeRedlineCacheAtomically(_ cache: RedlineCacheFile, to url: URL) throws {
    let fm = FileManager.default
    let dir = url.deletingLastPathComponent()
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(cache)
    let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(ProcessInfo.processInfo.processIdentifier)")
    try data.write(to: tmp)
    if rename(tmp.path, url.path) != 0 {
        let code = errno
        try? fm.removeItem(at: tmp)
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
            NSLocalizedDescriptionKey: "atomic cache rename failed: \(String(cString: strerror(code)))"
        ])
    }
}

var audits: [ScreenAudit] = []
var totalErrors = 0
var totalWarns = 0
var skippedNoPng = 0
var validCapturedKeys = Set<String>()
var reportedMissingKeys = Set<String>()
var requiredAppearances: [String] = declaredAppearances
if requiredAppearances.isEmpty {
    for entry in manifest {
        let app = (entry.appearance ?? "light").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let norm = app.isEmpty ? "light" : app
        if !requiredAppearances.contains(norm) {
            requiredAppearances.append(norm)
        }
    }
}
if requiredAppearances.isEmpty {
    requiredAppearances = ["light"]
}
let fm = FileManager.default

func emitScreenAudit(_ a: ScreenAudit) {
    audits.append(a)
    let railList = a.rails.map { "\(Int($0.x))pt(\($0.count))" }.joined(separator: ", ")
    let clearedSuffix = a.scrollableClearedCount > 0 ? " scrollable_cleared=\(a.scrollableClearedCount)" : ""
    print("SCREEN \(a.screenId): coverage=\(a.coverageStatus.rawValue) rails=[\(railList)] findings=\(a.findings.count)\(clearedSuffix)")
    for f in a.findings {
        if f.severity == .error { totalErrors += 1 } else { totalWarns += 1 }
        print("  [\(f.severity.rawValue)] \(f.code): \(f.detail) -> \(f.fix)")
    }
}

let manifestIdentities = Set(manifest.map { screenIdentity($0) })
var nextCacheScreens: [String: CachedRedlineScreen] = [:]
let cacheURL = cacheFilePath.map { URL(fileURLWithPath: $0) }
if let cacheURL, let cacheData = try? Data(contentsOf: cacheURL),
   let decodedCache = try? JSONDecoder().decode(RedlineCacheFile.self, from: cacheData),
   decodedCache.schema_version == 1,
   decodedCache.redline_version == redlineVersion {
    nextCacheScreens = decodedCache.screens
}

for entry in manifest {
    let refPng = (entry.reference_png_path ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let entryState = (entry.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let matchedSpec = expectedBySiteState["\(entry.screen_site_id)|\(entryState)"] ?? expectedBySite[entry.screen_site_id]
    let isExpected = matchedSpec != nil
    let pngUrl = refPng.isEmpty ? nil : exportDir.appendingPathComponent(refPng)
    let pngValid = pngUrl.map { isNonEmptyFile($0, fm: fm) } ?? false
    let boxesUrl = exportDir.appendingPathComponent(entry.element_boxes_json_path)
    let boxesValid = isNonEmptyFile(boxesUrl, fm: fm)

    let entryApp = normalizedAppearance(entry.appearance)
    let normApp = entryApp
    let captureKey = "\(entry.screen_site_id)|\(normApp)"
    let captureStateKey = "\(entry.screen_site_id)|\(entryState)|\(normApp)"

    if !pngValid || !boxesValid {
        if isExpected || !refPng.isEmpty {
            let reason: String
            if refPng.isEmpty {
                reason = "expected screen \"\(entry.screen_site_id)\" (\(normApp)) has empty reference_png_path in render_manifest.json"
            } else if !pngValid {
                reason = "screen \"\(entry.screen_site_id)\" (\(normApp)) reference PNG \"\(refPng)\" is missing or 0 bytes"
            } else {
                reason = "screen \"\(entry.screen_site_id)\" (\(normApp)) element_boxes file \"\(entry.element_boxes_json_path)\" is missing or 0 bytes"
            }
            reportedMissingKeys.insert(captureKey)
            reportedMissingKeys.insert(captureStateKey)
            emitScreenAudit(makeMissingCaptureAudit(
                screenSiteId: entry.screen_site_id,
                stateId: entryState,
                deviceProfileId: entry.device_profile_id ?? "iphone-17-pro",
                appearance: normApp,
                dynamicTypeSize: entry.dynamic_type_size ?? "default",
                scenarioId: entry.scenario_id ?? "",
                reason: reason
            ))
        } else {
            skippedNoPng += 1
        }
        continue
    }

    let identity = screenIdentity(entry)
    var a: ScreenAudit
    if cacheURL != nil {
        let boxData = try Data(contentsOf: boxesUrl)
        let boxesScreen = try JSONDecoder().decode(ScreenBoxes.self, from: boxData)
        let entrySchema = entry.capture_schema_version?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let captureSchema = "\(manifestCaptureSchemaVersion ?? "unversioned")|\((entrySchema?.isEmpty == false ? entrySchema! : "inherit"))"
        let contentHash: String
        if let manifestHash = entry.content_hash?.trimmingCharacters(in: .whitespacesAndNewlines), !manifestHash.isEmpty {
            contentHash = manifestHash
        } else if let pngUrl {
            contentHash = sha256Hex(try Data(contentsOf: pngUrl))
        } else {
            contentHash = "missing"
        }
        let boxesSHA: String
        if let manifestBoxesHash = entry.element_boxes_sha256?.trimmingCharacters(in: .whitespacesAndNewlines), !manifestBoxesHash.isEmpty {
            boxesSHA = manifestBoxesHash
        } else {
            boxesSHA = sha256Hex(boxData)
        }
        let lookup = ScreenCacheLookup(
            identity: identity,
            redlineVersion: redlineVersion,
            captureSchemaVersion: captureSchema,
            referencePngPath: refPng,
            elementBoxesJsonPath: entry.element_boxes_json_path,
            contentHash: contentHash,
            elementBoxesSHA: boxesSHA,
            scrollImageHashes: scrollImageHashes(for: boxesScreen, baseDir: exportDir),
            expectedScreensHash: expectedScreensHash(matchedSpec)
        )
        if let cached = nextCacheScreens[identity], lookup.matches(cached) {
            a = cached.audit
            if let pngUrl { a.pngPath = pngUrl }
        } else {
            a = try auditScreen(entry, baseDir: exportDir, expectedSpec: matchedSpec, prefetchedBoxData: boxData, prefetchedScreen: boxesScreen)
            nextCacheScreens[identity] = CachedRedlineScreen(
                redline_version: redlineVersion,
                capture_schema_version: captureSchema,
                screen_id: identity,
                reference_png_path: refPng,
                element_boxes_json_path: entry.element_boxes_json_path,
                content_hash: contentHash,
                element_boxes_sha256: boxesSHA,
                scroll_image_hashes: lookup.scrollImageHashes,
                expected_screens_hash: lookup.expectedScreensHash,
                audit: a
            )
        }
    } else {
        a = try auditScreen(entry, baseDir: exportDir, expectedSpec: matchedSpec)
    }
    validCapturedKeys.insert(captureKey)
    validCapturedKeys.insert(captureStateKey)
    emitScreenAudit(a)
}

for spec in expectedScreens {
    let specState = (spec.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    for app in requiredAppearances {
        let key = specState.isEmpty ? "\(spec.screen_site_id)|\(app)" : "\(spec.screen_site_id)|\(specState)|\(app)"
        if validCapturedKeys.contains(key) || reportedMissingKeys.contains(key) {
            continue
        }
        reportedMissingKeys.insert(key)
        let stateLabel = specState.isEmpty ? app : "\(specState), \(app)"
        emitScreenAudit(makeMissingCaptureAudit(
            screenSiteId: spec.screen_site_id,
            stateId: specState,
            appearance: app,
            reason: "compiler-expected screen \"\(spec.screen_site_id)\" (\(stateLabel)) is missing from render_manifest.json"
        ))
    }
}

func parseJourneyFrameSite(_ site: String) -> (journey: String, step: Int)? {
    guard site.hasPrefix("journey.") else { return nil }
    let rest = site.dropFirst("journey.".count)
    guard let dot = rest.lastIndex(of: ".") else { return nil }
    let jname = String(rest[..<dot])
    let suffix = String(rest[rest.index(after: dot)...])
    if suffix == "start" { return (jname, -1) }
    if suffix.hasPrefix("step_"), let n = Int(suffix.dropFirst("step_".count)) {
        return (jname, n)
    }
    return nil
}

func detectPostTapLayoutJumps(
    manifest: [ManifestEntry],
    baseDir: URL,
    audits: inout [ScreenAudit],
    totalWarns: inout Int
) {
    struct IndexedFrame {
        let auditIndex: Int
        let step: Int
        let boxes: ScreenBoxes
    }

    var manifestByKey: [String: ManifestEntry] = [:]
    for entry in manifest {
        let app = (entry.appearance ?? "light").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normApp = app.isEmpty ? "light" : app
        let key = "\(entry.screen_site_id)|\(entry.state_id ?? "")|\(entry.device_profile_id ?? "")|\(normApp)|\(entry.dynamic_type_size ?? "")"
        manifestByKey[key] = entry
    }

    var groups: [String: [IndexedFrame]] = [:]
    let decoder = JSONDecoder()
    for (idx, a) in audits.enumerated() {
        guard let parsed = parseJourneyFrameSite(a.screenSiteId) else { continue }
        let key = "\(a.screenSiteId)|\(a.stateId)|\(a.deviceProfileId)|\(a.appearance)|\(a.dynamicTypeSize)"
        guard let entry = manifestByKey[key] else { continue }
        let boxesUrl = baseDir.appendingPathComponent(entry.element_boxes_json_path)
        guard let data = try? Data(contentsOf: boxesUrl),
              let boxes = try? decoder.decode(ScreenBoxes.self, from: data)
        else { continue }
        let gkey = "\(parsed.journey)|\(a.stateId)|\(a.deviceProfileId)|\(a.appearance)|\(a.dynamicTypeSize)"
        groups[gkey, default: []].append(IndexedFrame(auditIndex: idx, step: parsed.step, boxes: boxes))
    }

    for (_, rawFrames) in groups {
        let frames = rawFrames.sorted { $0.step < $1.step }
        guard frames.count >= 2 else { continue }
        for i in 1..<frames.count {
            let prev = frames[i - 1]
            let curr = frames[i]
            guard curr.step == prev.step + 1 else { continue }

            var prevInstances: [String: ComponentInstanceBox] = [:]
            for ci in prev.boxes.component_instances ?? [] {
                guard (ci.scroll_step_index ?? 0) == 0,
                      let cname = ci.component_name, !cname.isEmpty,
                      let rid = ci.record_id, !rid.isEmpty
                else { continue }
                let k = "\(cname)|\(rid)"
                if prevInstances[k] == nil { prevInstances[k] = ci }
            }

            var sharedCount = 0
            var jumps: [(key: String, comp: String, rid: String, prevY: Double, currY: Double, delta: Double, rect: RectPt)] = []
            for ci in curr.boxes.component_instances ?? [] {
                guard (ci.scroll_step_index ?? 0) == 0,
                      let cname = ci.component_name, !cname.isEmpty,
                      let rid = ci.record_id, !rid.isEmpty
                else { continue }
                let k = "\(cname)|\(rid)"
                guard let before = prevInstances[k] else { continue }
                sharedCount += 1
                let inPrevViewport = before.frame_pt.y >= 0 && before.frame_pt.y < prev.boxes.logical_height_pt
                let inCurrViewport = ci.frame_pt.y >= 0 && ci.frame_pt.y < curr.boxes.logical_height_pt
                guard inPrevViewport && inCurrViewport else { continue }
                guard abs(ci.frame_pt.width - before.frame_pt.width) <= 12.0 else { continue }
                let delta = ci.frame_pt.y - before.frame_pt.y
                if abs(delta) > 24.0 {
                    jumps.append((k, cname, rid, before.frame_pt.y, ci.frame_pt.y, delta, ci.frame_pt))
                }
            }
            guard sharedCount >= 2 && !jumps.isEmpty else { continue }
            jumps.sort { abs($0.delta) > abs($1.delta) }
            for jump in jumps.prefix(3) {
                let dir = jump.delta > 0 ? "down" : "up"
                let mag = Int(abs(jump.delta).rounded())
                let f = OpticalFinding(
                    severity: .warn,
                    code: "LAYOUT_JUMP",
                    rect: jump.rect,
                    affectedNodeId: jump.key,
                    affectedComponentName: jump.comp,
                    detail: "sibling \(jump.comp) (\(jump.rid)) shifted \(mag)pt \(dir) after tap (y=\(Int(jump.prevY.rounded()))pt -> \(Int(jump.currY.rounded()))pt)",
                    measuredValue: "\(mag)pt vertical shift",
                    expectedValue: "<= 24pt vertical shift",
                    fix: "keep sibling controls vertically anchored across in-place state updates or move transient detail out of the shared row flow",
                    scrollStepIndex: 0
                )
                audits[curr.auditIndex].findings.append(f)
                totalWarns += 1
                print("  [WARN] \(f.code) on \(audits[curr.auditIndex].screenId): \(f.detail) -> \(f.fix)")
            }
        }
    }
}

if let cacheURL {
    var pruned: [String: CachedRedlineScreen] = [:]
    for (identity, cached) in nextCacheScreens where manifestIdentities.contains(identity) {
        pruned[identity] = cached
    }
    let cacheToWrite = RedlineCacheFile(schema_version: 1, redline_version: redlineVersion, screens: pruned)
    do {
        try writeRedlineCacheAtomically(cacheToWrite, to: cacheURL)
    } catch {
        fputs("optical-redline: warning: could not write cache \(cacheURL.path): \(error)\n", stderr)
    }
}

detectPostTapLayoutJumps(manifest: manifest, baseDir: exportDir, audits: &audits, totalWarns: &totalWarns)

if let reportJsonPath {
    let report = buildStructuredReport(audits, buildId: buildId)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let jsonData = try encoder.encode(report)
    try jsonData.write(to: URL(fileURLWithPath: reportJsonPath), options: .atomic)
}

let renderContactSheet = !noContactSheet && outPng != "-"
if renderContactSheet {
    try renderRedlineSheet(audits, cols: cols, destPath: outPng)
}
let outputSuffix = renderContactSheet ? outPng : "(contact sheet skipped)"
print("OPTICAL REDLINE COMPLETE: \(audits.count) screens (\(skippedNoPng) variants without reference PNG skipped), \(totalErrors) errors, \(totalWarns) warnings -> \(outputSuffix)")
if totalErrors > 0 {
    let artifactHint = renderContactSheet ? "inspect layout.txt and \(outPng)" : "inspect layout.txt"
    fputs("error[E_OPTICAL_REDLINE]: optical audit failed with \(totalErrors) error(s) across \(audits.count) screen(s); \(artifactHint)\n", stderr)
    exit(1)
}
