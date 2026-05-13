//  IconColorPickerView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct IconColorPickerView: View {
    @Binding var symbol: String
    @Binding var colorHex: String

    private let columns = [GridItem(.adaptive(minimum: 44))]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").font(.headline)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ProjectPalette.symbols, id: \.self) { name in
                        Button {
                            symbol = name
                        } label: {
                            Image(systemName: name)
                                .font(.title3)
                                .frame(width: 36, height: 36)
                                .foregroundStyle(symbol == name ? Color.white : Color(hex: colorHex))
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(symbol == name ? Color(hex: colorHex) : Color.secondary.opacity(0.10))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Color").font(.headline)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ProjectPalette.presets, id: \.self) { hex in
                        Button {
                            colorHex = hex
                        } label: {
                            ZStack {
                                Circle().fill(Color(hex: hex))
                                if hex == colorHex {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.white)
                                        .font(.caption.weight(.bold))
                                }
                            }
                            .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
