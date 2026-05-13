//  ExpandableSection.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Accordion-style section used for "More Details" on key forms.

import SwiftUI

struct ExpandableSection<Content: View>: View {
    let title: String
    @State private var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    init(_ title: String, initiallyExpanded: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.content = content
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(.top, 8)
        } label: {
            Text(title)
                .font(.headline)
        }
    }
}
