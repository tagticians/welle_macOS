import SwiftUI
import WelleRadio

struct StationsView: View {
    @Environment(RadioState.self) private var state
    @Environment(RadioCore.self)  private var core
    @State private var searchText: String = ""
    @FocusState private var searchFocused: Bool
    @AppStorage("welle.hideUnnamed") private var hideUnnamed: Bool = false

    var body: some View {
        // Different search-bar strategies per platform:
        // - iOS: `.searchable` is the native pattern; it integrates with the
        //   navigation bar and the nav title renders correctly above it.
        // - macOS: `.searchable` puts the field in the window toolbar, which
        //   visually spans both columns of the split view. Use an inline
        //   bar via `safeAreaInset` instead.
        #if os(iOS)
        iosBody
        #else
        macosBody
        #endif
    }

    private var listOrEmpty: some View {
        Group {
            if state.services.isEmpty {
                emptyState
            } else {
                stationList
            }
        }
    }

    private var iosBody: some View {
        listOrEmpty
            .navigationTitle("Stations")
            .searchable(text: $searchText, prompt: "Filter stations")
            .toolbar { filterToolbarItem }
    }

    private var macosBody: some View {
        listOrEmpty
            .navigationTitle("Stations")
            .safeAreaInset(edge: .top, spacing: 0) {
                searchBar
            }
            .toolbar { filterToolbarItem }
    }

    @ToolbarContentBuilder
    private var filterToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                hideUnnamed.toggle()
            } label: {
                Image(systemName: hideUnnamed
                      ? "line.3.horizontal.decrease.circle.fill"
                      : "line.3.horizontal.decrease.circle")
            }
            .help(hideUnnamed
                  ? "Show all stations (\(state.services.count) total)"
                  : "Hide stations without decoded names")
        }
    }

    // MARK: - Inline search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.callout)
            TextField("Filter stations", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.10))
        )
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
        // Make the whole bar opaque so list rows can't scroll through it.
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: - States

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No stations yet", systemImage: "antenna.radiowaves.left.and.right.slash")
        } description: {
            switch state.connection {
            case .disconnected:
                Text("Open **Settings** and connect to your DAB receiver to begin.")
            case .connecting:
                Text("Connecting to the receiver. Stations will appear once a scan completes.")
            case .connected:
                Text("Tap **Scan** to find DAB broadcasts in your area.")
            case .error(let msg):
                Text("Connection error: \(msg)")
            }
        }
    }

    // MARK: - Filtered lists

    private var filteredFavorites: [Service] { filter(state.favoriteServices) }
    private var filteredNonFavorites: [Service] { filter(state.nonFavoriteServices) }
    private var filteredAll: [Service] { filter(state.sortedAll) }

    private func filter(_ list: [Service]) -> [Service] {
        var result = list
        if hideUnnamed {
            result = result.filter { !$0.label.isEmpty }
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            result = result.filter { s in
                s.label.localizedCaseInsensitiveContains(q) ||
                s.channel.localizedCaseInsensitiveContains(q)
            }
        }
        return result
    }

    private var stationList: some View {
        let hasFavs = !filteredFavorites.isEmpty
        let hasOthers = !filteredNonFavorites.isEmpty
        // Show a Favorites section only when there are favorites; "Stations"
        // section is always rendered (even alone) so the user always sees a
        // count of what they're looking at.
        return List {
            if hasFavs {
                Section {
                    ForEach(filteredFavorites) { s in row(for: s) }
                } header: {
                    sectionHeader("Favorites", count: filteredFavorites.count)
                }
            }
            if hasOthers || !hasFavs {
                Section {
                    ForEach(filteredNonFavorites) { s in row(for: s) }
                } header: {
                    sectionHeader(hasFavs ? "All Stations" : "Stations",
                                  count: filteredNonFavorites.count)
                }
            }

            if !searchText.isEmpty && filteredAll.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .listStyle(.plain)
    }

    /// Quieter section header — small, secondary-color, no chunky padding.
    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text("(\(count))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background(Color.clear)
    }

    @ViewBuilder
    private func row(for s: Service) -> some View {
        ServiceRow(
            service: s,
            isFavorite: state.isFavorite(s.id),
            onToggleFavorite: { state.toggleFavorite(s.id) }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            core.playService(s.id)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                state.toggleFavorite(s.id)
            } label: {
                Label(state.isFavorite(s.id) ? "Unfavorite" : "Favorite",
                      systemImage: state.isFavorite(s.id) ? "star.slash" : "star")
            }
            .tint(.yellow)
        }
        .contextMenu {
            Button(state.isFavorite(s.id) ? "Remove from Favorites" : "Add to Favorites") {
                state.toggleFavorite(s.id)
            }
        }
    }
}
