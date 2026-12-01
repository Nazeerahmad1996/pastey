import SwiftUI
import AppKit

public enum DateFilter: String, CaseIterable, Identifiable, Hashable {
    case today
    case yesterday
    case thisWeek
    case lastWeek
    case last30Days

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .thisWeek: return "This week"
        case .lastWeek: return "Last week"
        case .last30Days: return "Last 30 days"
        }
    }

    public func matches(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let startOfToday = calendar.startOfDay(for: now)
        switch self {
        case .today:
            return date >= startOfToday
        case .yesterday:
            guard let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) else { return false }
            return date >= startOfYesterday && date < startOfToday
        case .thisWeek:
            guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: now) else { return false }
            return date >= weekInterval.start
        case .lastWeek:
            guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
                  let lastWeekStart = calendar.date(byAdding: .day, value: -7, to: thisWeek.start) else { return false }
            return date >= lastWeekStart && date < thisWeek.start
        case .last30Days:
            guard let cutoff = calendar.date(byAdding: .day, value: -30, to: now) else { return false }
            return date >= cutoff
        }
    }
}

struct SearchSuggestion: Identifiable, Hashable {
    enum Kind: Hashable {
        case type(ItemType)
        case app(name: String, bundleID: String?)
        case pinboard(id: String, name: String, colorHex: String)
        case date(DateFilter)
    }

    let id: String
    let label: String
    let kind: Kind
}

struct PowerFilterPopover: View {
    @Binding var selectedType: ItemType?
    @Binding var selectedApp: String?
    @Binding var selectedPinboardFilter: String?
    @Binding var selectedDate: DateFilter?

    let availableApps: [(name: String, bundleID: String?)]
    let pinboards: [Pinboard]
    let onClearAll: () -> Void

    @ViewState private var showAllApps = false

    private let columns = [
        GridItem(.flexible(minimum: 84), spacing: 6),
        GridItem(.flexible(minimum: 84), spacing: 6),
        GridItem(.flexible(minimum: 84), spacing: 6)
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("Type")
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(ItemType.allCases, id: \.self) { type in
                        filterChip(
                            title: type.displayName,
                            isSelected: selectedType == type,
                            leading: {
                                Image(systemName: symbol(for: type))
                                    .font(.system(size: 11))
                            },
                            action: {
                                selectedType = (selectedType == type) ? nil : type
                            }
                        )
                    }
                }

                if !availableApps.isEmpty {
                    sectionHeader("App")
                    let visibleApps = showAllApps ? availableApps : Array(availableApps.prefix(8))
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(visibleApps, id: \.name) { app in
                            filterChip(
                                title: app.name,
                                isSelected: selectedApp == app.name,
                                leading: {
                                    if let icon = VisualCache.shared.appIcon(forBundleID: app.bundleID) {
                                        Image(nsImage: icon).resizable().scaledToFit().frame(width: 13, height: 13)
                                    } else {
                                        Image(systemName: "app").font(.system(size: 11))
                                    }
                                },
                                action: {
                                    selectedApp = (selectedApp == app.name) ? nil : app.name
                                }
                            )
                        }
                        if availableApps.count > 8 && !showAllApps {
                            filterChip(
                                title: "More",
                                isSelected: false,
                                leading: {
                                    Image(systemName: "ellipsis.circle").font(.system(size: 11))
                                },
                                action: { showAllApps = true }
                            )
                        }
                    }
                }

                let customBoards = pinboards.filter { !$0.isSystem }
                if !customBoards.isEmpty {
                    sectionHeader("Pinboard")
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(customBoards) { board in
                            filterChip(
                                title: board.name,
                                isSelected: selectedPinboardFilter == board.id,
                                leading: {
                                    Circle().fill(board.color).frame(width: 8, height: 8)
                                },
                                action: {
                                    selectedPinboardFilter = (selectedPinboardFilter == board.id) ? nil : board.id
                                }
                            )
                        }
                    }
                }

                sectionHeader("Date")
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(DateFilter.allCases) { filter in
                        filterChip(
                            title: filter.displayName,
                            isSelected: selectedDate == filter,
                            leading: {
                                Image(systemName: "calendar").font(.system(size: 11))
                            },
                            action: {
                                selectedDate = (selectedDate == filter) ? nil : filter
                            }
                        )
                    }
                }

                if selectedType != nil || selectedApp != nil || selectedPinboardFilter != nil || selectedDate != nil {
                    Divider()
                    HStack {
                        Spacer()
                        Button("Clear Filters") { onClearAll() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 320, height: 340)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func filterChip<Leading: View>(
        title: String,
        isSelected: Bool,
        @ViewBuilder leading: () -> Leading,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                leading()
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
            )
        }
        .buttonStyle(.plain)
    }

    private func symbol(for type: ItemType) -> String {
        switch type {
        case .text: return "doc.plaintext"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }
}
