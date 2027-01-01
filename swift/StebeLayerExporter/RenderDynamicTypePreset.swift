import SwiftUI
import UIKit

// The native host and the unmounted journey collectors must see the
// same Dynamic Type size, including while resolving conditional controls.
public enum RenderDynamicTypePreset: String, Codable, Sendable, CaseIterable {
    case `default` = "default"
    case accessibilityLarge = "accessibility_large"
    case accessibilityXxl = "accessibility_xxl"

    public static let requested: Self = {
        let key = ProcessInfo.processInfo.environment["STEBE_STORYBOARD_TEXT_SIZE"] ?? ProcessInfo.processInfo.environment["STEBE_DYNAMIC_TYPE"] ?? Self.default.rawValue
        guard let size = Self(rawValue: key) else {
            FileHandle.standardError.write(Data("Unknown storyboard text size.\n".utf8))
            exit(1)
        }
        return size
    }()

    public var uiContentSizeCategory: UIContentSizeCategory {
        switch self {
        case .default: return .large
        case .accessibilityLarge: return .accessibilityMedium
        case .accessibilityXxl: return .accessibilityExtraExtraLarge
        }
    }

    public var swiftUiDynamicTypeSize: DynamicTypeSize {
        switch self {
        case .default: return .large
        case .accessibilityLarge: return .accessibility1
        case .accessibilityXxl: return .accessibility4
        }
    }
}
