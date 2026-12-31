import AppKit

extension NSImage {
    /// Menu bar icon. Plain eye is a template (macOS tints it). The in-use
    /// variant can't be a template — that would strip the red — so it's drawn
    /// per appearance: eye in the menu bar's text color, `!` badge in red.
    static func menuBarEye(inUse: Bool) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let eye = NSImage(systemSymbolName: "eye", accessibilityDescription: "PrivacyLens")!
            .withSymbolConfiguration(config)!
        guard inUse else {
            eye.isTemplate = true
            return eye
        }

        let badge = NSImage(systemSymbolName: "exclamationmark.circle.fill",
                            accessibilityDescription: nil)!
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed])))!
        let size = NSSize(width: eye.size.width + 4, height: max(eye.size.height, 16))
        let image = NSImage(size: size, flipped: false) { _ in
            let eyeRect = NSRect(x: 0, y: (size.height - eye.size.height) / 2,
                                 width: eye.size.width, height: eye.size.height)
            // Tint the template symbol with the current appearance's label color.
            let tinted = NSImage(size: eye.size, flipped: false) { rect in
                eye.draw(in: rect)
                NSColor.labelColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: eyeRect)
            badge.draw(in: NSRect(x: size.width - badge.size.width, y: size.height - badge.size.height,
                                  width: badge.size.width, height: badge.size.height))
            return true
        }
        image.accessibilityDescription = "PrivacyLens: microphone or camera in use"
        return image
    }
}
