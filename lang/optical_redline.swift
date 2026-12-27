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
// Usage: optical-redline <export_dir> <output_png> [cols] [--report-json <path>] [--build-id <id>] [--expected-screens <path>]

import AppKit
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
    let intrinsic_text_width_pt: Double?
    let is_text_truncated: Bool?
    let is_clipped: Bool?
    let font_size_pt: Double?
    let is_interactive: Bool?
    let component_instance_id: String?
    let control_id: String?
    let scroll_step_index: UInt32?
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

struct ManifestEntry: Decodable {
    let screen_site_id: String
    let state_id: String?
    let device_profile_id: String?
    let appearance: String?
    let dynamic_type_size: String?
    let scenario_id: String?
    let element_boxes_json_path: String
    let reference_png_path: String?
}

struct ExpectedScreenSpec: Decodable {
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

enum CoverageStatus: String {
    case complete = "MEASUREMENT_COVERAGE_STATUS_COMPLETE"
    case incomplete = "MEASUREMENT_COVERAGE_STATUS_INCOMPLETE"
    case blind = "MEASUREMENT_COVERAGE_STATUS_BLIND"
}

struct OpticalFinding {
    enum Severity: String {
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
}

struct Rail {
    let x: Double
    let count: Int
    let minY: Double
    let maxY: Double
    let memberNodeIds: [String]
}

struct ScreenAudit {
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
    let pngPath: URL
    let coverageStatus: CoverageStatus
    let coverageNote: String
    let scrollableClearedCount: Int
    let rails: [Rail]
    let findings: [OpticalFinding]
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

func auditScreen(_ entry: ManifestEntry, baseDir: URL, expectedSpec: ExpectedScreenSpec? = nil) throws -> ScreenAudit {
    let boxData = try Data(contentsOf: baseDir.appendingPathComponent(entry.element_boxes_json_path))
    let screen = try JSONDecoder().decode(ScreenBoxes.self, from: boxData)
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

    // Measure collisions in a common frame. A lazy row from a later scroll
    // offset never occupies the same screen as the initial set of rows.
    let initialElements = screen.elements.filter { ($0.scroll_step_index ?? 0) == 0 }
    let rawTextBoxes = initialElements.filter { el in
        let t = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty && el.frame_pt.width > 2 && el.frame_pt.height > 2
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
            guard other.node_id != el.node_id, other.is_interactive != true else { return false }
            let ot = (other.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ot.isEmpty, combined.contains(ot) else { return false }
            return rectContains(f, other.frame_pt, tolerance: 2.0)
        }
        return enclosedChildren.count >= 2 || enclosedChildren.contains {
            isDescendant($0, of: el) || (el.control_id?.isEmpty == false && $0.control_id == el.control_id)
        }
    }.map(\.node_id))
    let textBoxes = rawTextBoxes.filter { !spokenLabels.contains($0.node_id) }

    // 0. Measurement coverage honesty — recompute observed elements directly from `elements[]`,
    //    NEVER trust JSON counters or unattributed placeholder strings!
    let trimmedElementTexts = screen.elements.filter { !spokenLabels.contains($0.node_id) }.map {
        ($0.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let actualRealTextCount = UInt32(trimmedElementTexts.filter {
        !$0.isEmpty && $0 != "SwiftUI.Text" && $0 != "[clipped text]"
    }.count)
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
        for inst in componentInstances {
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
        let obsLower = Set(trimmedElementTexts.map { $0.lowercased() })
        var missingTexts: [String] = []
        for expT in expectedTexts {
            let low = expT.lowercased()
            if !obsLower.contains(low) && !obsLower.contains(where: { $0.contains(low) }) {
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

    // 1. Text truncation (TEXT_TRUNCATED) and narrow-glyph clipping (TEXT_CLIPPED)
    for tb in textBoxes {
        let txt = (tb.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if tb.is_text_truncated == true || txt.contains("…") {
            findings.append(OpticalFinding(
                severity: .error,
                code: "TEXT_TRUNCATED",
                rect: tb.frame_pt,
                affectedNodeId: tb.node_id,
                affectedComponentName: tb.swift_component_name ?? "",
                detail: "\"\(txt)\" truncated at (\(Int(tb.frame_pt.x)),\(Int(tb.frame_pt.y)))",
                measuredValue: "\(Int(tb.frame_pt.width))pt",
                expectedValue: "\(Int(tb.intrinsic_text_width_pt ?? tb.frame_pt.width))pt",
                fix: "widen container, remove competing inline chip, or allow native toolbar pill sizing",
                scrollStepIndex: 0
            ))
        }
        if tb.is_clipped == true {
            let intrinsicW = tb.intrinsic_text_width_pt ?? tb.frame_pt.width
            findings.append(OpticalFinding(
                severity: .error,
                code: "TEXT_CLIPPED",
                rect: tb.frame_pt,
                affectedNodeId: tb.node_id,
                affectedComponentName: tb.swift_component_name ?? "",
                detail: "\"\(txt)\" clipped inside \(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt bounds (intrinsic width \(Int(intrinsicW))pt)",
                measuredValue: "\(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt",
                expectedValue: ">=\(Int(ceil(intrinsicW)))pt",
                fix: "widen container or apply .fixedSize() so glyph bounds fit without clipping",
                scrollStepIndex: 0
            ))
        }
    }

    // 2. Dominant leading vertical rails in content area (leading half of screen; excluding native DatePicker
    //    inline pills, nav bar chrome, and square icon-only accessibility buttons like SF Symbol checkboxes)
    let bodyTexts = textBoxes.filter { el in
        let f = el.frame_pt
        guard f.y > 48 && f.y < H - 80 && f.x < W * 0.48 else {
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

    struct RailCluster {
        var sum: Double
        var count: Int
        var minY: Double
        var maxY: Double
        var nodeIds: [String]
    }
    var clusters: [RailCluster] = []
    for tb in bodyTexts.sorted(by: { $0.frame_pt.x < $1.frame_pt.x }) {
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
    let dominantRails = clusters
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
    for tb in bodyTexts where !isNativeBarButtonChrome(tb.swift_component_name) {
        if let nearest = strongRails.min(by: { abs($0.x - tb.frame_pt.x) < abs($1.x - tb.frame_pt.x) }) {
            let delta = abs(tb.frame_pt.x - nearest.x)
            if delta >= 2.5 && delta <= 7.5 {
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
        let t = (el.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let f = el.frame_pt
        return t.isEmpty && f.width >= 10 && f.width <= 44 && f.height >= 10 && f.height <= 44
            && abs(f.width - f.height) <= 12 && f.y > 54 && f.y < H - 80
            && !fixedChromeRects.contains(where: { rectContains($0, f) })
            && !isElementPartOfFixedChrome(el)
            && !isNativeBackButtonInnerElement(el, allElements: screen.elements)
    }
    for tb in bodyTexts {
        let fs = max(11.0, tb.font_size_pt ?? 15.0)
        let isMultiLine = tb.frame_pt.height >= fs * 2.1
        let targetMidY = isMultiLine ? (tb.frame_pt.y + fs * 0.65) : tb.frame_pt.midY
        for ic in iconBoxes {
            let hGap = tb.frame_pt.x - ic.frame_pt.maxX
            if hGap >= 1 && hGap <= 28 && ic.frame_pt.maxY >= tb.frame_pt.y - 4 && ic.frame_pt.y <= tb.frame_pt.maxY + 4 {
                let dy = abs(ic.frame_pt.midY - targetMidY)
                let belongsToCloserLine = bodyTexts.contains { other in
                    other.node_id != tb.node_id
                        && abs(other.frame_pt.x - tb.frame_pt.x) <= 4.0
                        && abs(ic.frame_pt.midY - other.frame_pt.midY) + 1.0 < dy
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
                } else if !isMultiLine && (dy > 4.5 || hGap > 22.0) {
                    let txt = String((tb.rendered_text ?? "").prefix(26))
                    findings.append(OpticalFinding(
                        severity: .warn,
                        code: "ICON_TEXT_MISALIGNED",
                        rect: ic.frame_pt,
                        affectedNodeId: ic.node_id,
                        affectedComponentName: ic.swift_component_name ?? "",
                        detail: "icon beside \"\(txt)\" has dy=\(String(format: "%.1f", dy))pt, gap=\(String(format: "%.1f", hGap))pt",
                        measuredValue: "dy=\(String(format: "%.1f", dy))pt, gap=\(String(format: "%.1f", hGap))pt",
                        expectedValue: "dy<=4.5pt, gap<=22.0pt",
                        fix: "use native Label or tight HStack(alignment: .center) spacing so icon and text align cleanly",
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
    for el in targets where !duplicateTargets.contains(el.node_id) {
        let f = el.frame_pt
        if f.width > 1 && f.height > 1 && f.y >= 44 && f.maxY <= H + 2 {
            if f.width < 43.5 || f.height < 43.5 {
                let label = (el.rendered_text ?? el.swift_component_name ?? el.node_id)
                findings.append(OpticalFinding(
                    severity: .error,
                    code: "SMALL_HIT_TARGET",
                    rect: f,
                    affectedNodeId: el.node_id,
                    affectedComponentName: el.swift_component_name ?? "",
                    detail: "interactive \"\(String(label.prefix(24)))\" is \(Int(f.width))x\(Int(f.height))pt (< 44pt Apple HIG floor)",
                    measuredValue: "\(Int(f.width))x\(Int(f.height))pt",
                    expectedValue: ">=44x44pt",
                    fix: "expand hit region to at least 44x44pt via .frame(minWidth: 44, minHeight: 44) or native toolbar/control chrome",
                    scrollStepIndex: el.scroll_step_index ?? 0
                ))
            }
        }
    }

    // 3c. Compact badge/pill text wrapping awkwardly across multiple lines
    for tb in bodyTexts where (tb.font_size_pt ?? 0) > 0 && !isNativeBarButtonChrome(tb.swift_component_name) {
        let txt = (tb.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fs = max(9.0, tb.font_size_pt ?? 13.0)
        if txt.count >= 4 && txt.count <= 16 && tb.frame_pt.width < 96 && tb.frame_pt.height > fs * 2.0 {
            findings.append(OpticalFinding(
                severity: .error,
                code: "WRAPPED_BADGE",
                rect: tb.frame_pt,
                affectedNodeId: tb.node_id,
                affectedComponentName: tb.swift_component_name ?? "",
                detail: "compact label \"\(txt)\" wrapped into \(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt box",
                measuredValue: "\(Int(tb.frame_pt.width))x\(Int(tb.frame_pt.height))pt",
                expectedValue: "single-line height <= \(Int(fs * 2.0))pt",
                fix: "apply .fixedSize(horizontal: true, vertical: false) or widen badge container",
                scrollStepIndex: 0
            ))
        }
    }

    // 4. Horizontal dividers starting halfway under leading icons
    let dividers = screen.elements.filter { el in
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
                    (1...28).contains(label.x - f.maxX)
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

    // 5. Text-vs-text overlap / floating chrome collision
    var reportedPairs = Set<String>()
    for i in 0..<textBoxes.count {
        for j in (i + 1)..<textBoxes.count {
            let a = textBoxes[i], b = textBoxes[j]
            let ta = (a.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tb = (b.rendered_text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if ta == tb { continue }
            if (a.scroll_step_index ?? 0) != (b.scroll_step_index ?? 0) { continue }
            if a.parent_node_id == b.node_id || b.parent_node_id == a.node_id { continue }
            if isNativeFormOrSystemInputChrome(a, byId: elementById, datePickerRects: datePickerRects)
                || isNativeFormOrSystemInputChrome(b, byId: elementById, datePickerRects: datePickerRects)
            {
                continue
            }
            if (isNativeBarButtonChrome(a.swift_component_name) || isNativeBackButtonInnerElement(a, allElements: screen.elements))
                && (isNativeBarButtonChrome(b.swift_component_name) || isNativeBackButtonInnerElement(b, allElements: screen.elements))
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
            if isElementPartOfFixedChrome(a) && canScrollClearAboveBar(b.frame_pt, bar: a.frame_pt, scrollRegions: scrollRegions) {
                continue
            }
            if isElementPartOfFixedChrome(b) && canScrollClearAboveBar(a.frame_pt, bar: b.frame_pt, scrollRegions: scrollRegions) {
                continue
            }
            if let ov = overlapRect(a.frame_pt, b.frame_pt), ov.width > 6 && ov.height > 6 {
                let key = "\(min(ta, tb))|\(max(ta, tb))"
                if reportedPairs.insert(key).inserted {
                    let isBar = a.frame_pt.y > H - 96 || b.frame_pt.y > H - 96
                    findings.append(OpticalFinding(
                        severity: .error,
                        code: isBar ? "BAR_OVERLAP" : "TEXT_OVERLAP",
                        rect: ov,
                        affectedNodeId: a.node_id,
                        affectedComponentName: a.swift_component_name ?? "",
                        detail: "\"\(String(ta.prefix(20)))\" collides with \"\(String(tb.prefix(20)))\" (\(Int(ov.width))x\(Int(ov.height))pt)",
                        measuredValue: "\(Int(ov.width))x\(Int(ov.height))pt overlap",
                        expectedValue: "0pt overlap",
                        fix: isBar ? "add bottom safe-area inset or use native List/ScrollView inset behind floating TabView" : "separate sibling frames or increase container width",
                        scrollStepIndex: 0
                    ))
                }
            }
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
                scroll_step_index: f.scrollStepIndex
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

        for f in a.findings {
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
    } else {
        positionalArgs.append(arg)
        argIdx += 1
    }
}

guard positionalArgs.count >= 2 else {
    fputs("usage: optical-redline <export_dir> <output_png> [cols] [--report-json <path>] [--build-id <id>] [--expected-screens <path>] [--expected-appearances <csv>]\n", stderr)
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
let manifest = try JSONDecoder().decode([ManifestEntry].self, from: manifestData)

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

for entry in manifest {
    let refPng = (entry.reference_png_path ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let entryState = (entry.state_id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let matchedSpec = expectedBySiteState["\(entry.screen_site_id)|\(entryState)"] ?? expectedBySite[entry.screen_site_id]
    let isExpected = matchedSpec != nil
    let pngUrl = refPng.isEmpty ? nil : exportDir.appendingPathComponent(refPng)
    let pngValid = pngUrl.map { isNonEmptyFile($0, fm: fm) } ?? false
    let boxesUrl = exportDir.appendingPathComponent(entry.element_boxes_json_path)
    let boxesValid = isNonEmptyFile(boxesUrl, fm: fm)

    let entryApp = (entry.appearance ?? "light").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let normApp = entryApp.isEmpty ? "light" : entryApp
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

    let a = try auditScreen(entry, baseDir: exportDir, expectedSpec: matchedSpec)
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

if let reportJsonPath {
    let report = buildStructuredReport(audits, buildId: buildId)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let jsonData = try encoder.encode(report)
    try jsonData.write(to: URL(fileURLWithPath: reportJsonPath), options: .atomic)
}

try renderRedlineSheet(audits, cols: cols, destPath: outPng)
print("OPTICAL REDLINE COMPLETE: \(audits.count) screens (\(skippedNoPng) variants without reference PNG skipped), \(totalErrors) errors, \(totalWarns) warnings -> \(outPng)")
if totalErrors > 0 {
    fputs("error[E_OPTICAL_REDLINE]: optical audit failed with \(totalErrors) error(s) across \(audits.count) screen(s); inspect layout.txt and \(outPng)\n", stderr)
    exit(1)
}
