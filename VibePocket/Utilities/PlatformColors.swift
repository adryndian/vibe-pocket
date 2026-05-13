//  PlatformColors.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  SwiftUI `Color` doesn't expose platform-specific system colors directly,
//  so we wrap them here.

import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension Color {
    static var vpWindowBackground: Color {
        #if os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color(uiColor: .systemBackground)
        #endif
    }

    static var vpSecondaryBackground: Color {
        #if os(macOS)
        return Color(nsColor: .underPageBackgroundColor)
        #else
        return Color(uiColor: .secondarySystemBackground)
        #endif
    }
}
