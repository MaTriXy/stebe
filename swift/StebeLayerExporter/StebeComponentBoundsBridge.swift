#if STEBE_EXPORT_HOST
import Foundation
import SwiftUI
import StebeLayerExporterCore

@MainActor
@objc(StebeComponentBoundsBridge)
final class StebeComponentBoundsBridge: NSObject {
    @objc static func install() {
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
            return wrapped
        }
        StebeExportModalHook.wrapSheet = { sheetContent in
            StebeExporterJobRegistry.wrapModalSheetContent(sheetContent)
        }
    }
}
#endif
