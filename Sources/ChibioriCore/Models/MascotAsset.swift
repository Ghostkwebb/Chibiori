import AppKit
import SwiftUI

public enum MascotAsset: String, CaseIterable, Sendable {
    case searchEmpty = "mascot_search_empty"
    case listEmpty = "mascot_list_empty"
    case caughtUp = "mascot_caught_up"
    case welcome = "mascot_welcome"
    case error = "mascot_error"
    case sidebar = "mascot_sidebar"

    /// Loads the mascot image from the compiled asset catalog (`Assets.car`) when available,
    /// falling back to the raw PNG inside `Assets.xcassets` for uncompiled SwiftPM CLI runs.
    public func loadNSImage() -> NSImage? {
        if let image = Bundle.module.image(forResource: NSImage.Name(rawValue)) {
            return image
        }
        if let url = Bundle.module.url(
            forResource: rawValue,
            withExtension: "png",
            subdirectory: "Assets.xcassets/\(rawValue).imageset"
        ), let image = NSImage(contentsOf: url) {
            return image
        }
        if let url = Bundle.module.url(forResource: rawValue, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }

    public var swiftUIImage: Image {
        if let nsImage = loadNSImage() {
            return Image(nsImage: nsImage)
        }
        return Image(rawValue, bundle: .module)
    }
}
