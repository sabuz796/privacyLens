import SwiftUI

extension PermissionStatus {
    /// Symbol + color redundancy so status never relies on color alone
    /// (HIG Accessibility › Vision).
    var label: String {
        switch self {
        case .authorized: return "Granted"
        case .denied: return "Denied"
        case .limited: return "Limited"
        case .notRequested: return "Not Requested"
        case .unknown: return "Unknown"
        case .unavailable: return "Can't Read"
        }
    }

    var symbolName: String {
        switch self {
        case .authorized: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        case .limited: return "circle.lefthalf.filled"
        case .notRequested: return "minus.circle"
        case .unknown: return "questionmark.circle.fill"
        case .unavailable: return "eye.slash"
        }
    }

    var tint: Color {
        switch self {
        case .authorized: return .green
        case .denied: return .red
        case .limited: return .orange
        case .notRequested: return .gray
        case .unknown: return .orange
        case .unavailable: return .gray
        }
    }

    /// "Granted · 3 months ago" when a timestamp is known.
    func caption(timestamp: Date?) -> String {
        guard let timestamp else { return label }
        return "\(label) · \(Self.relativeFormatter.localizedString(for: timestamp, relativeTo: Date()))"
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = RelativeDateTimeFormatter()
}

extension SensorEvent {
    /// "Now", "Just now" or "5 min. ago".
    func timeText(now: Date = Date()) -> String {
        guard let end else { return "Now" }
        return now.timeIntervalSince(end) < 60
            ? "Just now"
            : end.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }
}

extension RiskLevel {
    var tint: Color {
        switch self {
        case .none: return .gray
        case .elevated: return .orange
        case .high: return .red
        }
    }
}
