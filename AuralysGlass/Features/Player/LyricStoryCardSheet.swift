import PhotosUI
import SwiftUI
import UIKit

enum PosterTemplate: String, CaseIterable, Identifiable {
    case depthCollage = "Depth 3D AI"

    var id: String { rawValue }
}

enum PosterCardTheme: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto Cover"
    case mocha = "Mocha"
    case obsidian = "Obsidian"
    case midnight = "Midnight"
    case forest = "Forest"
    case velvet = "Velvet"

    var id: String { rawValue }
}

enum LyricStoryAspect: String, CaseIterable, Identifiable, Sendable {
    case story9x16 = "Story 9:16"
    case feed4x5 = "Feed 4:5"
    case square1x1 = "Square 1:1"

    var id: String { rawValue }

    var previewSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 244, height: 434)
        case .feed4x5: return CGSize(width: 274, height: 342)
        case .square1x1: return CGSize(width: 274, height: 274)
        }
    }

    var renderSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 1080, height: 1920)
        case .feed4x5: return CGSize(width: 1088, height: 1360)
        case .square1x1: return CGSize(width: 1080, height: 1080)
        }
    }
}

enum PosterMotionExportMode: String, CaseIterable, Identifiable {
    case livePhoto = "Live Photo"
    case videoWithMusic = "Video + Musik"

    var id: String { rawValue }
}

private enum StudioEditorTab: String, CaseIterable, Identifiable {
    case photoAndSongs = "Foto & Lagu"
    case tiltAndLiquid = "3D & Liquid"
    case emojiAndRatio = "Emoji & Rasio"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .photoAndSongs: return "sparkles"
        case .tiltAndLiquid: return "slider.horizontal.3"
        case .emojiAndRatio: return "face.smiling"
        }
    }
}

private struct ShareActivityPayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Aurora iOS Flagship 3D Depth AI Poster Studio (100% Feature Parity with Aurora-Windows):
/// - Upload custom photo + 2-Stage Apple Vision On-Device AI Subject Pop-Out (`VNGenerateForegroundInstanceMaskRequest` + `VNGeneratePersonSegmentationRequest`)
/// - 1–5 Draggable 3D Liquid Glass Music Cards + 4 Smart Layouts (`Viral 3D`, `Diagonal`, `Crown Arc`, `Sisi Kiri-Kanan`)
/// - True 3D Tilt X/Y/Z, Per-Track Dominant Cover Frosted Glass, 4-Point Specular Star Glints, Emoji Stickers (Front/Back)
/// - Real Glossy Transparent+Fog Aurora App Icon Watermark at Top-Center
/// - Export 1080p HD PNG, Genuine Apple Live Photo (direct to iOS Photos), or 3D Motion Video + Trimmed Song Audio (`.mp4`)
struct LyricStoryCardSheet: View {
    let track: Track
    let lyrics: TrackLyrics?

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var activeTab: StudioEditorTab = .photoAndSongs
    @State private var aspect: LyricStoryAspect = .story9x16
    @State private var cardTheme: PosterCardTheme = .auto
    @State private var motionExportMode: PosterMotionExportMode = .livePhoto

    @State private var customPhotoItem: PhotosPickerItem?
    @State private var customBackgroundImage: UIImage?
    @State private var subjectCutoutImage: UIImage?
    @State private var enableDepthCutout = true
    @State private var showAuroraWatermark = true
    @State private var bgBlurRadius: Double = 0
    @State private var isExtractingCutout = false
    @State private var cutoutTask: Task<Void, Never>?

    @State private var depthLayoutPreset: DepthLayoutPreset = .crownArc
    @State private var depthCards: [DepthCardItem] = []
    @State private var depthArtworks: [String: UIImage] = [:]
    @State private var dominantColors: [String: (r: CGFloat, g: CGFloat, b: CGFloat)] = [:]
    @State private var emojiStickers: [PosterEmojiItem] = []
    @State private var selectedDepthItemId: String?

    @State private var liquidIntensity: Double = 0.80
    @State private var glintIntensity: Double = 0.92
    @State private var subjectDepthShadow: Double = 0.74
    @State private var livePreviewPlaying = false
    @State private var liveAnimPhase: Double = 0.0
    @State private var livePreviewTask: Task<Void, Never>?

    @State private var songSearchQuery = ""
    @State private var songSearchResults: [Track] = []
    @State private var isSearchingSongs = false
    @State private var searchDebounceTask: Task<Void, Never>?

    @State private var clipStartSeconds: Double = 0
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportStatusLabel = ""
    @State private var exportError: String?
    @State private var exportSuccessNotice: String?
    @State private var lastExportedVideoURL: URL?
    @State private var sharePayload: ShareActivityPayload?
    @State private var exportTask: Task<Void, Never>?

    private let curatedEmojis = ["✨", "🔥", "🖤", "🎧", "💿", "🌙", "⚡", "🪽", "🦋", "💫", "🥀", "🎶", "👑", "💎", "🤍"]

    private var primaryTrack: Track {
        depthCards.first?.track ?? track
    }

    private var maxClipStart: Double {
        let total = max(player.duration, primaryTrack.durationSeconds, 30)
        return max(0, total - 4)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        // 1. Live Interactive 3D Poster Canvas Stage
                        posterStageSection

                        // 2. Clean 3-Tab Segmented Deck (Exact Windows Studio Structure!)
                        studioTabBar

                        // 3. Active Tab Controls Card
                        Group {
                            switch activeTab {
                            case .photoAndSongs:
                                photoAndSongsTab
                            case .tiltAndLiquid:
                                tiltAndLiquidTab
                            case .emojiAndRatio:
                                emojiAndRatioTab
                            }
                        }
                        .padding(14)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                    .padding(.top, 6)
                }

                // 4. Pinned Clean Bottom Export Bar (Simpan PNG 1080p | Unduh Live Photo)
                bottomExportBar
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Poster 3D & Story Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Tutup") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.caption2.weight(.bold))
                        Text("\(Int(aspect.renderSize.width))×\(Int(aspect.renderSize.height))")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AuralysTheme.cardSurfaceElevated, in: Capsule())
                }
            }
        }
        .task {
            await initializeStudioIfNeeded()
        }
        .onChange(of: customPhotoItem) { _, newItem in
            handlePickedPhoto(newItem)
        }
        .onChange(of: songSearchQuery) { _, newVal in
            handleSearchChanged(newVal)
        }
        .onDisappear {
            cutoutTask?.cancel()
            livePreviewTask?.cancel()
            searchDebounceTask?.cancel()
            exportTask?.cancel()
            if let oldURL = lastExportedVideoURL {
                try? FileManager.default.removeItem(at: oldURL)
                lastExportedVideoURL = nil
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: payload.items)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 1. Interactive 3D Poster Canvas Stage

    private var posterStageSection: some View {
        VStack(spacing: 10) {
            ZStack {
                DepthCollagePosterCanvas(
                    aspect: aspect,
                    customBG: customBackgroundImage,
                    subjectCutout: enableDepthCutout ? subjectCutoutImage : nil,
                    cards: depthCards.isEmpty ? DepthCardItem.buildDefaults(tracks: [track], preset: depthLayoutPreset) : depthCards,
                    emojis: emojiStickers,
                    artworks: depthArtworks,
                    dominantColors: dominantColors,
                    cardTheme: cardTheme,
                    bgBlur: bgBlurRadius,
                    liquidIntensity: liquidIntensity,
                    glintIntensity: glintIntensity,
                    subjectDepthShadow: subjectDepthShadow,
                    subjectPopOut: enableDepthCutout,
                    showWatermark: showAuroraWatermark,
                    animPhase: liveAnimPhase,
                    isLiveMotion: livePreviewPlaying,
                    selectedItemId: selectedDepthItemId,
                    interactive: true,
                    onSelect: { selectedDepthItemId = $0 },
                    onDragCard: { id, nx, ny in
                        if let idx = depthCards.firstIndex(where: { $0.id == id }) {
                            depthCards[idx].x = nx
                            depthCards[idx].y = ny
                        }
                    },
                    onDragEmoji: { id, nx, ny in
                        if let idx = emojiStickers.firstIndex(where: { $0.id == id }) {
                            emojiStickers[idx].x = nx
                            emojiStickers[idx].y = ny
                        }
                    }
                )
                .frame(width: aspect.previewSize.width, height: aspect.previewSize.height)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.85)
                )
                .shadow(color: .black.opacity(0.55), radius: 22, y: 10)

                if isExtractingCutout {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.black.opacity(0.45))
                        .frame(width: aspect.previewSize.width, height: aspect.previewSize.height)
                        .overlay {
                            VStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("AI memisahkan subjek...")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                }
            }
            .animation(AuralysTheme.glassSpring, value: aspect)

            // Under-Canvas Helper Bar + Live Preview Pill + AI Cutout Status Badge (Matches Windows!)
            HStack(spacing: 8) {
                Text("Geser kartu atau emoji di kanvas")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AuralysTheme.textSecondary)
                Spacer()
                Button {
                    Haptics.selection()
                    toggleLivePreview()
                } label: {
                    Label(livePreviewPlaying ? "Live Aktif" : "Live", systemImage: livePreviewPlaying ? "pause.fill" : "play.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(livePreviewPlaying ? .black : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(livePreviewPlaying ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 8) {
                Image(systemName: subjectCutoutImage != nil ? "square.3.layers.3d.top.filled" : "photo.on.rectangle.angled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(subjectCutoutImage != nil ? AuralysTheme.accentCyan : AuralysTheme.textSecondary)
                Text(aiStatusText)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(subjectCutoutImage != nil ? .white.opacity(0.92) : AuralysTheme.textSecondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                subjectCutoutImage != nil
                    ? AuralysTheme.accentCyan.opacity(0.10)
                    : AuralysTheme.cardSurface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        subjectCutoutImage != nil ? AuralysTheme.accentCyan.opacity(0.28) : Color.white.opacity(0.08),
                        lineWidth: 0.75
                    )
            )
            .padding(.horizontal, 16)
        }
    }

    private var aiStatusText: String {
        if isExtractingCutout { return "Apple Vision AI sedang mendeteksi objek tengah..." }
        if customBackgroundImage == nil { return "Upload foto untuk aktifkan efek AI Subjek Timbul 3D" }
        if subjectCutoutImage != nil {
            return enableDepthCutout
                ? "AI Subjek Timbul aktif • Objek tengah tampil di depan kartu"
                : "AI Subjek Timbul siap (nonaktif sementara)"
        }
        return "Foto dimuat • Gunakan foto dengan subjek/orang yang jelas"
    }

    // MARK: - 2. Clean 3-Tab Segmented Bar

    private var studioTabBar: some View {
        HStack(spacing: 6) {
            ForEach(StudioEditorTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    Haptics.selection()
                    withAnimation(AuralysTheme.glassSpring) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.caption2.weight(.bold))
                        Text(tab == .photoAndSongs ? "Foto & Lagu (\(depthCards.count))" : tab.rawValue)
                            .font(.caption2.weight(.bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? .black : .white.opacity(0.76))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(isSelected ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Tab 1: Foto & Lagu (1–5) — Exact Windows Feature Completeness!

    private var photoAndSongsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Upload Photo + AI Subject ON/OFF + Reset (Matches Windows top row!)
            HStack(spacing: 8) {
                PhotosPicker(selection: $customPhotoItem, matching: .images) {
                    Label(customBackgroundImage == nil ? "Upload Foto Subjek" : "Ganti Foto Subjek", systemImage: "square.and.arrow.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }

                Button {
                    Haptics.selection()
                    enableDepthCutout.toggle()
                } label: {
                    Text(enableDepthCutout ? "AI Timbul: ON" : "AI Timbul: OFF")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(enableDepthCutout ? AuralysTheme.accentCyan : .white.opacity(0.7))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 11)
                        .background(
                            enableDepthCutout ? AuralysTheme.accentCyan.opacity(0.14) : AuralysTheme.cardSurfaceElevated,
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(enableDepthCutout ? AuralysTheme.accentCyan.opacity(0.45) : Color.white.opacity(0.10), lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)

                if customBackgroundImage != nil {
                    Button {
                        Haptics.light()
                        resetPhotoAndLayout()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 38, height: 38)
                            .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset foto & tata letak")
                }
            }

            // 4 Smart Auto 3D Layouts
            VStack(alignment: .leading, spacing: 8) {
                Text("Tata Letak 3D Otomatis (\(depthCards.count)/5 Lagu)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(DepthLayoutPreset.allCases) { preset in
                        let active = depthLayoutPreset == preset
                        Button {
                            Haptics.selection()
                            depthLayoutPreset = preset
                            depthCards = DepthCardItem.buildDefaults(tracks: depthCards.map(\.track), preset: preset)
                        } label: {
                            Text(preset.rawValue)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(active ? .black : .white.opacity(0.85))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(active ? Color.white : AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Selected 1-5 Songs Chips
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Lagu Terpilih (1–5 Kartu) — ketuk untuk atur 3D")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AuralysTheme.textSecondary)
                    Spacer()
                    if selectedDepthItemId != nil {
                        Button("Atur semua") { selectedDepthItemId = nil }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(depthCards.enumerated()), id: \.element.id) { idx, c in
                            let isSel = selectedDepthItemId == c.id
                            HStack(spacing: 6) {
                                Button {
                                    Haptics.selection()
                                    selectedDepthItemId = isSel ? nil : c.id
                                } label: {
                                    HStack(spacing: 5) {
                                        if let img = depthArtworks[c.track.id] {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 20, height: 20)
                                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        }
                                        Text("\(idx + 1). \(c.track.title)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                            .frame(maxWidth: 112, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)

                                if depthCards.count > 1 {
                                    Button {
                                        Haptics.light()
                                        toggleTrackInDepthCollage(c.track)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.65))
                                            .frame(width: 18, height: 18)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                isSel ? AuralysTheme.accentCyan.opacity(0.20) : AuralysTheme.cardSurfaceElevated,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(isSel ? AuralysTheme.accentCyan : Color.white.opacity(0.10), lineWidth: isSel ? 1.2 : 0.7)
                            )
                        }
                    }
                }
            }

            // Live YouTube Music Song Search Bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.textTertiary)
                TextField("Cari lagu YouTube Music untuk ditambahkan (maks. 5)...", text: $songSearchQuery)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .autocorrectionDisabled()
                if isSearchingSongs {
                    ProgressView().tint(.white).scaleEffect(0.72)
                } else if !songSearchQuery.isEmpty {
                    Button {
                        songSearchQuery = ""
                        songSearchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Track Picker List with Album Art + Green Checkmark / Plus Button (Matches Windows!)
            VStack(spacing: 7) {
                ForEach(depthCandidateTracks.prefix(8)) { cand in
                    let added = depthCards.contains(where: { $0.track.id == cand.id })
                    Button {
                        Haptics.selection()
                        toggleTrackInDepthCollage(cand)
                    } label: {
                        HStack(spacing: 10) {
                            AsyncImage(url: cand.thumbnailURL) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                Color.white.opacity(0.10)
                            }
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(cand.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(cand.artist)
                                    .font(.caption2)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(added ? AuralysTheme.accentMint : .white.opacity(0.35))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            added ? AuralysTheme.accentMint.opacity(0.10) : AuralysTheme.cardSurfaceElevated,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(added ? AuralysTheme.accentMint.opacity(0.35) : Color.clear, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 2: 3D & Liquid Controls

    private var tiltAndLiquidTab: some View {
        let selectedCard = depthCards.first(where: { $0.id == selectedDepthItemId })
        let refCard = selectedCard ?? depthCards.first

        return VStack(alignment: .leading, spacing: 14) {
            // Active Target Card Banner
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedCard != nil ? "Mengatur Kartu Terpilih" : "Mengatur Semua Kartu (\(depthCards.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AuralysTheme.accentCyan)
                    Text(selectedCard?.track.title ?? "Ketuk kartu di kanvas untuk atur individual")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer()
                if selectedCard != nil {
                    Button("Atur Semua") { selectedDepthItemId = nil }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white, in: Capsule())
                }
            }
            .padding(10)
            .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Theme Picker (Auto Cover uses real extracted dominant artwork RGB!)
            VStack(alignment: .leading, spacing: 7) {
                Text("Warna Frosted Glass Kartu")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(PosterCardTheme.allCases) { theme in
                            let active = cardTheme == theme
                            Button {
                                Haptics.selection()
                                cardTheme = theme
                            } label: {
                                Text(theme.rawValue)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(active ? .black : .white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 3D Perspective Sliders
            VStack(spacing: 8) {
                depthSliderRow("Kemiringan Y (Kiri–Kanan 3D)", value: Binding(
                    get: { refCard?.tiltY ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.tiltY = v } }
                ), range: -30...30, suffix: "°")

                depthSliderRow("Kemiringan X (Atas–Bawah 3D)", value: Binding(
                    get: { refCard?.tiltX ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.tiltX = v } }
                ), range: -26...26, suffix: "°")

                depthSliderRow("Rotasi Z (Miring Kartu)", value: Binding(
                    get: { refCard?.rotateZ ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.rotateZ = v } }
                ), range: -24...24, suffix: "°")

                depthSliderRow("Skala Kartu", value: Binding(
                    get: { (refCard?.scale ?? 1.0) * 100 },
                    set: { v in updateSelectedOrAllDepthCards { $0.scale = v / 100.0 } }
                ), range: 65...130, suffix: "%")

                depthSliderRow("Posisi Progress Lagu", value: Binding(
                    get: { (refCard?.progressRatio ?? 0.42) * 100 },
                    set: { v in updateSelectedOrAllDepthCards { $0.progressRatio = v / 100.0 } }
                ), range: 8...92, suffix: "%")

                Toggle(isOn: Binding(
                    get: { refCard?.liked ?? true },
                    set: { v in updateSelectedOrAllDepthCards { $0.liked = v } }
                )) {
                    Text("Tanda Disukai (Spotify ✓)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .tint(Color(red: 0.118, green: 0.843, blue: 0.376))
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Liquid Glass, Optical Lens Flare & Depth Shadow Sliders
            VStack(spacing: 8) {
                depthSliderRow("Transparansi & Blur Liquid Glass", value: Binding(
                    get: { liquidIntensity * 100 },
                    set: { liquidIntensity = $0 / 100.0 }
                ), range: 15...100, suffix: "%")

                depthSliderRow("Kilau Lensa Optik (Lens Flare)", value: Binding(
                    get: { glintIntensity * 100 },
                    set: { glintIntensity = $0 / 100.0 }
                ), range: 0...100, suffix: "%")

                depthSliderRow("Bayangan Subjek Timbul", value: Binding(
                    get: { subjectDepthShadow * 100 },
                    set: { subjectDepthShadow = $0 / 100.0 }
                ), range: 0...100, suffix: "%")

                depthSliderRow("Blur Latar Foto", value: $bgBlurRadius, range: 0...32, suffix: "px")

                Toggle(isOn: $showAuroraWatermark) {
                    Text("Watermark Ikon Aurora (Tengah Atas)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .tint(AuralysTheme.accentCyan)
            }
        }
    }

    // MARK: - Tab 3: Emoji, Rasio & Format Motion

    private var emojiAndRatioTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Canvas Aspect Ratio
            VStack(alignment: .leading, spacing: 8) {
                Text("Rasio Kanvas Poster")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)
                Picker("Rasio", selection: $aspect) {
                    ForEach(LyricStoryAspect.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Curated Emoji Stickers
            VStack(alignment: .leading, spacing: 8) {
                Text("Tambah Stiker Emoji (Geser bebas di kanvas)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(curatedEmojis, id: \.self) { em in
                        Button {
                            Haptics.light()
                            let item = PosterEmojiItem(
                                id: "em_\(UUID().uuidString.prefix(6))",
                                emoji: em,
                                x: 0.34 + Double(emojiStickers.count % 3) * 0.16,
                                y: 0.28 + Double(emojiStickers.count % 2) * 0.24,
                                scale: 1.0,
                                rotation: Double((emojiStickers.count % 3) - 1) * 10,
                                inFrontOfSubject: true
                            )
                            emojiStickers.append(item)
                            selectedDepthItemId = item.id
                        } label: {
                            Text(em)
                                .font(.title3)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let emIdx = emojiStickers.firstIndex(where: { $0.id == selectedDepthItemId }) {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Text("Stiker aktif: \(emojiStickers[emIdx].emoji)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button(emojiStickers[emIdx].inFrontOfSubject ? "Depan Subjek" : "Belakang Subjek") {
                                emojiStickers[emIdx].inFrontOfSubject.toggle()
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white, in: Capsule())

                            Button("Hapus") {
                                emojiStickers.remove(at: emIdx)
                                selectedDepthItemId = nil
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentRose)
                        }

                        depthSliderRow("Ukuran Emoji", value: Binding(
                            get: { emojiStickers[emIdx].scale * 100 },
                            set: { emojiStickers[emIdx].scale = $0 / 100.0 }
                        ), range: 55...190, suffix: "%")

                        depthSliderRow("Rotasi Emoji", value: Binding(
                            get: { emojiStickers[emIdx].rotation },
                            set: { emojiStickers[emIdx].rotation = $0 }
                        ), range: -45...45, suffix: "°")
                    }
                    .padding(11)
                    .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Live Photo vs Video + Music Export Selector
            VStack(alignment: .leading, spacing: 8) {
                Text("Mode Unduhan Bergerak")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)

                Picker("Mode Ekspor", selection: $motionExportMode) {
                    ForEach(PosterMotionExportMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                if motionExportMode == .videoWithMusic {
                    VStack(spacing: 4) {
                        HStack {
                            Text("Potongan Audio (\(primaryTrack.title))")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text("mulai \(formatTime(clipStartSeconds))")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Slider(value: $clipStartSeconds, in: 0...max(1, maxClipStart), step: 1).tint(.white)
                    }
                    .padding(.top, 4)
                } else {
                    Text("Menyimpan Apple Live Photo asli langsung ke Galeri Foto iOS (tekan lama di Galeri untuk animasi 3D).")
                        .font(.caption2)
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - 4. Pinned Bottom Dual Export Bar (Exact Windows UX!)

    private var bottomExportBar: some View {
        VStack(spacing: 8) {
            if isExporting {
                VStack(spacing: 4) {
                    HStack {
                        Text(exportStatusLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(Int(exportProgress * 100))%")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }
                    ProgressView(value: exportProgress)
                        .tint(.white)
                }
            } else if let notice = exportSuccessNotice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AuralysTheme.accentMint)
                    .lineLimit(2)
            } else if let err = exportError {
                Text(err)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AuralysTheme.accentRose)
                    .lineLimit(2)
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.medium()
                    exportTask?.cancel()
                    exportTask = Task { await exportStaticPNG() }
                } label: {
                    Label("Simpan PNG 1080p", systemImage: "arrow.down.to.line")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isExporting)

                Button {
                    Haptics.medium()
                    exportTask?.cancel()
                    exportTask = Task { await exportMotionAsset() }
                } label: {
                    Label(
                        motionExportMode == .livePhoto ? "Unduh Live Photo" : "Unduh Video MP4",
                        systemImage: motionExportMode == .livePhoto ? "livephoto" : "film.stack"
                    )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AuralysTheme.cardSurface.opacity(0.96))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.6)
        }
    }

    private func depthSliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.caption2).foregroundStyle(AuralysTheme.textSecondary)
                Spacer()
                Text("\(Int(value.wrappedValue.rounded()))\(suffix)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
            }
            Slider(value: value, in: range).tint(.white)
        }
    }

    // MARK: - Studio Initialization, Search, Cutout & Exports

    @MainActor
    private func initializeStudioIfNeeded() async {
        clipStartSeconds = min(max(0, player.currentTime), maxClipStart)
        if depthCards.isEmpty {
            var seed: [Track] = [track]
            var seen: Set<String> = [track.id]
            for cand in (player.queue + player.syncedLikedSongs + player.recentlyPlayed) {
                if seen.insert(cand.id).inserted {
                    seed.append(cand)
                    if seed.count >= 3 { break }
                }
            }
            depthCards = DepthCardItem.buildDefaults(tracks: seed, preset: depthLayoutPreset)
        }
        await preloadDepthArtworks()
    }

    private func handlePickedPhoto(_ newItem: PhotosPickerItem?) {
        cutoutTask?.cancel()
        cutoutTask = nil
        guard let newItem else {
            isExtractingCutout = false
            return
        }
        cutoutTask = Task {
            isExtractingCutout = true
            defer { isExtractingCutout = false }
            guard let data = try? await newItem.loadTransferable(type: Data.self),
                  !Task.isCancelled,
                  let rawImage = UIImage(data: data) else {
                return
            }
            // Normalize EXIF orientation FIRST so background & Vision cutout match pixel-for-pixel!
            let normalized = PosterVideoExporter.normalizedPhoto(rawImage, maxDimension: 1920)
            customBackgroundImage = normalized
            subjectCutoutImage = nil
            let cutout = await PosterVideoExporter.extractForegroundSubject(from: normalized)
            if !Task.isCancelled {
                subjectCutoutImage = cutout
            }
        }
    }

    private func handleSearchChanged(_ query: String) {
        searchDebounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 {
            songSearchResults = []
            isSearchingSongs = false
            return
        }
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            isSearchingSongs = true
            if let res = try? await YTMusicClient.shared.search(query: trimmed, filter: .songs, session: authManager.session),
               !Task.isCancelled {
                songSearchResults = Array(res.tracks.prefix(8))
            }
            isSearchingSongs = false
        }
    }

    private func resetPhotoAndLayout() {
        cutoutTask?.cancel()
        cutoutTask = nil
        isExtractingCutout = false
        customBackgroundImage = nil
        subjectCutoutImage = nil
        customPhotoItem = nil
        bgBlurRadius = 0
        depthCards = DepthCardItem.buildDefaults(tracks: depthCards.map(\.track), preset: depthLayoutPreset)
    }

    private func preloadDepthArtworks() async {
        for c in depthCards {
            if depthArtworks[c.track.id] == nil, let url = c.track.highResArtworkURL {
                if let img = await ImageCacheStore.shared.image(for: url, maxPixelSize: 640) {
                    depthArtworks[c.track.id] = img
                    if let cg = img.cgImage {
                        dominantColors[c.track.id] = DepthPosterCoreRenderer.dominantRGB(from: cg)
                    }
                }
            }
        }
    }

    private var depthCandidateTracks: [Track] {
        if !songSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return songSearchResults
        }
        var out: [Track] = []
        var seen = Set<String>()
        for t in ([track] + player.queue + player.syncedLikedSongs + player.recentlyPlayed) {
            if seen.insert(t.id).inserted { out.append(t) }
        }
        return Array(out.prefix(10))
    }

    private func toggleTrackInDepthCollage(_ candidate: Track) {
        if depthCards.contains(where: { $0.track.id == candidate.id }) {
            guard depthCards.count > 1 else { return }
            let remaining = depthCards.filter { $0.track.id != candidate.id }.map(\.track)
            depthCards = DepthCardItem.buildDefaults(tracks: remaining, preset: depthLayoutPreset)
            if selectedDepthItemId != nil && !depthCards.contains(where: { $0.id == selectedDepthItemId }) {
                selectedDepthItemId = nil
            }
            return
        }
        guard depthCards.count < 5 else { return }
        let nextTracks = depthCards.map(\.track) + [candidate]
        depthCards = DepthCardItem.buildDefaults(tracks: nextTracks, preset: depthLayoutPreset)
        Task { await preloadDepthArtworks() }
    }

    private func updateSelectedOrAllDepthCards(_ mutate: (inout DepthCardItem) -> Void) {
        for idx in depthCards.indices {
            if selectedDepthItemId == nil || depthCards[idx].id == selectedDepthItemId {
                mutate(&depthCards[idx])
            }
        }
    }

    private func toggleLivePreview() {
        livePreviewPlaying.toggle()
        livePreviewTask?.cancel()
        livePreviewTask = nil
        if !livePreviewPlaying {
            liveAnimPhase = 0
            return
        }
        livePreviewTask = Task { @MainActor in
            let start = Date()
            while !Task.isCancelled && livePreviewPlaying {
                let elapsed = Date().timeIntervalSince(start)
                liveAnimPhase = elapsed.truncatingRemainder(dividingBy: 3.2) / 3.2
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
    }

    private func makeRenderInput() -> DepthPosterCoreRenderer.RenderInput {
        var artCGs: [String: CGImage] = [:]
        for (k, v) in depthArtworks {
            if let cg = v.cgImage { artCGs[k] = cg }
        }
        let cardsToRender = depthCards.isEmpty
            ? DepthCardItem.buildDefaults(tracks: [track], preset: depthLayoutPreset)
            : depthCards

        return DepthPosterCoreRenderer.RenderInput(
            aspect: aspect,
            customBG: customBackgroundImage?.cgImage,
            subjectCutout: enableDepthCutout ? subjectCutoutImage?.cgImage : nil,
            cards: cardsToRender,
            emojis: emojiStickers,
            artworks: artCGs,
            cardTheme: cardTheme,
            bgBlur: bgBlurRadius,
            liquidIntensity: liquidIntensity,
            glintIntensity: glintIntensity,
            subjectDepthShadow: subjectDepthShadow,
            subjectPopOut: enableDepthCutout,
            showWatermark: showAuroraWatermark,
            watermarkImage: UIImage(named: "AuroraWatermark")?.cgImage,
            cardIconImage: UIImage(named: "AuroraCardIcon")?.cgImage
        )
    }

    @MainActor
    private func exportStaticPNG() async {
        guard !isExporting else { return }
        exportError = nil
        exportSuccessNotice = nil
        isExporting = true
        exportProgress = 0.25
        exportStatusLabel = "Merender Poster 3D HD 1080p..."
        defer { isExporting = false }

        let input = makeRenderInput()
        let renderedCG = await Task.detached(priority: .userInitiated) {
            DepthPosterCoreRenderer.renderFrame(input: input, targetSize: input.aspect.renderSize, animPhase: nil)
        }.value

        guard let renderedCG else {
            exportError = "Gagal merender poster 1080p."
            return
        }
        exportProgress = 1.0
        sharePayload = ShareActivityPayload(items: [UIImage(cgImage: renderedCG, scale: 1.0, orientation: .up)])
    }

    @MainActor
    private func exportMotionAsset() async {
        guard !isExporting else { return }
        exportError = nil
        exportSuccessNotice = nil
        isExporting = true
        exportProgress = 0.05
        defer { isExporting = false }

        let input = makeRenderInput()
        let fullSize = input.aspect.renderSize

        if motionExportMode == .livePhoto {
            exportStatusLabel = "Menyimpan Apple Live Photo 3D..."
            do {
                let liveSize = CGSize(width: fullSize.width * 0.75, height: fullSize.height * 0.75)
                let (flatCards, preparedLiveBG) = await Task.detached(priority: .userInitiated) {
                    (
                        DepthPosterCoreRenderer.prepareFlatCards(for: input),
                        DepthPosterCoreRenderer.prepareBackdrop(for: input, targetSize: liveSize)
                    )
                }.value
                guard !Task.isCancelled else { return }
                // Render still JPEG at exact frame-0 phase (0.0) so Apple Live Photo starts & ends with ZERO jump!
                let stillCGOpt = await Task.detached(priority: .userInitiated) {
                    DepthPosterCoreRenderer.renderFrame(input: input, targetSize: fullSize, animPhase: 0.0, preRenderedCards: flatCards)
                }.value
                guard let stillCG = stillCGOpt else {
                    exportError = "Gagal merender foto utama Live Photo."
                    return
                }
                let totalFrames = 72
                try await PosterVideoExporter.saveGenuineLivePhotoToPhotos(
                    stillCG: stillCG,
                    frameCount: totalFrames,
                    fps: 24,
                    renderFrameCG: { idx in
                        let phase = Double(idx) / Double(max(1, totalFrames))
                        return DepthPosterCoreRenderer.renderFrame(
                            input: input,
                            targetSize: liveSize,
                            animPhase: phase,
                            preRenderedCards: flatCards,
                            preparedBackdrop: preparedLiveBG
                        )
                    }
                ) { p in
                    Task { @MainActor in
                        self.exportProgress = 0.08 + p * 0.92
                    }
                }
                if !Task.isCancelled {
                    exportSuccessNotice = "Live Photo 3D asli tersimpan di Galeri Foto iOS!"
                }
            } catch is CancellationError {
                return
            } catch {
                exportError = error.localizedDescription
            }
            return
        }

        // Video + Musik MP4
        exportStatusLabel = "Merender Video 3D + Musik (MP4)..."
        if let oldURL = lastExportedVideoURL {
            try? FileManager.default.removeItem(at: oldURL)
            lastExportedVideoURL = nil
        }

        let targetTrack = primaryTrack
        let localAudio = await downloadManager.localURL(for: targetTrack.id)
        let videoSize = CGSize(width: fullSize.width * 0.75, height: fullSize.height * 0.75)
        let (flatCards, preparedVideoBG) = await Task.detached(priority: .userInitiated) {
            (
                DepthPosterCoreRenderer.prepareFlatCards(for: input),
                DepthPosterCoreRenderer.prepareBackdrop(for: input, targetSize: videoSize)
            )
        }.value
        guard !Task.isCancelled else { return }
        let totalFrames = 72
        do {
            let mp4URL = try await PosterVideoExporter.exportAnimatedFramesWithMusic(
                frameCount: totalFrames,
                fps: 24,
                track: targetTrack,
                clipStartSeconds: clipStartSeconds,
                localAudioURL: localAudio,
                session: authManager.session,
                quality: player.preferredQuality,
                renderFrameCG: { idx in
                    let phase = Double(idx) / Double(max(1, totalFrames))
                    return DepthPosterCoreRenderer.renderFrame(
                        input: input,
                        targetSize: videoSize,
                        animPhase: phase,
                        preRenderedCards: flatCards,
                        preparedBackdrop: preparedVideoBG
                    )
                }
            ) { p in
                Task { @MainActor in
                    self.exportProgress = 0.06 + p * 0.94
                }
            }
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: mp4URL)
                return
            }
            lastExportedVideoURL = mp4URL
            sharePayload = ShareActivityPayload(items: [mp4URL])
        } catch is CancellationError {
            return
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func formatTime(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
