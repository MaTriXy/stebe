import Foundation
import SwiftUI
#if STEBE_EXPORT_HOST && !STEBE_BUILDING_EXPORTER_CORE
import StebeLayerExporterCore
#endif

public struct StebeComponentBoundsEntry: Equatable {
    public let instanceID: String
    public let componentName: String
    public let recordID: String
    public let anchor: Anchor<CGRect>

    public init(instanceID: String, componentName: String, recordID: String, anchor: Anchor<CGRect>) {
        self.instanceID = instanceID
        self.componentName = componentName
        self.recordID = recordID
        self.anchor = anchor
    }
}

public struct StebeComponentBoundsKey: PreferenceKey {
    public static var defaultValue: [StebeComponentBoundsEntry] { [] }
    public static func reduce(value: inout [StebeComponentBoundsEntry], nextValue: () -> [StebeComponentBoundsEntry]) {
        value.append(contentsOf: nextValue())
    }
}

public struct StebeTextBoundsEntry: Equatable {
    public let text: String
    public let copyKey: String
    public var role: String = ""
    public var componentInstanceID: String = ""
    public let anchor: Anchor<CGRect>

    public init(text: String, copyKey: String = "", anchor: Anchor<CGRect>) {
        self.text = text
        self.copyKey = copyKey
        self.anchor = anchor
    }
}

public struct StebeTextBoundsKey: PreferenceKey {
    public static var defaultValue: [StebeTextBoundsEntry] { [] }
    public static func reduce(value: inout [StebeTextBoundsEntry], nextValue: () -> [StebeTextBoundsEntry]) {
        value.append(contentsOf: nextValue())
    }
}

public struct StebeControlBoundsEntry: Equatable {
    public let controlID: String
    public var recordID: String
    public let accessibilityIdentifier: String
    public var isEnabled: Bool
    public var componentInstanceID: String = ""
    public let anchor: Anchor<CGRect>
}

public struct StebeControlBoundsKey: PreferenceKey {
    public static var defaultValue: [StebeControlBoundsEntry] { [] }
    public static func reduce(value: inout [StebeControlBoundsEntry], nextValue: () -> [StebeControlBoundsEntry]) {
        value.append(contentsOf: nextValue())
    }
}

public struct StebeSemanticAnchorEntry: Equatable {
    public let semanticID: String
    public let anchor: Anchor<CGRect>

    public init(semanticID: String, anchor: Anchor<CGRect>) {
        self.semanticID = semanticID
        self.anchor = anchor
    }
}

public struct StebeSemanticAnchorKey: PreferenceKey {
    public static var defaultValue: [StebeSemanticAnchorEntry] { [] }
    public static func reduce(value: inout [StebeSemanticAnchorEntry], nextValue: () -> [StebeSemanticAnchorEntry]) {
        value.append(contentsOf: nextValue())
    }
}

public enum StebeExportModalHook {
    public nonisolated(unsafe) static var wrapSheet: (@MainActor (AnyView) -> AnyView)?
}

/// Only active while a fresh isolated preview is mounted for a specific action.
@MainActor
enum PreviewDispatch {
    static var visible: [String: @MainActor () -> Void]?
    static var target: (String, String)?
    static var perform: (@MainActor () -> Void)?
}

private struct StebeControlBounds: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    // Join the anchor to this mounted instance only. The temporary ID never
    // leaves the renderer, even for repeated rows of the same control.
    @State private var identifier = UUID().uuidString
    let controlID: String
    let recordID: String
    let perform: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityIdentifier(identifier)
            .onAppear {
                if isEnabled && recordID.isEmpty { PreviewDispatch.visible?[controlID] = perform }
                if isEnabled, let target = PreviewDispatch.target, target == (controlID, recordID) {
                    PreviewDispatch.perform = perform
                }
            }
            .transformAnchorPreference(key: StebeControlBoundsKey.self, value: .bounds) { value, anchor in
                value.append(
                    StebeControlBoundsEntry(
                        controlID: controlID,
                        recordID: recordID,
                        accessibilityIdentifier: identifier,
                        isEnabled: isEnabled,
                        anchor: anchor
                    )
                )
            }
    }
}

public extension View {
    @ViewBuilder
    func stebeSemanticAnchor(_ semanticID: String) -> some View {
        #if STEBE_EXPORT_HOST
        transformAnchorPreference(key: StebeSemanticAnchorKey.self, value: .bounds) { value, anchor in
            value.append(StebeSemanticAnchorEntry(semanticID: semanticID, anchor: anchor))
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func stebeTrackComponent(_ componentName: String, instanceID: String, recordID: String = "") -> some View {
        #if STEBE_EXPORT_HOST
        transformAnchorPreference(key: StebeComponentBoundsKey.self, value: .bounds) { value, anchor in
            value = value.map {
                StebeComponentBoundsEntry(
                    instanceID: "\(instanceID)/\($0.instanceID)",
                    componentName: $0.componentName,
                    recordID: $0.recordID.isEmpty ? recordID : $0.recordID,
                    anchor: $0.anchor
                )
            }
            value.append(StebeComponentBoundsEntry(instanceID: instanceID, componentName: componentName, recordID: recordID, anchor: anchor))
        }
        .transformPreference(StebeTextBoundsKey.self) { texts in
            for i in texts.indices {
                let child = texts[i].componentInstanceID
                texts[i].componentInstanceID = child.isEmpty ? instanceID : instanceID + "/" + child
            }
        }
        .transformPreference(StebeControlBoundsKey.self) { controls in
            for i in controls.indices {
                let child = controls[i].componentInstanceID
                controls[i].componentInstanceID = child.isEmpty ? instanceID : instanceID + "/" + child
                if controls[i].recordID.isEmpty { controls[i].recordID = recordID }
            }
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func stebeTrackText(_ text: String, copyKey: String = "") -> some View {
        #if STEBE_EXPORT_HOST
        transformAnchorPreference(key: StebeTextBoundsKey.self, value: .bounds) { value, anchor in
            value.append(StebeTextBoundsEntry(text: text, copyKey: copyKey, anchor: anchor))
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func stebeTrackControl(_ controlID: String, recordID: @autoclosure () -> String = "", perform: (@MainActor () -> Void)? = nil) -> some View {
        #if STEBE_EXPORT_HOST
        modifier(StebeControlBounds(controlID: controlID, recordID: recordID(), perform: perform))
        #else
        self
        #endif
    }

    @ViewBuilder
    func stebeSuppressTracking(_ suppressed: Bool) -> some View {
        #if STEBE_EXPORT_HOST
        self
            .transformPreference(StebeSemanticAnchorKey.self) { entries in if suppressed { entries = [] } }
            .transformPreference(StebeTextBoundsKey.self) { entries in if suppressed { entries = [] } }
            .transformPreference(StebeControlBoundsKey.self) { entries in if suppressed { entries = [] } }
            .transformPreference(StebeComponentBoundsKey.self) { entries in if suppressed { entries = [] } }
            .transformPreference(Text.LayoutKey.self) { entries in if suppressed { entries = [] } }
        #else
        self
        #endif
    }
}

#if STEBE_EXPORT_HOST
@MainActor
@objc(StebeComponentBoundsBridge)
public final class StebeComponentBoundsBridge: NSObject {
    @objc public static func install() {
        StebeExporterJobRegistry.preferenceCollectorWrapper = { content, collector in
            var wrapped = content
            wrapped = AnyView(
                wrapped.backgroundPreferenceValue(StebeComponentBoundsKey.self) { entries in
                    GeometryReader { proxy in
                        let rootOrigin = proxy.frame(in: .global).origin
                        let resolved = entries.map { entry in
                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)
                            return ResolvedComponentInstanceBounds(
                                instanceId: entry.instanceID,
                                componentName: entry.componentName,
                                recordId: entry.recordID,
                                framePt: rect
                            )
                        }
                        let _ = collector.updateRootOrigin(rootOrigin)
                        let _ = collector.updateComponentBounds(resolved)
                        Color.clear
                    }
                }
            )
            wrapped = AnyView(
                wrapped.backgroundPreferenceValue(StebeTextBoundsKey.self) { entries in
                    GeometryReader { proxy in
                        let rootOrigin = proxy.frame(in: .global).origin
                        let resolved = entries.map { entry in
                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)
                            return ResolvedTextBounds(
                                text: entry.text,
                                copyKey: entry.copyKey,
                                role: entry.role,
                                componentInstanceId: entry.componentInstanceID,
                                framePt: rect
                            )
                        }
                        let _ = collector.updateRootOrigin(rootOrigin)
                        let _ = collector.updateTrackedTexts(resolved)
                        Color.clear
                    }
                }
            )
            wrapped = AnyView(
                wrapped.backgroundPreferenceValue(StebeControlBoundsKey.self) { entries in
                    GeometryReader { proxy in
                        let rootOrigin = proxy.frame(in: .global).origin
                        let resolved = entries.map { entry in
                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)
                            return ResolvedControlBounds(
                                controlId: entry.controlID,
                                recordId: entry.recordID,
                                accessibilityIdentifier: entry.accessibilityIdentifier,
                                isEnabled: entry.isEnabled,
                                componentInstanceId: entry.componentInstanceID,
                                framePt: rect
                            )
                        }
                        let _ = collector.updateRootOrigin(rootOrigin)
                        let _ = collector.updateTrackedControls(resolved)
                        Color.clear
                    }
                }
            )
            wrapped = AnyView(
                wrapped.backgroundPreferenceValue(StebeSemanticAnchorKey.self) { entries in
                    GeometryReader { proxy in
                        let rootOrigin = proxy.frame(in: .global).origin
                        let resolved = entries.map { entry in
                            let rect = proxy[entry.anchor].offsetBy(dx: rootOrigin.x, dy: rootOrigin.y)
                            return ResolvedSemanticAnchor(
                                semanticId: entry.semanticID,
                                framePt: rect
                            )
                        }
                        let _ = collector.updateRootOrigin(rootOrigin)
                        let _ = collector.updateSemanticAnchors(resolved)
                        Color.clear
                    }
                }
            )
            return wrapped
        }
        StebeExportModalHook.wrapSheet = { sheetContent in
            StebeExporterJobRegistry.wrapModalSheetContent(sheetContent)
        }
    }
}
#endif
