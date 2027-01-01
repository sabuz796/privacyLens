import Foundation

/// A filter above the app list.
enum AppFilter: Hashable {
    /// Apps with a warning (see AppEntry.riskLevel).
    case powerful
    case permission(PermissionService)

    static let all: [AppFilter] = [.powerful] + PermissionService.notable.map(AppFilter.permission)

    var title: String {
        switch self {
        case .powerful: return "Powerful Apps"
        case .permission(let service): return service.displayName
        }
    }

    var symbolName: String {
        switch self {
        case .powerful: return "exclamationmark.triangle"
        case .permission(let service): return service.symbolName
        }
    }

    func matches(_ entry: AppEntry) -> Bool {
        switch self {
        case .powerful: return entry.riskLevel != .none
        case .permission(let service): return entry.statuses[service]?.isGranted == true
        }
    }
}
