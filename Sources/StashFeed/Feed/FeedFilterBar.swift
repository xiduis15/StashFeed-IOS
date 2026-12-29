import SwiftUI

enum LibraryPickerKind: Identifiable, Equatable {
    case tag
    case performer
    case studio

    var id: Int {
        switch self {
        case .tag: return 0
        case .performer: return 1
        case .studio: return 2
        }
    }

    var title: String {
        switch self {
        case .tag: return "Filtrer par tag"
        case .performer: return "Filtrer par performer"
        case .studio: return "Filtrer par studio"
        }
    }
}

/// Persistent filter/sort bar pinned above the video wall (see VideoGridScreen and
/// FeedRootScreen) - stays outside the wall's ScrollView so it never scrolls away, including
/// while a filter/sort change is reloading the grid.
struct FeedFilterBar: View {
    let filter: SceneFeedFilter
    let sortOption: SceneSortOption
    let onFilterChange: (SceneFeedFilter) -> Void
    let onTitleChange: (String) -> Void
    let onSortChange: (SceneSortOption) -> Void
    let searchTags: (String) async -> [LibraryOption]
    let searchPerformers: (String) async -> [LibraryOption]
    let searchStudios: (String) async -> [LibraryOption]

    @State private var titleText = ""
    @State private var lastSentTitle = ""
    @State private var pickerKind: LibraryPickerKind?

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.white.opacity(0.6))
                TextField("Rechercher...", text: $titleText)
                    .foregroundColor(.white)
                    .autocorrectionDisabled()
                if !titleText.isEmpty {
                    Button {
                        titleText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.12))
            .cornerRadius(10)
            // Leaves room for the "..." menu FeedRootScreen draws over the top-right corner.
            .padding(.trailing, 36)

            HStack(spacing: 8) {
                // Outside the scrolling row, to stay within reach.
                if filter != filter.onlyTitle {
                    Button {
                        onFilterChange(filter.onlyTitle)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { chips }
                }

                Menu {
                    ForEach(SceneSortOption.allCases, id: \.self) { option in
                        Button {
                            onSortChange(option)
                        } label: {
                            if option == sortOption {
                                Label(option.label, systemImage: "checkmark")
                            } else {
                                Text(option.label)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle.fill")
                        .font(.title2)
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black)
        .task(id: titleText) {
            do {
                try await Task.sleep(nanoseconds: 400_000_000)
            } catch {
                return
            }
            guard titleText != lastSentTitle else { return }
            lastSentTitle = titleText
            onTitleChange(titleText)
        }
        // The search was replaced from elsewhere (tapping a performer's name), not by typing here.
        .onChange(of: filter.titleQuery) { _, query in
            guard query != lastSentTitle else { return }
            lastSentTitle = query
            titleText = query
        }
        .sheet(item: $pickerKind) { kind in
            TagPerformerPickerSheet(kind: kind, search: search(for: kind)) { option in
                switch kind {
                case .tag:
                    if !filter.tags.contains(option) { change { $0.tags.append(option) } }
                case .performer: change { $0.performer = option }
                case .studio: change { $0.studio = option }
                }
                pickerKind = nil
            }
        }
    }

    @ViewBuilder
    private var chips: some View {
        if let performer = filter.performer {
            FilterChip(title: performer.name, isActive: true, onClear: { change { $0.performer = nil } }) {
                pickerKind = .performer
            }
        }
        toggleChip("À revoir", \.toReviewOnly)
        toggleChip("Jamais vues", \.unwatchedOnly)
        toggleChip("Favorites", \.favoritesOnly)
        toggleChip("Sans VR", \.withoutVr)
        durationChip
        ForEach(filter.tags) { tag in
            FilterChip(title: tag.name, isActive: true, onClear: { change { $0.tags.removeAll { $0 == tag } } }) {
                pickerKind = .tag
            }
        }
        FilterChip(title: filter.tags.isEmpty ? "Tag" : "+ Tag", isActive: false, onClear: nil) { pickerKind = .tag }
        if filter.performer == nil {
            FilterChip(title: "Performer", isActive: false, onClear: nil) { pickerKind = .performer }
        }
        FilterChip(
            title: filter.studio?.name ?? "Studio",
            isActive: filter.studio != nil,
            onClear: filter.studio != nil ? { change { $0.studio = nil } } : nil,
            onTap: { pickerKind = .studio }
        )
    }

    private var durationChip: some View {
        Menu {
            ForEach(DurationRange.allCases, id: \.self) { range in
                Button(range.label) { change { $0.duration = range } }
            }
            if filter.duration != nil {
                Button("Toutes les durées") { change { $0.duration = nil } }
            }
        } label: {
            Text(filter.duration?.label ?? "Durée")
                .font(.caption)
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(filter.duration != nil ? 0.3 : 0.12))
                .cornerRadius(14)
        }
    }

    private func toggleChip(_ title: String, _ field: WritableKeyPath<SceneFeedFilter, Bool>) -> some View {
        FilterChip(title: title, isActive: filter[keyPath: field], onClear: nil) {
            change { $0[keyPath: field].toggle() }
        }
    }

    private func search(for kind: LibraryPickerKind) -> (String) async -> [LibraryOption] {
        switch kind {
        case .tag: return searchTags
        case .performer: return searchPerformers
        case .studio: return searchStudios
        }
    }

    private func change(_ mutate: (inout SceneFeedFilter) -> Void) {
        var updated = filter
        mutate(&updated)
        onFilterChange(updated)
    }
}

private struct FilterChip: View {
    let title: String
    let isActive: Bool
    let onClear: (() -> Void)?
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onTap) {
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundColor(.white)
            }
            if let onClear {
                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isActive ? Color.white.opacity(0.3) : Color.white.opacity(0.12))
        .cornerRadius(14)
    }
}
