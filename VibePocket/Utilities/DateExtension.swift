//  DateExtension.swift
//  Vibe Pocket — Licensed under the MIT License.

import Foundation

extension Date {
    /// Short relative formatting for expiry: "in 3 days", "yesterday", "Mar 14".
    func relativeExpiryString(reference: Date = .now) -> String {
        let comps = Calendar.current.dateComponents([.day], from: reference, to: self)
        guard let days = comps.day else { return formatted(date: .abbreviated, time: .omitted) }

        if days >= -1 && days <= 7 {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            return formatter.localizedString(for: self, relativeTo: reference)
        }
        return formatted(date: .abbreviated, time: .omitted)
    }
}
