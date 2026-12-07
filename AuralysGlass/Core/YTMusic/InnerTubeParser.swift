import Foundation

/// Pure, defensive JSON parser for YouTube Music InnerTube responses.
enum InnerTubeParser {
    // MARK: - Helpers

    static func joinedRunsText(_ obj: Any?) -> String {
        guard let dict = obj as? [String: Any] else { return "" }
        if let simple = dict["simpleText"] as? String {
            return simple
        }
        guard let runs = dict["runs"] as? [[String: Any]] else { return "" }
        return runs.compactMap { $0["text"] as? String }.joined()
    }

    static func bestThumbnailURL(from obj: Any?) -> URL? {
        guard let dict = obj as? [String: Any] else { return nil }
        let thumbnails: [[String: Any]]?
        if let list = dict["thumbnails"] as? [[String: Any]] {
            thumbnails = list
        } else if let nested = dict["musicThumbnailRenderer"] as? [String: Any],
                  let thumb = nested["thumbnail"] as? [String: Any],
                  let list = thumb["thumbnails"] as? [[String: Any]] {
            thumbnails = list
        } else if let thumb = dict["thumbnail"] as? [String: Any],
                  let list = thumb["thumbnails"] as? [[String: Any]] {
            thumbnails = list
        } else {
            thumbnails = nil
        }

        guard let best = thumbnails?.last, let rawURL = best["url"] as? String else {
            return nil
        }
        if rawURL.hasPrefix("//") {
            return URL(string: "https:\(rawURL)")
        }
        return URL(string: rawURL)
    }

    static func parseDurationSeconds(_ raw: String) -> Double {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(separator: ":").compactMap { Double($0) }
        switch parts.count {
        case 2:
            return parts[0] * 60 + parts[1]
        case 3:
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default:
            return 0
        }
    }

    /// Parses Indonesian & English YouTube Music play/view strings safely using bounded metric matching:
    /// e.g. "267 jt pemutaran", "1,4 M pemutaran", "850 rb pemutaran", "15.400 pemutaran",
    /// "1.2B plays", "45M views", "850,000 views", "1,234,567 plays".
    /// Never false-positives on artist names like "Coldplay • 2002" or "Playboi Carti 2".
    static func parsePlayCountEstimate(_ raw: String) -> Int64? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }

        let pattern = #"(?:^|[\s•·,|])([0-9]+(?:[.,][0-9]+)*)\s*(miliar|milyar|jt|juta|rb|ribu|b|m|k)?\s*(pemutaran|ditonton|plays|play|views|view)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let nsRange = NSRange(lower.startIndex..., in: lower)
        guard let match = regex.firstMatch(in: lower, range: nsRange),
              let numRange = Range(match.range(at: 1), in: lower),
              let metricRange = Range(match.range(at: 3), in: lower) else {
            return nil
        }

        let rawNum = String(lower[numRange])
        let metricWord = String(lower[metricRange])

        var unit = ""
        if match.numberOfRanges > 2, let unitRange = Range(match.range(at: 2), in: lower) {
            unit = String(lower[unitRange]).lowercased()
        }

        let normalizedNum: String
        if unit.isEmpty {
            // Plain counts like "850,000 views", "15.400 pemutaran", or "1,234,567 plays" use separators for thousands grouping
            normalizedNum = rawNum
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: ".", with: "")
        } else {
            normalizedNum = rawNum.replacingOccurrences(of: ",", with: ".")
        }
        guard let baseNumber = Double(normalizedNum), baseNumber > 0 else { return nil }

        let multiplier: Double
        switch unit {
        case "miliar", "milyar", "b":
            multiplier = 1_000_000_000
        case "jt", "juta":
            multiplier = 1_000_000
        case "m":
            // In Indonesian "M" means Miliar (1B); in English "M" means Million (1M)
            multiplier = (metricWord == "pemutaran" || metricWord == "ditonton") ? 1_000_000_000 : 1_000_000
        case "rb", "ribu", "k":
            multiplier = 1_000
        default:
            multiplier = 1
        }

        return Int64((baseNumber * multiplier).rounded())
    }

    static func isPlayCountToken(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasSuffix("plays")
            || lower.hasSuffix("views")
            || lower.contains("pemutaran")
            || lower.contains("ditonton")
    }

    private static func isExplicitItem(_ dict: [String: Any]) -> Bool {
        guard let badges = dict["badges"] as? [[String: Any]] else { return false }
        for badge in badges {
            if let renderer = badge["musicInlineBadgeRenderer"] as? [String: Any],
               let icon = renderer["icon"] as? [String: Any],
               let iconType = icon["iconType"] as? String,
               iconType == "MUSIC_EXPLICIT_BADGE" {
                return true
            }
        }
        return false
    }

    // MARK: - Responsive List Item (Track or Collection)

    static func parseTrack(fromResponsiveItem item: [String: Any], fallbackArtwork: URL? = nil) -> Track? {
        let playlistItemData = item["playlistItemData"] as? [String: Any]
        var videoId = playlistItemData?["videoId"] as? String

        if videoId == nil,
           let overlay = item["overlay"] as? [String: Any],
           let thumbOverlay = overlay["musicItemThumbnailOverlayRenderer"] as? [String: Any],
           let content = thumbOverlay["content"] as? [String: Any],
           let playBtn = content["musicPlayButtonRenderer"] as? [String: Any],
           let nav = playBtn["playNavigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any] {
            videoId = watch["videoId"] as? String
        }

        guard let resolvedVideoId = videoId, !resolvedVideoId.isEmpty else {
            return nil
        }

        let flexColumns = item["flexColumns"] as? [[String: Any]] ?? []
        var title = ""
        var artistParts: [String] = []
        var album: String?
        var duration: Double = 0
        var playCountEstimate: Int64?

        if let first = flexColumns.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] {
            title = joinedRunsText(first["text"])
        }

        for colIdx in 1..<flexColumns.count {
            guard let col = flexColumns[colIdx]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
                  let textDict = col["text"] as? [String: Any],
                  let runs = textDict["runs"] as? [[String: Any]] else {
                continue
            }
            for run in runs {
                guard let text = run["text"] as? String else { continue }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed == "•" || trimmed == "·" || trimmed == "," || trimmed == "&" {
                    continue
                }
                if trimmed == "Song" || trimmed == "Video" || trimmed == "Single" || trimmed == "EP" || trimmed == "Lagu" {
                    continue
                }
                if let parsedPlays = parsePlayCountEstimate(trimmed) {
                    playCountEstimate = max(playCountEstimate ?? 0, parsedPlays)
                    continue
                }
                if isPlayCountToken(trimmed) {
                    continue
                }
                let parsedDur = parseDurationSeconds(trimmed)
                if parsedDur > 0 && trimmed.contains(":") {
                    duration = parsedDur
                    continue
                }
                if let nav = run["navigationEndpoint"] as? [String: Any],
                   let browse = nav["browseEndpoint"] as? [String: Any],
                   let pageType = ((browse["browseEndpointContextSupportedConfigs"] as? [String: Any])?["browseEndpointContextMusicConfig"] as? [String: Any])?["pageType"] as? String {
                    if pageType == "MUSIC_PAGE_TYPE_ALBUM" {
                        album = trimmed
                        continue
                    }
                }
                if colIdx == 1 {
                    artistParts.append(trimmed)
                }
            }
        }

        if duration == 0,
           let fixedColumns = item["fixedColumns"] as? [[String: Any]],
           let firstFixed = fixedColumns.first?["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any] {
            duration = parseDurationSeconds(joinedRunsText(firstFixed["text"]))
        }

        guard !title.isEmpty else { return nil }
        let artist = artistParts.isEmpty ? "YouTube Music" : artistParts.prefix(2).joined(separator: ", ")
        let artwork = bestThumbnailURL(from: item["thumbnail"]) ?? fallbackArtwork

        return Track(
            id: resolvedVideoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: duration,
            thumbnailURL: artwork,
            isExplicit: isExplicitItem(item),
            playCountEstimate: playCountEstimate
        )
    }

    static func parseCollection(fromResponsiveItem item: [String: Any]) -> MusicCollectionItem? {
        guard let nav = item["navigationEndpoint"] as? [String: Any],
              let browse = nav["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              !browseId.isEmpty else {
            return nil
        }

        let flexColumns = item["flexColumns"] as? [[String: Any]] ?? []
        var title = ""
        var subtitle = ""

        if let first = flexColumns.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] {
            title = joinedRunsText(first["text"])
        }
        if flexColumns.count > 1,
           let second = flexColumns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] {
            subtitle = joinedRunsText(second["text"])
        }

        guard !title.isEmpty else { return nil }
        let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)

        return MusicCollectionItem(
            id: browseId,
            title: title,
            subtitle: subtitle,
            thumbnailURL: bestThumbnailURL(from: item["thumbnail"]),
            kind: kind,
            browseId: browseId
        )
    }

    // MARK: - Two-Row Card Item (Track or Collection)

    static func parseTwoRowItem(_ item: [String: Any]) -> (track: Track?, collection: MusicCollectionItem?) {
        let title = joinedRunsText(item["title"])
        let subtitle = joinedRunsText(item["subtitle"])
        let artwork = bestThumbnailURL(from: item["thumbnailRenderer"])

        guard !title.isEmpty else { return (nil, nil) }

        if let nav = item["navigationEndpoint"] as? [String: Any] {
            if let watch = nav["watchEndpoint"] as? [String: Any],
               let videoId = watch["videoId"] as? String, !videoId.isEmpty {
                var artistSegments: [String] = []
                var playCountEstimate: Int64?
                let rawSegments = subtitle.components(separatedBy: "•")
                for seg in rawSegments {
                    let trimmed = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || trimmed == "Song" || trimmed == "Video" || trimmed == "Lagu" || trimmed == "Single" || trimmed == "EP" {
                        continue
                    }
                    if let parsedPlays = parsePlayCountEstimate(trimmed) {
                        playCountEstimate = max(playCountEstimate ?? 0, parsedPlays)
                        continue
                    }
                    if isPlayCountToken(trimmed) {
                        continue
                    }
                    artistSegments.append(trimmed)
                }
                let cleanedArtist = artistSegments.joined(separator: ", ")
                let track = Track(
                    id: videoId,
                    title: title,
                    artist: cleanedArtist.isEmpty ? "YouTube Music" : cleanedArtist,
                    thumbnailURL: artwork,
                    playlistId: watch["playlistId"] as? String,
                    playCountEstimate: playCountEstimate
                )
                return (track, nil)
            }

            if let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String, !browseId.isEmpty {
                let kind = inferCollectionKind(browseId: browseId, subtitle: subtitle)
                let col = MusicCollectionItem(
                    id: browseId,
                    title: title,
                    subtitle: subtitle,
                    thumbnailURL: artwork,
                    kind: kind,
                    browseId: browseId
                )
                return (nil, col)
            }
        }

        return (nil, nil)
    }

    private static func inferCollectionKind(browseId: String, subtitle: String) -> CollectionKind {
        if browseId == "VLLM" || browseId == "FEmusic_liked_videos" {
            return .likedSongs
        }
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") || subtitle.lowercased().contains("album") {
            return .album
        }
        if browseId.hasPrefix("UC") || subtitle.lowercased().contains("artist") {
            return .artist
        }
        return .playlist
    }

    // MARK: - Home & Explore Shelves

    static func parseBrowseShelves(from json: [String: Any]) -> [HomeShelf] {
        guard let contents = json["contents"] as? [String: Any],
              let single = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
              let tabs = single["tabs"] as? [[String: Any]],
              let firstTab = tabs.first?["tabRenderer"] as? [String: Any],
              let tabContent = firstTab["content"] as? [String: Any],
              let sectionList = tabContent["sectionListRenderer"] as? [String: Any],
              let sections = sectionList["contents"] as? [[String: Any]] else {
            return []
        }

        var shelves: [HomeShelf] = []

        for (index, section) in sections.enumerated() {
            if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any] {
                let header = (carousel["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
                let title = joinedRunsText(header?["title"])
                let strapline = joinedRunsText(header?["strapline"])
                let items = carousel["contents"] as? [[String: Any]] ?? []

                var tracks: [Track] = []
                var collections: [MusicCollectionItem] = []

                for entry in items {
                    if let responsive = entry["musicResponsiveListItemRenderer"] as? [String: Any],
                       let track = parseTrack(fromResponsiveItem: responsive) {
                        tracks.append(track)
                    } else if let twoRow = entry["musicTwoRowItemRenderer"] as? [String: Any] {
                        let parsed = parseTwoRowItem(twoRow)
                        if let t = parsed.track { tracks.append(t) }
                        if let c = parsed.collection { collections.append(c) }
                    }
                }

                let resolvedTitle = title.isEmpty ? "Curated Mix \(index + 1)" : title
                let layout: ShelfLayout = (!tracks.isEmpty && collections.isEmpty) ? .quickPicksTracks : .horizontalCards
                let shelf = HomeShelf(
                    id: "\(resolvedTitle)_\(index)",
                    title: resolvedTitle,
                    subtitle: strapline.isEmpty ? nil : strapline,
                    layout: layout,
                    tracks: tracks,
                    collections: collections
                )
                if !shelf.isEmpty {
                    shelves.append(shelf)
                }
            } else if let musicShelf = section["musicShelfRenderer"] as? [String: Any] {
                let title = joinedRunsText(musicShelf["title"])
                let items = musicShelf["contents"] as? [[String: Any]] ?? []
                let tracks = items.compactMap { entry -> Track? in
                    guard let responsive = entry["musicResponsiveListItemRenderer"] as? [String: Any] else { return nil }
                    return parseTrack(fromResponsiveItem: responsive)
                }
                if !tracks.isEmpty {
                    shelves.append(HomeShelf(
                        id: "shelf_\(index)",
                        title: title.isEmpty ? "Recommended Tracks" : title,
                        subtitle: nil,
                        layout: .quickPicksTracks,
                        tracks: tracks,
                        collections: []
                    ))
                }
            }
        }

        return shelves
    }

    // MARK: - Search Results

    static func parseSearchResults(from json: [String: Any]) -> SearchResults {
        guard let contents = json["contents"] as? [String: Any],
              let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
              let tabs = tabbed["tabs"] as? [[String: Any]] else {
            return SearchResults(tracks: [], collections: [])
        }

        var tracks: [Track] = []
        var collections: [MusicCollectionItem] = []

        for tab in tabs {
            guard let tabRenderer = tab["tabRenderer"] as? [String: Any],
                  let content = tabRenderer["content"] as? [String: Any],
                  let sectionList = content["sectionListRenderer"] as? [String: Any],
                  let sections = sectionList["contents"] as? [[String: Any]] else {
                continue
            }

            for section in sections {
                if let cardShelf = section["musicCardShelfRenderer"] as? [String: Any] {
                    if let titleObj = cardShelf["title"],
                       let onTap = cardShelf["onTap"] as? [String: Any],
                       let watch = onTap["watchEndpoint"] as? [String: Any],
                       let vid = watch["videoId"] as? String {
                        let topTrack = Track(
                            id: vid,
                            title: joinedRunsText(titleObj),
                            artist: joinedRunsText(cardShelf["subtitle"]),
                            thumbnailURL: bestThumbnailURL(from: cardShelf["thumbnail"])
                        )
                        tracks.append(topTrack)
                    }
                }

                guard let shelf = section["musicShelfRenderer"] as? [String: Any],
                      let items = shelf["contents"] as? [[String: Any]] else {
                    continue
                }

                for entry in items {
                    guard let responsive = entry["musicResponsiveListItemRenderer"] as? [String: Any] else {
                        continue
                    }
                    if let track = parseTrack(fromResponsiveItem: responsive) {
                        tracks.append(track)
                    } else if let col = parseCollection(fromResponsiveItem: responsive) {
                        collections.append(col)
                    }
                }
            }
        }

        return SearchResults(tracks: tracks, collections: collections)
    }

    // MARK: - Library Grid / Playlists

    static func parseLibraryCollections(from json: [String: Any]) -> [MusicCollectionItem] {
        var collections: [MusicCollectionItem] = []
        collectGridAndListItems(in: json, into: &collections)

        var seen = Set<String>()
        return collections.filter { item in
            guard !seen.contains(item.browseId) else { return false }
            seen.insert(item.browseId)
            return true
        }
    }

    private static func collectGridAndListItems(in node: Any, into result: inout [MusicCollectionItem]) {
        if let dict = node as? [String: Any] {
            if let twoRow = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                if let col = parseTwoRowItem(twoRow).collection {
                    result.append(col)
                }
            }
            if let responsive = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                if let col = parseCollection(fromResponsiveItem: responsive) {
                    result.append(col)
                }
            }
            for (_, value) in dict {
                collectGridAndListItems(in: value, into: &result)
            }
        } else if let arr = node as? [Any] {
            for element in arr {
                collectGridAndListItems(in: element, into: &result)
            }
        }
    }

    // MARK: - Collection Detail (Playlist / Album / Liked Songs)

    static func parseCollectionDetail(from json: [String: Any], baseItem: MusicCollectionItem) -> CollectionDetail {
        var tracks: [Track] = []
        var descriptionText: String?
        var headerArtwork = baseItem.thumbnailURL

        extractTracksRecursively(
            in: json,
            fallbackArtwork: headerArtwork,
            tracks: &tracks,
            description: &descriptionText,
            artwork: &headerArtwork
        )

        var seen = Set<String>()
        let uniqueTracks = tracks.filter { track in
            guard !seen.contains(track.id) else { return false }
            seen.insert(track.id)
            return true
        }

        let updatedItem = MusicCollectionItem(
            id: baseItem.id,
            title: baseItem.title,
            subtitle: baseItem.subtitle,
            thumbnailURL: headerArtwork ?? baseItem.thumbnailURL,
            kind: baseItem.kind,
            browseId: baseItem.browseId
        )

        return CollectionDetail(
            item: updatedItem,
            description: descriptionText,
            year: nil,
            tracks: uniqueTracks
        )
    }

    private static func extractTracksRecursively(
        in node: Any,
        fallbackArtwork: URL?,
        tracks: inout [Track],
        description: inout String?,
        artwork: inout URL?
    ) {
        if let dict = node as? [String: Any] {
            if let header = dict["musicResponsiveHeaderRenderer"] as? [String: Any] {
                if artwork == nil {
                    artwork = bestThumbnailURL(from: header["thumbnail"])
                }
                if description == nil,
                   let descWrap = header["description"] as? [String: Any],
                   let descShelf = descWrap["musicDescriptionShelfRenderer"] as? [String: Any] {
                    let parsed = joinedRunsText(descShelf["description"])
                    if !parsed.isEmpty { description = parsed }
                }
            }
            if let detailHeader = dict["musicDetailHeaderRenderer"] as? [String: Any] {
                if artwork == nil {
                    artwork = bestThumbnailURL(from: detailHeader["thumbnail"])
                }
                if description == nil {
                    let parsed = joinedRunsText(detailHeader["description"])
                    if !parsed.isEmpty { description = parsed }
                }
            }
            if let responsive = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let track = parseTrack(fromResponsiveItem: responsive, fallbackArtwork: artwork ?? fallbackArtwork) {
                tracks.append(track)
                return
            }
            for (_, value) in dict {
                extractTracksRecursively(
                    in: value,
                    fallbackArtwork: artwork ?? fallbackArtwork,
                    tracks: &tracks,
                    description: &description,
                    artwork: &artwork
                )
            }
        } else if let arr = node as? [Any] {
            for elem in arr {
                extractTracksRecursively(
                    in: elem,
                    fallbackArtwork: artwork ?? fallbackArtwork,
                    tracks: &tracks,
                    description: &description,
                    artwork: &artwork
                )
            }
        }
    }

    // MARK: - Next (Up Next Radio + Lyrics BrowseId)

    static func parseNextResponse(from json: [String: Any]) -> (upNext: [Track], lyricsBrowseId: String?) {
        var tracks: [Track] = []
        var lyricsBrowseId: String?

        guard let contents = json["contents"] as? [String: Any],
              let single = contents["singleColumnMusicWatchNextResultsRenderer"] as? [String: Any],
              let tabbed = single["tabbedRenderer"] as? [String: Any],
              let watchNext = tabbed["watchNextTabbedResultsRenderer"] as? [String: Any],
              let tabs = watchNext["tabs"] as? [[String: Any]] else {
            return ([], nil)
        }

        for tab in tabs {
            guard let renderer = tab["tabRenderer"] as? [String: Any] else { continue }
            let tabTitle = (renderer["title"] as? String ?? "").lowercased()

            if (tabTitle.contains("lyric") || tabTitle.contains("lirik")),
               let endpoint = renderer["endpoint"] as? [String: Any],
               let browse = endpoint["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String {
                lyricsBrowseId = browseId
            }

            if let content = renderer["content"] as? [String: Any],
               let queue = content["musicQueueRenderer"] as? [String: Any],
               let queueContent = queue["content"] as? [String: Any],
               let panel = queueContent["playlistPanelRenderer"] as? [String: Any],
               let panelContents = panel["contents"] as? [[String: Any]] {
                for item in panelContents {
                    let directVideo = item["playlistPanelVideoRenderer"] as? [String: Any]
                    let wrappedVideo = ((item["playlistPanelVideoWrapperRenderer"] as? [String: Any])?["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
                    if let videoRenderer = directVideo ?? wrappedVideo,
                       let videoId = videoRenderer["videoId"] as? String {
                        let title = joinedRunsText(videoRenderer["title"])
                        let artist = joinedRunsText(videoRenderer["shortBylineText"])
                        let longByline = joinedRunsText(videoRenderer["longBylineText"])
                        let duration = parseDurationSeconds(joinedRunsText(videoRenderer["lengthText"]))
                        let thumb = bestThumbnailURL(from: videoRenderer["thumbnail"])
                        let plays = parsePlayCountEstimate(longByline) ?? parsePlayCountEstimate(artist)
                        if !title.isEmpty {
                            tracks.append(Track(
                                id: videoId,
                                title: title,
                                artist: artist.isEmpty ? "YouTube Music" : artist,
                                durationSeconds: duration,
                                thumbnailURL: thumb,
                                playCountEstimate: plays
                            ))
                        }
                    }
                }
            }
        }

        return (tracks, lyricsBrowseId)
    }

    // MARK: - YT Music Account Listening History (`FEmusic_history`)

    static func parseHistoryTracks(from json: [String: Any]) -> [Track] {
        var tracks: [Track] = []
        var dummyDesc: String? = nil
        var dummyArt: URL? = nil
        extractTracksRecursively(
            in: json,
            fallbackArtwork: nil,
            tracks: &tracks,
            description: &dummyDesc,
            artwork: &dummyArt
        )
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Account Profile

    static func parseAccountProfile(from json: [String: Any]) -> YTMusicAccountProfile? {
        var foundName: String?
        var foundHandle: String?
        var foundAvatar: URL?

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let header = dict["activeAccountHeaderRenderer"] as? [String: Any] {
                    let name = joinedRunsText(header["accountName"])
                    let handle = joinedRunsText(header["channelHandle"])
                    let email = joinedRunsText(header["email"])
                    if !name.isEmpty { foundName = name }
                    if !handle.isEmpty { foundHandle = handle }
                    else if !email.isEmpty { foundHandle = email }
                    foundAvatar = bestThumbnailURL(from: header["accountPhoto"])
                    return
                }
                for (_, value) in dict {
                    walk(value)
                }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }

        walk(json)
        guard let name = foundName else { return nil }
        return YTMusicAccountProfile(displayName: name, handle: foundHandle, avatarURL: foundAvatar)
    }

    // MARK: - YT Music Plain Lyrics Browse

    static func parseBrowseLyricsText(from json: [String: Any]) -> String? {
        var found: String?

        func walk(_ node: Any) {
            if found != nil { return }
            if let dict = node as? [String: Any] {
                if let shelf = dict["musicDescriptionShelfRenderer"] as? [String: Any] {
                    let text = joinedRunsText(shelf["description"])
                    if !text.isEmpty {
                        found = text
                        return
                    }
                }
                for (_, value) in dict { walk(value) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }

        walk(json)
        return found
    }
}
