import SwiftUI

/// Quick filter: show only apps granted a specific sensitive permission.
struct FilterChipsView: View {
    @Binding var selected: PermissionService?

    var body: some View {
        // Wraps instead of scrolling sideways, so every filter stays visible.
        FlowLayout(spacing: 6) {
            chip("All", service: nil)
            ForEach(PermissionService.notable) { service in
                chip(service.displayName, service: service)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func chip(_ title: String, service: PermissionService?) -> some View {
        Button {
            withAnimation(.snappy) { selected = service }
        } label: {
            HStack(spacing: 4) {
                if let service {
                    Image(systemName: service.symbolName)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                selected == service
                    ? Color.accentColor.opacity(0.18)
                    : Color(nsColor: .quaternaryLabelColor).opacity(0.5),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected == service ? Color.accentColor : Color.secondary)
        .accessibilityLabel(selected == service ? "\(title) filter, on" : "\(title) filter, off")
    }
}

/// Left-aligned rows that wrap to the next line when the width runs out.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width += spacing + size.width
                rows[rows.count - 1].height = max(last.height, size.height)
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
