import SwiftUI

struct SearchView: View {
    @Binding var initialQuery: String
    let onSelectCollection: (MusicCollectionItem) -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager

    @State private var query = ""
    @State private var selectedFilter: SearchFilter = .songs
    @State private var results = SearchResults(tracks: [], collections: [])
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var recentQueries: [String] = []
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 14) {
            // Header & Liquid Glass Search Input
            VStack(alignment: .leading, spacing: 12) {
                Text("Search")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AuralysTheme.textSecondary)

                    TextField("Songs, artists, albums, playlists...", text: $query)
                        .focused($isSearchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(.white)
                        .tint(AuralysTheme.accentCyan)
                        .onSubmit {
                            triggerSearch(immediate: true)
                        }

                    if !query.isEmpty {
                        Button {
                            query = ""
                            results = SearchResults(tracks: [], collections: [])
                            errorMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.body)
                                .foregroundStyle(AuralysTheme.textTertiary)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .liquidGlass(.capsule, interactive: true)

                // Filter Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(SearchFilter.allCases) { filter in
                            let isSelected = selectedFilter == filter
                            Button {
                                Haptics.selection()
                                selectedFilter = filter
                                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                                    triggerSearch(immediate: true)
                                }
                            } label: {
                                Text(filter.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? .black : .white)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 8)
                                    .background {
                                        if isSelected {
                                            Capsule().fill(AuralysTheme.accentCyan)
                                        }
                                    }
                                    .liquidGlass(.capsule, interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            // Results / Recent Queries
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if isSearching {
                        ProgressView()
                            .tint(AuralysTheme.accentCyan)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.accentRose)
                            .padding(.horizontal, 20)
                    } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        recentSearchSection
                    } else if results.tracks.isEmpty && results.collections.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 32))
                                .foregroundStyle(AuralysTheme.textTertiary)
                            Text("No matches for \"\(query)\"")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text("Try another track name, artist, or filter.")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 52)
                    } else {
                        if !results.tracks.isEmpty {
                            VStack(spacing: 4) {
                                ForEach(results.tracks) { track in
                                    TrackRowView(track: track) {
                                        isSearchFocused = false
                                        player.play(track: track, inQueue: results.tracks)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .liquidGlass(.rounded(22))
                            .padding(.horizontal, 20)
                        }

                        if !results.collections.isEmpty {
                            VStack(spacing: 10) {
                                ForEach(results.collections) { col in
                                    Button {
                                        isSearchFocused = false
                                        Haptics.light()
                                        onSelectCollection(col)
                                    } label: {
                                        HStack(spacing: 12) {
                                            CachedArtworkView(
                                                url: col.thumbnailURL,
                                                cornerRadius: col.kind == .artist ? 28 : 12,
                                                fallbackIcon: "music.note.list"
                                            )
                                            .frame(width: 56, height: 56)

                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(col.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(col.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(AuralysTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(AuralysTheme.textTertiary)
                                        }
                                        .padding(10)
                                        .liquidGlass(.rounded(18), interactive: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                }
                .padding(
                    .bottom,
                    player.currentTrack == nil
                        ? AuralysTheme.bottomContentInsetTabOnly
                        : AuralysTheme.bottomContentInsetWithMiniPlayer
                )
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            loadRecentQueries()
            if !initialQuery.isEmpty {
                query = initialQuery
                initialQuery = ""
                triggerSearch(immediate: true)
            }
        }
        .onChange(of: initialQuery) { _, newValue in
            guard !newValue.isEmpty else { return }
            query = newValue
            initialQuery = ""
            triggerSearch(immediate: true)
        }
        .onChange(of: query) { _, _ in
            triggerSearch(immediate: false)
        }
    }

    @ViewBuilder
    private var recentSearchSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !recentQueries.isEmpty {
                HStack {
                    Text("Recent Searches")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Clear") {
                        recentQueries = []
                        UserDefaults.standard.removeObject(forKey: "auralys_recent_searches")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AuralysTheme.accentCyan)
                }
                .padding(.horizontal, 20)

                VStack(spacing: 4) {
                    ForEach(recentQueries, id: \.self) { term in
                        Button {
                            query = term
                            triggerSearch(immediate: true)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(AuralysTheme.textTertiary)
                                Text(term)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textTertiary)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .liquidGlass(.rounded(20))
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(AuralysTheme.accentCyan.opacity(0.8))
                    Text("Search YouTube Music")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Temukan jutaan lagu, album, artis, dan playlist bebas iklan.")
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
            }
        }
    }

    private func triggerSearch(immediate: Bool) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isSearching = false
            results = SearchResults(tracks: [], collections: [])
            return
        }

        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 380_000_000)
                if Task.isCancelled { return }
            }

            isSearching = true
            errorMessage = nil
            defer { isSearching = false }

            do {
                let fetched = try await YTMusicClient.shared.search(
                    query: trimmed,
                    filter: selectedFilter,
                    session: authManager.session
                )
                if !Task.isCancelled {
                    results = fetched
                    saveRecentQuery(trimmed)
                }
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func saveRecentQuery(_ term: String) {
        recentQueries.removeAll { $0.caseInsensitiveCompare(term) == .orderedSame }
        recentQueries.insert(term, at: 0)
        if recentQueries.count > 10 {
            recentQueries = Array(recentQueries.prefix(10))
        }
        UserDefaults.standard.set(recentQueries, forKey: "auralys_recent_searches")
    }

    private func loadRecentQueries() {
        recentQueries = UserDefaults.standard.stringArray(forKey: "auralys_recent_searches") ?? []
    }
}
