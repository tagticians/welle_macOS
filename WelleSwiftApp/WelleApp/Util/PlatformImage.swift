import SwiftUI

#if os(macOS)
import AppKit
public typealias PlatformImage = NSImage
extension Image {
    init(platformImage: PlatformImage) {
        self.init(nsImage: platformImage)
    }
}
extension NSImage {
    static func from(_ data: Data) -> NSImage? { NSImage(data: data) }
}
#else
import UIKit
public typealias PlatformImage = UIImage
extension Image {
    init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}
extension UIImage {
    static func from(_ data: Data) -> UIImage? { UIImage(data: data) }
}
#endif

// Deterministic per-channel tint. Same channel → same hue, used both for
// the ServiceRow color tag and the NowPlaying artwork backdrop so the
// visual identity carries through.
extension Color {
    static func channelTint(_ channel: String) -> Color {
        let hash = channel.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        let hue = Double(hash * 47 % 360) / 360.0
        return Color(hue: hue, saturation: 0.55, brightness: 0.75)
    }
}
