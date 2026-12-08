import PhotosUI
import SwiftUI
import UIKit

enum PosterTemplate: String, CaseIterable, Identifiable {
    case depthCollage = "Depth 3D AI"
    case auvalysCard = "Auvalys Card"
    case auroraFloat = "Aurora 3D"
    case auvalysFotolive = "Fotolive"
    case lyricCinema = "Lyric Cinema"
    case vinylRecord = "Vinyl"
    case cdJewelCase = "CD Y2K"
    case cassetteTape = "Cassette"
    case polaroidTape = "Polaroid"
    case magazineCover = "Magazine"
    case musicReceipt = "Struk"
    case lockscreen26 = "Lockscreen"
    case neonAurora = "Studio Aura"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .depthCollage: return "square.3.layers.3d.top.filled"
        case .auvalysCard: return "play.rectangle.fill"
        case .auroraFloat: return "cube.transparent"
        case .auvalysFotolive: return "sparkles.rectangle.stack"
        case .lyricCinema: return "quote.bubble"
        case .vinylRecord: return "record.circle"
        case .cdJewelCase: return "opticaldisc"
        case .cassetteTape: return "recordingtape"
        case .polaroidTape: return "photo.artframe"
        case .magazineCover: return "newspaper"
        case .musicReceipt: return "doc.text"
        case .lockscreen26: return "iphone"
        case .neonAurora: return "waveform.path.ecg"
        }
    }
}

enum PosterCardTheme: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case mocha = "Mocha"
    case obsidian = "Obsidian"
    case midnight = "Midnight"
    case forest = "Forest"
    case velvet = "Velvet"

    var id: String { rawValue }

    var fillColor: Color {
        switch self {
        case .auto: return Color(red: 0.24, green: 0.20, blue: 0.20).opacity(0.76)
        case .mocha: return Color(red: 0.34, green: 0.24, blue: 0.23).opacity(0.80)
        case .obsidian: return Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.84)
        case .midnight: return Color(red: 0.11, green: 0.16, blue: 0.29).opacity(0.80)
        case .forest: return Color(red: 0.10, green: 0.22, blue: 0.18).opacity(0.80)
        case .velvet: return Color(red: 0.30, green: 0.12, blue: 0.20).opacity(0.80)
        }
    }
}

enum LyricStoryAspect: String, CaseIterable, Identifiable {
    case story9x16 = "Story 9:16"
    case feed4x5 = "Feed 4:5"
    case square1x1 = "Square 1:1"

    var id: String { rawValue }

    /// Canonical preview canvas size (all templates are designed 1:1 for this geometry)
    var previewSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 248, height: 440)
        case .feed4x5: return CGSize(width: 276, height: 345)
        case .square1x1: return CGSize(width: 276, height: 276)
        }
    }

    /// Strictly even target HD output pixel dimensions (required for H.264 video encoding)
    var renderSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 1080, height: 1920)
        case .feed4x5: return CGSize(width: 1088, height: 1360)
        case .square1x1: return CGSize(width: 1080, height: 1080)
        }
    }
}

enum PosterExportFormat: String, CaseIterable, Identifiable {
    case livePhoto = "Live Photo"
    case videoWithMusic = "Video + Musik"
    case imagePNG = "PNG HD"

    var id: String { rawValue }
}

private struct ShareActivityPayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Viral TikTok Auvalys Poster & Music Card Studio:
/// - 8 Viral Templates: Fotolive Glass, Vinyl Record, Polaroid Tape, Receiptify Struk, CD Jewel Y2K, Magazine, iOS 26 Lockscreen, Neon Aurora
/// - Custom Photo Background (`PhotosPicker`) + On-Device Apple Vision Depth Cutout (`VNGenerateForegroundInstanceMaskRequest`)
/// - Export as Crisp 1080p HD PNG OR 12-Second Animated Video WITH Real Playing Song Audio (`.mp4`) for TikTok & IG Story!
struct LyricStoryCardSheet: View {
    let track: Track
    let lyrics: TrackLyrics?

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var selectedLineIDs: Set<Int> = []
    @State private var template: PosterTemplate = .depthCollage
    @State private var cardTheme: PosterCardTheme = .auto
    @State private var aspect: LyricStoryAspect = .story9x16
    @State private var exportFormat: PosterExportFormat = .livePhoto
    @State private var artworkImage: UIImage?
    @State private var customPhotoItem: PhotosPickerItem?
    @State private var customBackgroundImage: UIImage?
    @State private var subjectCutoutImage: UIImage?
    @State private var enableDepthCutout = true
    @State private var showPlayerControls = true
    @State private var showHeartIcon = true
    @State private var showAuroraWatermark = true
    @State private var bgBlurRadius: Double = 0
    @State private var customProgressRatio: Double = 0.42
    @State private var customTitleText: String = ""
    @State private var customArtistText: String = ""
    @State private var isExtractingCutout = false
    @State private var cutoutTask: Task<Void, Never>?
    @State private var lastExportedVideoURL: URL?
    @State private var customQuote: String = ""

    // Flagship 1-5 Song 3D Depth Collage + Emoji + Live Photo state
    @State private var depthLayoutPreset: DepthLayoutPreset = .viralFloat
    @State private var depthCards: [DepthCardItem] = []
    @State private var depthArtworks: [String: UIImage] = [:]
    @State private var emojiStickers: [PosterEmojiItem] = []
    @State private var selectedDepthItemId: String?
    @State private var liquidIntensity: Double = 0.78
    @State private var glintIntensity: Double = 0.92
    @State private var subjectDepthShadow: Double = 0.72
    @State private var livePreviewPlaying: Bool = false
    @State private var liveAnimPhase: Double = 0.0
    @State private var livePreviewTask: Task<Void, Never>?
    @State private var songSearchQuery: String = ""
    @State private var songSearchResults: [Track] = []
    @State private var exportSuccessNotice: String?

    @State private var clipStartSeconds: Double = 0
    @State private var clipDurationSeconds: Double = 12
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportError: String?
    @State private var sharePayload: ShareActivityPayload?

    private var maxClipStart: Double {
        let total = max(player.duration, track.durationSeconds)
        return max(0, total - clipDurationSeconds)
    }

    private var availableLines: [LyricLine] {
        (lyrics?.lines ?? []).filter {
            let t = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t != "•••"
        }
    }

    private var selectedTexts: [String] {
        if !availableLines.isEmpty {
            let picked = availableLines.filter { selectedLineIDs.contains($0.id) }.map(\.text)
            if !picked.isEmpty { return picked }
            return Array(availableLines.prefix(3).map(\.text))
        }
        let trimmed = customQuote.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? ["Sedang mendengarkan \(track.title)"] : [trimmed]
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Live Interactive Poster Canvas Preview
                    ZStack(alignment: .bottomTrailing) {
                        posterCanvas(
                            track: track,
                            lines: selectedTexts,
                            artwork: artworkImage,
                            customBG: customBackgroundImage,
                            subjectCutout: enableDepthCutout ? subjectCutoutImage : nil,
                            template: template,
                            aspect: aspect
                        )
                        .frame(
                            width: aspect.previewSize.width,
                            height: aspect.previewSize.height
                        )
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)

                        if template == .depthCollage {
                            Button {
                                Haptics.selection()
                                toggleLivePreview()
                            } label: {
                                Label(livePreviewPlaying ? "Live Aktif" : "Preview Live", systemImage: livePreviewPlaying ? "pause.circle.fill" : "livephoto")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .padding(10)
                        } else if exportFormat == .videoWithMusic {
                            HStack(spacing: 5) {
                                Image(systemName: "music.note")
                                    .font(.caption2.weight(.bold))
                                Text("\(formatTime(clipStartSeconds))–\(formatTime(clipStartSeconds + clipDurationSeconds))")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AuralysTheme.accentCyan, in: Capsule())
                            .padding(10)
                        }
                    }
                    .padding(.top, 6)
                    .animation(AuralysTheme.glassSpring, value: template)
                    .animation(AuralysTheme.glassSpring, value: aspect)

                    // 8 Viral TikTok / Auvalys Template Picker
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Template Viral Auvalys & TikTok")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(PosterTemplate.allCases) { item in
                                    let active = template == item
                                    Button {
                                        Haptics.selection()
                                        withAnimation(AuralysTheme.glassSpring) {
                                            template = item
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: item.iconName)
                                                .font(.caption.weight(.bold))
                                            Text(item.rawValue)
                                                .font(.caption.weight(.bold))
                                        }
                                        .foregroundStyle(active ? .black : .white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 9)
                                        .background(
                                            active
                                                ? AnyShapeStyle(LinearGradient(colors: [.white, AuralysTheme.accentCyan.opacity(0.9)], startPoint: .leading, endPoint: .trailing))
                                                : AnyShapeStyle(AuralysTheme.cardSurface),
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(active ? Color.clear : AuralysTheme.hairlineBorder, lineWidth: 0.7)
                                        )
                                    }
                                    .buttonStyle(TactileBounceButtonStyle(pressedScale: 0.94))
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    // Background Photo + Apple Vision Depth Cutout Controls
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            PhotosPicker(selection: $customPhotoItem, matching: .images) {
                                Label(
                                    customBackgroundImage == nil ? "Pilih Foto Latar (Galeri)" : "Ganti Foto Latar",
                                    systemImage: "photo.badge.plus"
                                )
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AuralysTheme.accentCyan.opacity(0.32), lineWidth: 0.8)
                                )
                            }

                            if customBackgroundImage != nil {
                                Button {
                                    Haptics.light()
                                    cutoutTask?.cancel()
                                    cutoutTask = nil
                                    isExtractingCutout = false
                                    customBackgroundImage = nil
                                    subjectCutoutImage = nil
                                    customPhotoItem = nil
                                } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 44, height: 42)
                                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(TactileBounceButtonStyle())
                                .accessibilityLabel("Kembali ke cover lagu")
                            }
                        }

                        if customBackgroundImage != nil {
                            HStack(spacing: 10) {
                                Image(systemName: "person.crop.rectangle.stack")
                                    .foregroundStyle(AuralysTheme.accentMint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Efek Kedalaman Auvalys (Potong Subjek)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                    Text(isExtractingCutout ? "Memisahkan subjek dengan Apple Vision..." : (subjectCutoutImage != nil ? "Subjek berada di depan teks & kartu!" : "Gunakan foto dengan orang/objek jelas"))
                                        .font(.caption2)
                                        .foregroundStyle(AuralysTheme.textSecondary)
                                }
                                Spacer()
                                if isExtractingCutout {
                                    ProgressView().tint(AuralysTheme.accentMint).scaleEffect(0.85)
                                } else {
                                    Toggle("", isOn: $enableDepthCutout)
                                        .labelsHidden()
                                        .tint(AuralysTheme.accentMint)
                                }
                            }
                            .padding(12)
                            .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        Picker("Rasio", selection: $aspect) {
                            ForEach(LyricStoryAspect.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("Format Ekspor", selection: $exportFormat) {
                            ForEach(PosterExportFormat.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)

                        // Flagship Depth 3D AI Controls: 1-5 Song Picker + 3D Tilt & Liquid + Emoji Stickers
                        if template == .depthCollage {
                            depthCollageEditorControls
                        }

                        // User Poster Customization Controls (Theme, Title/Artist, Blur, Progress, Toggles)
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Kustomisasi Kartu & Latar")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(PosterCardTheme.allCases) { theme in
                                        let active = cardTheme == theme
                                        Button {
                                            Haptics.selection()
                                            cardTheme = theme
                                        } label: {
                                            Text(theme.rawValue)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(active ? .black : .white)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 6)
                                                .background(active ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                TextField(track.title, text: $customTitleText)
                                    .font(.caption)
                                    .padding(10)
                                    .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(.white)
                                TextField(track.artist, text: $customArtistText)
                                    .font(.caption)
                                    .padding(10)
                                    .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(.white)
                            }

                            VStack(spacing: 6) {
                                HStack {
                                    Text("Blur Latar").font(.caption2).foregroundStyle(AuralysTheme.textSecondary)
                                    Spacer()
                                    Text("\(Int(bgBlurRadius))px").font(.caption2.monospacedDigit()).foregroundStyle(.white)
                                }
                                Slider(value: $bgBlurRadius, in: 0...44, step: 1).tint(AuralysTheme.accentCyan)

                                HStack {
                                    Text("Posisi Garis Lagu").font(.caption2).foregroundStyle(AuralysTheme.textSecondary)
                                    Spacer()
                                    Text("\(Int(customProgressRatio * 100))%").font(.caption2.monospacedDigit()).foregroundStyle(.white)
                                }
                                Slider(value: $customProgressRatio, in: 0.05...0.95, step: 0.01).tint(AuralysTheme.accentCyan)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    posterTogglePill("Kontrol Player", isOn: $showPlayerControls)
                                    posterTogglePill("Ikon Hati", isOn: $showHeartIcon)
                                    posterTogglePill("Watermark Ikon", isOn: $showAuroraWatermark)
                                }
                            }
                        }
                        .padding(13)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 16)

                    // Music Clip Trimmer (When exporting Video + Music MP4)
                    if exportFormat == .videoWithMusic && maxClipStart > 1 {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Potongan Musik (\(Int(clipDurationSeconds)) detik)", systemImage: "waveform.badge.plus")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Text("\(formatTime(clipStartSeconds)) – \(formatTime(clipStartSeconds + clipDurationSeconds))")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(AuralysTheme.accentCyan)
                            }

                            Slider(value: $clipStartSeconds, in: 0...maxClipStart, step: 1)
                                .tint(AuralysTheme.accentCyan)

                            HStack(spacing: 10) {
                                Button {
                                    Haptics.light()
                                    if player.currentTrack?.id != track.id {
                                        player.play(track: track)
                                    }
                                    player.seek(to: clipStartSeconds, forceResume: true)
                                } label: {
                                    Label("Dengar Potongan", systemImage: "play.circle.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.white, in: Capsule())
                                }
                                .buttonStyle(TactileBounceButtonStyle())

                                Spacer()

                                ForEach([10.0, 12.0, 15.0], id: \.self) { sec in
                                    Button {
                                        Haptics.selection()
                                        clipDurationSeconds = sec
                                        clipStartSeconds = min(clipStartSeconds, maxClipStart)
                                    } label: {
                                        Text("\(Int(sec))d")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(clipDurationSeconds == sec ? .black : .white)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(clipDurationSeconds == sec ? AuralysTheme.accentMint : AuralysTheme.cardSurfaceElevated, in: Capsule())
                                    }
                                    .buttonStyle(TactileBounceButtonStyle())
                                }
                            }
                        }
                        .padding(14)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.horizontal, 16)
                    }

                    // Export CTA Button + Progress
                    VStack(spacing: 8) {
                        Button {
                            Haptics.medium()
                            Task { await performExport() }
                        } label: {
                            HStack(spacing: 8) {
                                if isExporting {
                                    ProgressView()
                                        .tint(.black)
                                        .scaleEffect(0.85)
                                    Text(
                                        exportFormat == .livePhoto
                                            ? "Menyimpan Live Photo (\(Int(exportProgress * 100))%)..."
                                            : (exportFormat == .videoWithMusic
                                                ? "Merender Video + Musik (\(Int(exportProgress * 100))%)..."
                                                : "Merender Poster HD...")
                                    )
                                } else {
                                    Image(systemName: exportFormat == .livePhoto ? "livephoto" : (exportFormat == .videoWithMusic ? "film.stack" : "square.and.arrow.up"))
                                    Text(
                                        exportFormat == .livePhoto
                                            ? "Simpan Live Photo ke Galeri iOS"
                                            : (exportFormat == .videoWithMusic
                                                ? "Buat & Bagikan Video + Musik (MP4)"
                                                : "Simpan & Bagikan Poster HD (PNG)")
                                    )
                                }
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(TactileGlassPressStyle(pressedScale: 0.96, isCapsule: true))
                        .disabled(isExporting)

                        if isExporting && exportFormat != .imagePNG {
                            ProgressView(value: exportProgress)
                                .tint(.white)
                        }

                        if let exportSuccessNotice {
                            Label(exportSuccessNotice, systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AuralysTheme.accentMint)
                                .multilineTextAlignment(.center)
                        }

                        if let exportError {
                            Text(exportError)
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.accentRose)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 16)

                    // Pick 1..5 Favorite Lyric Lines
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Pilih 1–5 Baris Lirik")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(selectedLineIDs.count)/5 dipilih")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.accentCyan)
                        }

                        if availableLines.isEmpty {
                            TextField("Tulis kutipan lagu favoritmu...", text: $customQuote)
                                .padding(12)
                                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(availableLines.prefix(40)) { line in
                                    let picked = selectedLineIDs.contains(line.id)
                                    Button {
                                        Haptics.selection()
                                        if picked {
                                            selectedLineIDs.remove(line.id)
                                        } else if selectedLineIDs.count < 5 {
                                            selectedLineIDs.insert(line.id)
                                            if let t = line.timeSeconds {
                                                clipStartSeconds = min(max(0, t), maxClipStart)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(picked ? AuralysTheme.accentCyan : AuralysTheme.textTertiary)
                                            Text(line.text)
                                                .font(.subheadline.weight(picked ? .semibold : .regular))
                                                .foregroundStyle(picked ? .white : AuralysTheme.textSecondary)
                                                .multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(
                                            picked ? AuralysTheme.accentCyan.opacity(0.16) : AuralysTheme.cardSurface,
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(TactileGlassPressStyle(pressedScale: 0.975, cornerRadius: 14))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Auvalys Poster Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.medium()
                        Task { await performExport() }
                    } label: {
                        Label("Bagikan", systemImage: "square.and.arrow.up")
                            .fontWeight(.bold)
                    }
                    .disabled(isExporting)
                }
            }
        }
        .task {
            if selectedLineIDs.isEmpty {
                selectedLineIDs = Set(availableLines.prefix(3).map(\.id))
            }
            // Start chorus clip right around the current playback position or first selected lyric timestamp!
            let defaultStart = availableLines.first?.timeSeconds ?? player.currentTime
            clipStartSeconds = min(max(0, defaultStart), maxClipStart)

            if let url = track.highResArtworkURL {
                artworkImage = await ImageCacheStore.shared.image(for: url, maxPixelSize: 800)
                if let img = artworkImage {
                    depthArtworks[track.id] = img
                }
            }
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
                await preloadDepthArtworks()
            }
        }
        .onChange(of: maxClipStart) { _, newMax in
            if clipStartSeconds > newMax {
                clipStartSeconds = newMax
            }
        }
        .onChange(of: customPhotoItem) { _, newItem in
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
                      let uiImage = UIImage(data: data) else {
                    return
                }
                customBackgroundImage = uiImage
                subjectCutoutImage = nil
                let cutout = await PosterVideoExporter.extractForegroundSubject(from: uiImage)
                if !Task.isCancelled {
                    subjectCutoutImage = cutout
                }
            }
        }
        .onDisappear {
            cutoutTask?.cancel()
            livePreviewTask?.cancel()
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

    // MARK: - HD PNG & Video + Music MP4 Export

    @MainActor
    private func renderPosterUIImage(animPhase: Double = 0, scaleMultiplier: CGFloat? = nil) -> UIImage? {
        let previewSize = aspect.previewSize
        let renderView = posterCanvas(
            track: track,
            lines: selectedTexts,
            artwork: artworkImage,
            customBG: customBackgroundImage,
            subjectCutout: enableDepthCutout ? subjectCutoutImage : nil,
            template: template,
            aspect: aspect,
            animPhaseOverride: animPhase,
            interactive: false
        )
        .frame(width: previewSize.width, height: previewSize.height)
        .clipped()

        let renderer = ImageRenderer(content: renderView)
        renderer.scale = scaleMultiplier ?? (aspect.renderSize.width / previewSize.width)
        return renderer.uiImage
    }

    @MainActor
    private func performExport() async {
        guard !isExporting else { return }
        exportError = nil
        exportSuccessNotice = nil
        isExporting = true
        exportProgress = 0.05
        defer { isExporting = false }

        guard let stillImage = renderPosterUIImage(animPhase: 0) else {
            exportError = "Gagal merender poster."
            return
        }

        if exportFormat == .imagePNG {
            exportProgress = 1.0
            sharePayload = ShareActivityPayload(items: [stillImage])
            return
        }

        if exportFormat == .livePhoto {
            do {
                let totalFrames = 48 // Crisp 2.0s @ 24fps Apple Live Photo (streamed 1 frame at a time!)
                let liveScale: CGFloat = min(2.6, aspect.renderSize.width / aspect.previewSize.width)
                try await PosterVideoExporter.saveGenuineLivePhotoToPhotos(
                    stillImage: stillImage,
                    frameCount: totalFrames,
                    fps: 24,
                    renderFrame: { idx in
                        let phase = Double(idx) / Double(max(1, totalFrames - 1))
                        return renderPosterUIImage(animPhase: phase, scaleMultiplier: liveScale)
                    }
                ) { p in
                    Task { @MainActor in
                        self.exportProgress = 0.08 + p * 0.92
                    }
                }
                exportSuccessNotice = "Live Photo asli berhasil disimpan ke Galeri Foto iOS!"
            } catch {
                exportError = error.localizedDescription
            }
            return
        }

        if let oldURL = lastExportedVideoURL {
            try? FileManager.default.removeItem(at: oldURL)
            lastExportedVideoURL = nil
        }

        let targetTrack = depthCards.first?.track ?? track
        let localAudio = await downloadManager.localURL(for: targetTrack.id)
        do {
            let mp4URL: URL
            if template == .depthCollage {
                let totalFrames = 72 // 3.0s @ 24fps streamed frame-by-frame to keep peak RAM low
                let seqScale: CGFloat = min(2.8, aspect.renderSize.width / aspect.previewSize.width)
                mp4URL = try await PosterVideoExporter.exportAnimatedFramesWithMusic(
                    frameCount: totalFrames,
                    fps: 24,
                    track: targetTrack,
                    clipStartSeconds: clipStartSeconds,
                    localAudioURL: localAudio,
                    session: authManager.session,
                    quality: player.preferredQuality,
                    renderFrame: { idx in
                        let phase = Double(idx) / Double(max(1, totalFrames - 1))
                        return renderPosterUIImage(animPhase: phase, scaleMultiplier: seqScale)
                    }
                ) { p in
                    Task { @MainActor in
                        self.exportProgress = 0.06 + p * 0.94
                    }
                }
            } else {
                mp4URL = try await PosterVideoExporter.exportPosterVideoWithMusic(
                    posterImage: stillImage,
                    track: targetTrack,
                    clipStartSeconds: clipStartSeconds,
                    clipDurationSeconds: clipDurationSeconds,
                    localAudioURL: localAudio,
                    session: authManager.session,
                    quality: player.preferredQuality
                ) { progress in
                    Task { @MainActor in
                        self.exportProgress = progress
                    }
                }
            }
            lastExportedVideoURL = mp4URL
            sharePayload = ShareActivityPayload(items: [mp4URL])
        } catch {
            exportError = error.localizedDescription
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
                liveAnimPhase = elapsed.truncatingRemainder(dividingBy: 3.4) / 3.4
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
    }

    private func preloadDepthArtworks() async {
        for c in depthCards {
            if depthArtworks[c.track.id] == nil, let url = c.track.highResArtworkURL {
                if let img = await ImageCacheStore.shared.image(for: url, maxPixelSize: 600) {
                    depthArtworks[c.track.id] = img
                }
            }
        }
    }

    private var depthCandidateTracks: [Track] {
        if !songSearchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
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

    @ViewBuilder
    private var depthCollageEditorControls: some View {
        let selectedCard = depthCards.first(where: { $0.id == selectedDepthItemId })
        let refCard = selectedCard ?? depthCards.first
        let emojiList = ["✨", "🔥", "🖤", "🎧", "💿", "🌙", "⚡", "🪽", "🦋", "💫", "🥀", "🎶", "👑", "💎", "🤍"]

        VStack(alignment: .leading, spacing: 12) {
            // 1. Smart 1-5 Layout Presets
            HStack {
                Text("Tata Letak 3D (\(depthCards.count)/5 Lagu)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                if selectedDepthItemId != nil {
                    Button("Atur Semua") { selectedDepthItemId = nil }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AuralysTheme.accentCyan)
                }
            }

            HStack(spacing: 6) {
                ForEach(DepthLayoutPreset.allCases) { preset in
                    Button {
                        Haptics.selection()
                        depthLayoutPreset = preset
                        depthCards = DepthCardItem.buildDefaults(tracks: depthCards.map(\.track), preset: preset)
                    } label: {
                        Text(preset.rawValue)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(depthLayoutPreset == preset ? .black : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(depthLayoutPreset == preset ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // 2. Selected 1-5 Songs Chips + Quick Search
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(depthCards.enumerated()), id: \.element.id) { idx, c in
                        let isSel = selectedDepthItemId == c.id
                        HStack(spacing: 5) {
                            Button {
                                selectedDepthItemId = isSel ? nil : c.id
                            } label: {
                                Text("\(idx + 1). \(c.track.title)")
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: 110, alignment: .leading)
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            if depthCards.count > 1 {
                                Button {
                                    toggleTrackInDepthCollage(c.track)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(isSel ? AuralysTheme.accentCyan.opacity(0.26) : AuralysTheme.cardSurfaceElevated, in: Capsule())
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.textTertiary)
                TextField("Cari lagu untuk ditambahkan (1–5)...", text: $songSearchQuery)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .onSubmit {
                        let q = songSearchQuery.trimmingCharacters(in: .whitespaces)
                        guard !q.isEmpty else { return }
                        Task {
                            if let res = try? await YTMusicClient.shared.search(query: q, filter: .songs, session: authManager.session) {
                                songSearchResults = Array(res.tracks.prefix(8))
                            }
                        }
                    }
            }
            .padding(9)
            .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(depthCandidateTracks) { cand in
                        let added = depthCards.contains(where: { $0.track.id == cand.id })
                        Button {
                            Haptics.selection()
                            toggleTrackInDepthCollage(cand)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(added ? AuralysTheme.accentMint : .white.opacity(0.75))
                                Text(cand.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .frame(maxWidth: 115, alignment: .leading)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(added ? Color.white.opacity(0.14) : AuralysTheme.cardSurfaceElevated, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 3. 3D Tilt X/Y/Z, Scale, Liquid Glass & Glint Sliders
            VStack(spacing: 6) {
                depthSliderRow("Kemiringan 3D (Tilt Y)", value: Binding(
                    get: { refCard?.tiltY ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.tiltY = v } }
                ), range: -28...28, suffix: "°")

                depthSliderRow("Kemiringan X", value: Binding(
                    get: { refCard?.tiltX ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.tiltX = v } }
                ), range: -24...24, suffix: "°")

                depthSliderRow("Rotasi Z", value: Binding(
                    get: { refCard?.rotateZ ?? 0 },
                    set: { v in updateSelectedOrAllDepthCards { $0.rotateZ = v } }
                ), range: -24...24, suffix: "°")

                depthSliderRow("Skala Kartu", value: Binding(
                    get: { (refCard?.scale ?? 1.0) * 100 },
                    set: { v in updateSelectedOrAllDepthCards { $0.scale = v / 100.0 } }
                ), range: 65...130, suffix: "%")

                depthSliderRow("Liquid Glass", value: Binding(
                    get: { liquidIntensity * 100 },
                    set: { liquidIntensity = $0 / 100.0 }
                ), range: 20...100, suffix: "%")

                depthSliderRow("Kilau Glint Sudut", value: Binding(
                    get: { glintIntensity * 100 },
                    set: { glintIntensity = $0 / 100.0 }
                ), range: 0...100, suffix: "%")

                depthSliderRow("Bayangan Subjek", value: Binding(
                    get: { subjectDepthShadow * 100 },
                    set: { subjectDepthShadow = $0 / 100.0 }
                ), range: 0...100, suffix: "%")
            }

            // 4. Emoji Sticker Picker
            VStack(alignment: .leading, spacing: 6) {
                Text("Tambah Stiker Emoji (Geser bebas di kanvas)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AuralysTheme.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(emojiList, id: \.self) { em in
                            Button {
                                Haptics.light()
                                let item = PosterEmojiItem(
                                    id: "em_\(UUID().uuidString.prefix(6))",
                                    emoji: em,
                                    x: 0.36 + Double(emojiStickers.count % 3) * 0.15,
                                    y: 0.28 + Double(emojiStickers.count % 2) * 0.22,
                                    scale: 1.0,
                                    rotation: Double((emojiStickers.count % 3) - 1) * 10,
                                    inFrontOfSubject: true
                                )
                                emojiStickers.append(item)
                                selectedDepthItemId = item.id
                            } label: {
                                Text(em)
                                    .font(.title3)
                                    .frame(width: 36, height: 36)
                                    .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let emIdx = emojiStickers.firstIndex(where: { $0.id == selectedDepthItemId }) {
                    HStack(spacing: 8) {
                        Button(emojiStickers[emIdx].inFrontOfSubject ? "Depan Subjek" : "Belakang Subjek") {
                            emojiStickers[emIdx].inFrontOfSubject.toggle()
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AuralysTheme.cardSurfaceElevated, in: Capsule())

                        Button("Hapus Stiker \(emojiStickers[emIdx].emoji)") {
                            emojiStickers.remove(at: emIdx)
                            selectedDepthItemId = nil
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AuralysTheme.accentRose)
                    }
                }
            }
        }
        .padding(13)
        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

    /// Bounds any landscape/portrait photo cleanly inside its parent frame without expanding ZStack width.
    private func fullBleedImage(_ uiImage: UIImage, blurRadius: CGFloat = 0, saturation: Double = 1.0) -> some View {
        Color.clear
            .overlay {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: blurRadius)
                    .saturation(saturation)
            }
            .clipped()
    }

    // MARK: - 12 Viral TikTok / Auvalys & Aurora Original Poster Templates

    private var effectiveTitle: String {
        let t = customTitleText.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? track.title : t
    }

    private var effectiveArtist: String {
        let a = customArtistText.trimmingCharacters(in: .whitespacesAndNewlines)
        return a.isEmpty ? track.artist : a
    }

    private func posterTogglePill(_ label: String, isOn: Binding<Bool>) -> some View {
        Button {
            Haptics.selection()
            isOn.wrappedValue.toggle()
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(isOn.wrappedValue ? .black : .white.opacity(0.75))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isOn.wrappedValue ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func posterCanvas(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?,
        subjectCutout: UIImage?,
        template: PosterTemplate,
        aspect: LyricStoryAspect,
        animPhaseOverride: Double? = nil,
        interactive: Bool = true
    ) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                switch template {
                case .depthCollage:
                    DepthCollagePosterCanvas(
                        aspect: aspect,
                        customBG: customBG,
                        subjectCutout: subjectCutout,
                        cards: depthCards.isEmpty ? DepthCardItem.buildDefaults(tracks: [track], preset: depthLayoutPreset) : depthCards,
                        emojis: emojiStickers,
                        artworks: depthArtworks,
                        cardTheme: cardTheme,
                        bgBlur: bgBlurRadius,
                        liquidIntensity: liquidIntensity,
                        glintIntensity: glintIntensity,
                        subjectDepthShadow: subjectDepthShadow,
                        subjectPopOut: enableDepthCutout,
                        animPhase: animPhaseOverride ?? liveAnimPhase,
                        selectedItemId: selectedDepthItemId,
                        interactive: interactive,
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
                case .auvalysCard:
                    auvalysPlayerCardTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG, tilted3D: false)
                case .auroraFloat:
                    auvalysPlayerCardTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG, tilted3D: true)
                case .auvalysFotolive:
                    fotoliveTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG, subjectCutout: subjectCutout)
                case .lyricCinema:
                    lyricCinemaTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG)
                case .vinylRecord:
                    vinylTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG)
                case .cdJewelCase:
                    cdJewelTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG)
                case .cassetteTape:
                    cassetteTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG)
                case .polaroidTape:
                    polaroidTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG)
                case .magazineCover:
                    magazineTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG, subjectCutout: subjectCutout)
                case .musicReceipt:
                    receiptTemplate(track: track, lines: lines, artwork: artwork)
                case .lockscreen26:
                    lockscreenTemplate(track: track, lines: lines, artwork: artwork, customBG: customBG, subjectCutout: subjectCutout)
                case .neonAurora:
                    neonAuroraTemplate(track: track, lines: lines, artwork: artwork)
                }
            }

            // Transparent-background Aurora Wave-Ribbon Icon Watermark at Bottom-Right-Center (kanan tengah bawah)
            if showAuroraWatermark {
                AuroraTransparentWatermarkIcon(size: 24, monochrome: false)
                    .padding(.trailing, 22)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
            }
        }
    }

    // 0. Exact Auvalys TikTok Frosted Player Card (+ Aurora 3D Wave Float variant!)
    private func auvalysPlayerCardTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?,
        tilted3D: Bool
    ) -> some View {
        let total = max(30, track.durationSeconds)
        let elapsed = total * customProgressRatio
        let remain = max(0, total - elapsed)
        let coverArt = artwork ?? customBG

        return ZStack {
            if tilted3D {
                // Op-art monochrome kinetic wave backdrop inspired by TikTok showcase
                Color(red: 0.03, green: 0.04, blue: 0.06)
                Canvas { ctx, size in
                    for row in stride(from: -20.0, to: size.height + 20.0, by: 7.0) {
                        var path = Path()
                        for x in stride(from: 0.0, through: size.width, by: 10.0) {
                            let y = row + sin(x * 0.03 + row * 0.05) * 11.0
                            if x == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        ctx.stroke(path, with: .color(.white.opacity(0.16)), lineWidth: 0.9)
                    }
                }
                RadialGradient(
                    colors: [AuralysTheme.accentCyan.opacity(0.32), AuralysTheme.accentIndigo.opacity(0.18), .clear],
                    center: .center,
                    startRadius: 10,
                    endRadius: 150
                )
            } else if let bg = customBG ?? artwork {
                fullBleedImage(bg, blurRadius: CGFloat(bgBlurRadius), saturation: 1.45)
                    .overlay(Color.black.opacity(0.34))
            } else {
                LinearGradient(colors: [Color(red: 0.14, green: 0.11, blue: 0.12), Color(red: 0.05, green: 0.05, blue: 0.08)], startPoint: .top, endPoint: .bottom)
            }

            // Frosted Auvalys Player Card
            VStack(alignment: .leading, spacing: 10) {
                // Card Top Header: [Aurora Icon + Aurora] ... [•••]
                HStack {
                    HStack(spacing: 5) {
                        AuroraTransparentWatermarkIcon(size: 11, monochrome: true)
                        Text("Aurora")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    Spacer()
                    Image(systemName: "ellipsis")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                }

                // Rounded Square Cover Art
                Group {
                    if let coverArt {
                        Image(uiImage: coverArt)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.white.opacity(0.12)
                            .overlay(Image(systemName: "music.note").foregroundStyle(.white))
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 5)

                // Title + Artist + Heart
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(effectiveTitle)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(effectiveArtist)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if showHeartIcon {
                        Image(systemName: "heart")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                    }
                }

                // Progress Bar + Timestamps
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.22))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(6, geo.size.width * customProgressRatio))
                        }
                    }
                    .frame(height: 3.2)

                    HStack {
                        Text(formatTime(elapsed))
                        Spacer()
                        Text("-\(formatTime(remain))")
                    }
                    .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.68))
                }

                // Transport Controls
                if showPlayerControls {
                    HStack(spacing: 28) {
                        Image(systemName: "backward.fill").font(.system(size: 11))
                        Image(systemName: "pause.fill").font(.system(size: 16))
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                }
            }
            .padding(14)
            .background(cardTheme.fillColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
            )
            .shadow(color: .black.opacity(0.50), radius: 22, y: 12)
            .padding(.horizontal, tilted3D ? 28 : 22)
            .rotationEffect(.degrees(tilted3D ? -3.0 : 0))
        }
    }

    // 0b. Lyric Cinema Template
    private func lyricCinemaTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?
    ) -> some View {
        ZStack {
            if let bg = customBG ?? artwork {
                fullBleedImage(bg, blurRadius: CGFloat(max(12, bgBlurRadius)), saturation: 1.55)
                    .overlay(Color.black.opacity(0.42))
            } else {
                AuralysTheme.obsidianBase
            }

            VStack(alignment: .leading, spacing: 12) {
                Spacer()
                ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { idx, ln in
                    Text(ln)
                        .font(.system(size: idx == 1 ? 18 : 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(idx == 1 ? .white : .white.opacity(0.45))
                        .lineLimit(2)
                }
                Spacer()
                HStack(spacing: 10) {
                    artworkThumb(artwork, size: 36, radius: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(effectiveTitle)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(effectiveArtist)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.70))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(10)
                .background(cardTheme.fillColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
            }
            .padding(20)
        }
    }

    // 0c. Retro Cassette Tape Template
    private func cassetteTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?
    ) -> some View {
        ZStack {
            if let bg = customBG ?? artwork {
                fullBleedImage(bg, blurRadius: CGFloat(bgBlurRadius), saturation: 1.35)
                    .overlay(Color.black.opacity(0.45))
            } else {
                AuralysTheme.obsidianBase
            }

            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(effectiveTitle)
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(red: 0.08, green: 0.09, blue: 0.11))
                            .lineLimit(1)
                        Text("SIDE A • \(effectiveArtist)")
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.black.opacity(0.58))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color(red: 0.96, green: 0.95, blue: 0.92), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    HStack(spacing: 28) {
                        ForEach(0..<2, id: \.self) { _ in
                            Circle()
                                .strokeBorder(Color.white.opacity(0.55), lineWidth: 2)
                                .background(Circle().fill(Color.black.opacity(0.65)))
                                .overlay(Circle().fill(.white).frame(width: 11, height: 11))
                                .frame(width: 30, height: 30)
                        }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(14)
                .background(cardTheme.fillColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                .padding(.horizontal, 18)

                if let first = lines.first {
                    Text("“\(first)”")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 20)
                }
            }
        }
    }

    // 1. Auvalys Fotolive (Iconic TikTok Floating Glass Card + Optional Vision Depth Cutout!)
    private func fotoliveTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?,
        subjectCutout: UIImage?
    ) -> some View {
        ZStack {
            // Layer 0: Full-bleed background photo or vibrant blurred cover (strictly bounded!)
            if let customBG {
                fullBleedImage(customBG)
                    .overlay(Color.black.opacity(0.24))
            } else if let artwork {
                fullBleedImage(artwork, blurRadius: 36, saturation: 1.8)
                    .overlay(Color.black.opacity(0.38))
            } else {
                LinearGradient(colors: [Color(red: 0.06, green: 0.14, blue: 0.30), Color(red: 0.14, green: 0.05, blue: 0.24)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            // Layer 1: Big Ambient Background Typography (sits BEHIND the Vision cutout subject!)
            VStack {
                Text(track.title.uppercased())
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.45), radius: 14)
                    .padding(.top, 52)
                    .padding(.horizontal, 18)
                Spacer()
            }

            // Layer 2: Apple Vision Foreground Subject Cutout standing IN FRONT of the background headline!
            if let subjectCutout {
                fullBleedImage(subjectCutout)
                    .allowsHitTesting(false)
            }

            // Layer 3: Floating Auvalys Translucent Liquid Glass Music Card + Lyrics
            VStack {
                Spacer()

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: lines.count <= 2 ? 19 : 15.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Divider().overlay(Color.white.opacity(0.22))

                    HStack(spacing: 12) {
                        artworkThumb(artwork, size: 46, radius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                    }

                    // Mini fake player progress bar
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule().fill(Color.white).frame(width: g.size.width * 0.56)
                        }
                    }
                    .frame(height: 3.5)

                    HStack {
                        Text("AURORA • AUVALYS STUDIO")
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .tracking(1.4)
                            .foregroundStyle(.white.opacity(0.68))
                        Spacer()
                        Image(systemName: "waveform")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.black.opacity(0.46))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.03)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                )
                .padding(.horizontal, 18)
                .padding(.bottom, 26)
            }
        }
    }

    // 2. Viral TikTok Vinyl Record Poster
    private func vinylTemplate(track: Track, lines: [String], artwork: UIImage?, customBG: UIImage?) -> some View {
        ZStack {
            if let customBG {
                fullBleedImage(customBG, blurRadius: 26).overlay(Color.black.opacity(0.54))
            } else {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.10, blue: 0.13), Color(red: 0.04, green: 0.04, blue: 0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(spacing: 18) {
                Text("NOW SPINNING")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .tracking(3.2)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.top, 26)

                // Album Sleeve + Peeking Black Grooved Vinyl Disc
                ZStack {
                    // Black Vinyl Disc peeking right
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                            .frame(width: 158, height: 158)
                        ForEach([140.0, 124.0, 108.0, 92.0], id: \.self) { ring in
                            Circle()
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                .frame(width: ring, height: ring)
                        }
                        Circle()
                            .fill(AuralysTheme.accentRose.opacity(0.85))
                            .frame(width: 48, height: 48)
                        Circle()
                            .fill(Color.black)
                            .frame(width: 10, height: 10)
                    }
                    .offset(x: 42)
                    .shadow(color: .black.opacity(0.55), radius: 14)

                    // Front Square Album Sleeve
                    artworkThumb(artwork, size: 162, radius: 10)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                        .shadow(color: .black.opacity(0.62), radius: 18, x: 6, y: 8)
                        .offset(x: -24)
                }
                .frame(height: 170)

                VStack(spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 19, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(track.artist.uppercased())
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(AuralysTheme.accentCyan)
                }
                .padding(.horizontal, 20)

                VStack(spacing: 6) {
                    ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in
                        Text("“\(line)”")
                            .font(.system(size: 14, weight: .semibold, design: .serif))
                            .italic()
                            .foregroundStyle(.white.opacity(0.92))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)

                Spacer()

                HStack {
                    Text("33 RPM • STEREO")
                    Spacer()
                    Text("AURORA VINYL")
                }
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.50))
                .padding(.horizontal, 22)
                .padding(.bottom, 22)
            }
        }
    }

    // 3. Viral Aesthetic Polaroid + Masking Tape
    private func polaroidTemplate(track: Track, lines: [String], artwork: UIImage?, customBG: UIImage?) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.15, blue: 0.18), Color(red: 0.08, green: 0.08, blue: 0.10)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 14) {
                Spacer(minLength: 10)

                ZStack(alignment: .top) {
                    // Cream Polaroid Instant Frame
                    VStack(spacing: 12) {
                        if let photo = customBG ?? artwork {
                            Image(uiImage: photo)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 192, height: 192)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        } else {
                            Color.black.opacity(0.2).frame(width: 192, height: 192)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text(lines.first ?? track.title)
                                .font(.system(size: 13.5, weight: .bold, design: .serif))
                                .italic()
                                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.14))
                                .lineLimit(3)

                            HStack {
                                Text("\(track.title) — \(track.artist)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color.black.opacity(0.58))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                        .frame(width: 192, alignment: .leading)
                    }
                    .padding(14)
                    .padding(.bottom, 10)
                    .background(Color(red: 0.97, green: 0.96, blue: 0.93), in: RoundedRectangle(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 12)
                    .rotationEffect(.degrees(-2.2))

                    // Translucent Masking Tape Strip at top
                    Rectangle()
                        .fill(Color(red: 0.94, green: 0.89, blue: 0.72).opacity(0.76))
                        .frame(width: 78, height: 22)
                        .rotationEffect(.degrees(3))
                        .offset(y: -10)
                }

                // Aesthetic audio waveform bar beneath Polaroid
                HStack(spacing: 3) {
                    ForEach(0..<22, id: \.self) { i in
                        let h = CGFloat(6 + ((i * 11 + 5) % 18))
                        Capsule()
                            .fill(i < 13 ? Color.white : Color.white.opacity(0.32))
                            .frame(width: 3, height: h)
                    }
                }
                .padding(.top, 6)

                Text("AURORA • POLAROID MEMORY")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.8)
                    .foregroundStyle(.white.opacity(0.58))

                Spacer(minLength: 10)
            }
            .padding(18)
        }
    }

    // 4. Viral Receiptify / Struk Musik Thermal Paper Poster
    private func receiptTemplate(track: Track, lines: [String], artwork: UIImage?) -> some View {
        ZStack {
            Color(red: 0.08, green: 0.09, blue: 0.11)

            VStack(spacing: 10) {
                Text("AURORA MUSIC")
                    .font(.system(size: 18, weight: .black, design: .monospaced))
                    .tracking(2.0)
                Text("ORDER #0052 • DIGITAL RECEIPT")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.black.opacity(0.6))

                dashedLine

                HStack(spacing: 10) {
                    artworkThumb(artwork, size: 42, radius: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title.uppercased())
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .lineLimit(2)
                        Text(track.artist.uppercased())
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.black.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(track.formattedDuration.isEmpty ? "3:33" : track.formattedDuration)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                }

                dashedLine

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: 6) {
                            Text(String(format: "%02d", idx + 1))
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black.opacity(0.55))
                            Text(line)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }

                dashedLine

                HStack {
                    Text("QUALITY: HI-RES AD-FREE")
                    Spacer()
                    Text("TOTAL: RP 0")
                }
                .font(.system(size: 9, weight: .bold, design: .monospaced))

                // Authentic thermal receipt barcode
                HStack(spacing: 1.5) {
                    ForEach(0..<34, id: \.self) { i in
                        Rectangle()
                            .fill(Color.black)
                            .frame(width: (i % 3 == 0) ? 2.8 : 1.2, height: 28)
                    }
                }
                .padding(.top, 4)

                Text("THANK YOU FOR LISTENING!")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.4)
            }
            .foregroundStyle(Color(red: 0.10, green: 0.10, blue: 0.12))
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .background(Color(red: 0.96, green: 0.95, blue: 0.92), in: RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
            .padding(22)
        }
    }

    private var dashedLine: some View {
        Rectangle()
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .foregroundStyle(Color.black.opacity(0.35))
            .frame(height: 1)
    }

    // 5. Y2K Glossy CD Jewel Case
    private func cdJewelTemplate(track: Track, lines: [String], artwork: UIImage?, customBG: UIImage?) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.07, blue: 0.14), Color(red: 0.14, green: 0.08, blue: 0.22), Color(red: 0.04, green: 0.05, blue: 0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 16) {
                Spacer(minLength: 8)

                // Glossy Y2K CD Jewel Case Box
                HStack(spacing: 0) {
                    // Ribbed clear plastic spine
                    VStack(spacing: 3) {
                        ForEach(0..<18, id: \.self) { _ in
                            Rectangle().fill(Color.white.opacity(0.18)).frame(height: 2)
                        }
                    }
                    .frame(width: 18)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08))

                    ZStack {
                        if let cover = customBG ?? artwork {
                            Image(uiImage: cover)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 182, height: 182)
                                .clipped()
                        } else {
                            Color.white.opacity(0.12).frame(width: 182, height: 182)
                        }

                        // Diagonal glossy plastic reflection
                        LinearGradient(
                            colors: [.white.opacity(0.30), .clear, .white.opacity(0.12), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: 182, height: 182)

                        // Parental / Hi-Res Sticker
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                Text("AURORA HI-RES")
                                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 2))
                                    .padding(8)
                            }
                        }
                    }
                    .frame(width: 182, height: 182)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.42), lineWidth: 1.4))
                .shadow(color: AuralysTheme.accentCyan.opacity(0.28), radius: 20, y: 12)

                VStack(spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AuralysTheme.accentCyan)
                }

                VStack(spacing: 6) {
                    ForEach(Array(lines.prefix(3).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.90))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 22)

                Spacer(minLength: 8)
            }
            .padding(16)
        }
    }

    // 6. Editorial Vogue / Pitchfork Magazine Cover (Supports Apple Vision Subject Depth Cutout!)
    private func magazineTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?,
        subjectCutout: UIImage?
    ) -> some View {
        ZStack {
            if let photo = customBG ?? artwork {
                fullBleedImage(photo)
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.32), .clear, .black.opacity(0.78)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                Color(red: 0.09, green: 0.09, blue: 0.11)
            }

            // Giant Editorial Masthead behind the subject cutout
            VStack {
                Text("AURORA")
                    .font(.system(size: 56, weight: .black, design: .serif))
                    .tracking(4.5)
                    .foregroundStyle(.white.opacity(0.95))
                    .padding(.top, 22)
                Spacer()
            }

            if let subjectCutout {
                fullBleedImage(subjectCutout)
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SPECIAL ISSUE")
                    Spacer()
                    Text("TRACK OF THE DAY")
                }
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .tracking(1.6)
                .foregroundStyle(.white.opacity(0.78))
                .padding(.top, 12)

                Spacer()

                VStack(alignment: .leading, spacing: 6) {
                    Text(track.artist.uppercased())
                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                        .tracking(2.0)
                        .foregroundStyle(AuralysTheme.accentCyan)

                    Text(track.title)
                        .font(.system(size: 24, weight: .black, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    Text("“\(lines.prefix(2).joined(separator: " "))”")
                        .font(.system(size: 13.5, weight: .medium, design: .serif))
                        .italic()
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(4)
                }
                .padding(.bottom, 22)
            }
            .padding(.horizontal, 20)
        }
    }

    // 7. iOS 26 Lockscreen Now Playing Glass Widget
    private func lockscreenTemplate(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        customBG: UIImage?,
        subjectCutout: UIImage?
    ) -> some View {
        ZStack {
            if let photo = customBG ?? artwork {
                fullBleedImage(photo)
                    .overlay(Color.black.opacity(0.28))
            } else {
                LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.28), Color(red: 0.04, green: 0.04, blue: 0.08)], startPoint: .top, endPoint: .bottom)
            }

            VStack(spacing: 4) {
                Text("09:41")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.35), radius: 12)
                    .padding(.top, 38)
                Spacer()
            }

            if let subjectCutout {
                fullBleedImage(subjectCutout)
                    .allowsHitTesting(false)
            }

            VStack {
                Spacer()

                if let firstLine = lines.first {
                    Text("“\(firstLine)”")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.42), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.26), lineWidth: 0.8))
                        .padding(.horizontal, 18)
                }

                // iOS 26 Lockscreen Media Player Pill
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        artworkThumb(artwork, size: 46, radius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "waveform")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule().fill(Color.white).frame(width: g.size.width * 0.44)
                        }
                    }
                    .frame(height: 4)

                    HStack(spacing: 28) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "pause.fill").font(.title3)
                        Image(systemName: "forward.fill")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                }
                .padding(16)
                .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 26)
            }
        }
    }

    // 8. Neon Aurora Cinema
    private func neonAuroraTemplate(track: Track, lines: [String], artwork: UIImage?) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.09, blue: 0.22), Color(red: 0.24, green: 0.06, blue: 0.32), Color(red: 0.04, green: 0.05, blue: 0.09)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    artworkThumb(artwork, size: 52, radius: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AuralysTheme.accentCyan)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: lines.count <= 2 ? 22 : 17.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                HStack {
                    Label("AURORA MUSIC", systemImage: "sparkles")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(AuralysTheme.accentMint)
                    Spacer()
                    Text("LIQUID GLASS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(22)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [AuralysTheme.accentCyan.opacity(0.65), AuralysTheme.accentIndigo.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.2
                    )
            )
            .padding(20)
        }
    }

    @ViewBuilder
    private func artworkThumb(_ artwork: UIImage?, size: CGFloat, radius: CGFloat) -> some View {
        if let artwork {
            Image(uiImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(0.16))
                .frame(width: size, height: size)
                .overlay(Image(systemName: "music.note").foregroundStyle(.white))
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct AuroraTransparentWatermarkIcon: View {
    let size: CGFloat
    var monochrome: Bool = false

    var body: some View {
        let strokeStyle = StrokeStyle(lineWidth: size * 0.145, lineCap: .round, lineJoin: .round)
        ZStack {
            if monochrome {
                ribbonPath(in: size)
                    .stroke(Color.white.opacity(0.92), style: strokeStyle)
            } else {
                ribbonPath(in: size)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.36, green: 0.90, blue: 1.0),
                                Color(red: 0.36, green: 0.95, blue: 0.76),
                                Color(red: 0.62, green: 0.49, blue: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: strokeStyle
                    )
                    .shadow(color: .black.opacity(0.42), radius: size * 0.14, y: size * 0.04)

                ribbonPath(in: size)
                    .stroke(
                        Color.white.opacity(0.55),
                        style: StrokeStyle(lineWidth: size * 0.04, lineCap: .round, lineJoin: .round)
                    )
            }
        }
        .frame(width: size, height: size * 0.78)
        .background(Color.clear)
    }

    private func ribbonPath(in s: CGFloat) -> Path {
        var path = Path()
        let w = s
        let h = s * 0.78
        path.move(to: CGPoint(x: w * 0.08, y: h * 0.62))
        path.addLine(to: CGPoint(x: w * 0.24, y: h * 0.88))
        path.addLine(to: CGPoint(x: w * 0.49, y: h * 0.12))
        path.addLine(to: CGPoint(x: w * 0.74, y: h * 0.88))
        path.addLine(to: CGPoint(x: w * 0.92, y: h * 0.58))
        return path
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
