//  ColorExtension.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

extension Color {

    /// Initialize from a hex string like "#FF6B6B" or "FF6B6B" or "#FF6B6BAA".
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex

        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)

        let r, g, b, a: Double
        switch cleaned.count {
        case 6:
            r = Double((rgb & 0xFF0000) >> 16) / 255
            g = Double((rgb & 0x00FF00) >> 8)  / 255
            b = Double( rgb & 0x0000FF       ) / 255
            a = 1
        case 8:
            r = Double((rgb & 0xFF000000) >> 24) / 255
            g = Double((rgb & 0x00FF0000) >> 16) / 255
            b = Double((rgb & 0x0000FF00) >> 8 ) / 255
            a = Double( rgb & 0x000000FF       ) / 255
        default:
            r = 0; g = 0; b = 0; a = 1
        }

        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// Default palette that pairs well with SF Symbols (PRD §8.1).
enum ProjectPalette {
    static let presets: [String] = [
        "#FF6B6B", // coral
        "#FFA94D", // orange
        "#FFD43B", // yellow
        "#51CF66", // green
        "#22B8CF", // cyan
        "#339AF0", // blue
        "#845EF7", // violet
        "#F06595", // pink
        "#868E96", // gray
        "#212529", // ink
    ]

    static let symbols: [String] = [
        "folder.fill",
        "globe",
        "server.rack",
        "key.fill",
        "lock.fill",
        "bolt.fill",
        "star.fill",
        "leaf.fill",
        "flame.fill",
        "cpu",
        "creditcard.fill",
        "cart.fill",
        "person.crop.circle.fill",
        "cloud.fill",
        "hammer.fill",
    ]
}
