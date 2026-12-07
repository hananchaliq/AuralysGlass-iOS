import SwiftUI
import UIKit

enum LyricStoryTheme: String, CaseIterable, Identifiable {
    case liquidGlass = "Liquid Glass"
    case editorialVinyl = "Editorial"
    case obsidianNeon = "Neon Aurora"
    case sunsetGradient = "Sunset"
    case minimalPaper = "Paper"

    var id: String { rawValue }
}

enum LyricStoryAspect: String, CaseIterable, Identifiable {
    case story9x16 = "Story 9:16"
    case feed4x5 = "Post 4:5"

    var id: String { rawValue }

    var renderSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 540, height: 960)
        case .feed4x5: return CGSize(width: 540, height: 675)
        }
    }
}

private struct ShareImagePayload: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Auvalys-style Viral Lyric Story & Poster Card Studio:
/// - Select 1 to 5 favorite lines from the active track
/// - Switch between 5 aesthetic themes + Story (9:16) / Post (4:5) aspect ratios
/// - Renders razor-sharp PNG via SwiftUI `ImageRenderer` and exports directly to Instagram Story / WhatsApp / Photos!
struct LyricStoryCardSheet: View {
    let track: Track
    let lyrics: TrackLyrics?

    @Environment(\.dismiss) private var dismiss

    @State private var selectedLineIDs: Set<Int> = []
    @State private var theme: LyricStoryTheme = .liquidGlass
    @State private var aspect: LyricStoryAspect = .story9x16
    @State private var artworkImage: UIImage?
    @State private var sharePayload: ShareImagePayload?
    @State private var customQuote: String = ""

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
                    // Live Card Preview
                    storyCardCanvas(
                        track: track,
                        lines: selectedTexts,
                        artwork: artworkImage,
                        theme: theme,
                        aspect: aspect
                    )
                    .frame(
                        width: aspect == .story9x16 ? 240 : 270,
                        height: aspect == .story9x16 ? 426 : 338
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 22, y: 12)
                    .padding(.top, 6)

                    // Aspect & Theme Selector
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Ukuran", selection: $aspect) {
                            ForEach(LyricStoryAspect.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LyricStoryTheme.allCases) { item in
                                    let active = theme == item
                                    Button {
                                        Haptics.selection()
                                        theme = item
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(active ? .black : .white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(active ? Color.white : AuralysTheme.cardSurface, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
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
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Poster & Story Lirik")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.medium()
                        exportAndShare()
                    } label: {
                        Label("Bagikan", systemImage: "square.and.arrow.up")
                            .fontWeight(.bold)
                    }
                }
            }
        }
        .task {
            if selectedLineIDs.isEmpty {
                selectedLineIDs = Set(availableLines.prefix(3).map(\.id))
            }
            if let url = track.highResArtworkURL {
                artworkImage = await ImageCacheStore.shared.image(for: url, maxPixelSize: 800)
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: [payload.image])
        }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func exportAndShare() {
        let renderView = storyCardCanvas(
            track: track,
            lines: selectedTexts,
            artwork: artworkImage,
            theme: theme,
            aspect: aspect
        )
        .frame(width: aspect.renderSize.width, height: aspect.renderSize.height)
        .clipped()

        let renderer = ImageRenderer(content: renderView)
        renderer.scale = 2.0 // Crisp 1080x1920 (9:16) or 1080x1350 (4:5) HD PNG!
        if let image = renderer.uiImage {
            sharePayload = ShareImagePayload(image: image)
        }
    }

    @ViewBuilder
    private func storyCardCanvas(
        track: Track,
        lines: [String],
        artwork: UIImage?,
        theme: LyricStoryTheme,
        aspect: LyricStoryAspect
    ) -> some View {
        let isLight = (theme == .minimalPaper)
        let textColor: Color = isLight ? Color(red: 0.08, green: 0.09, blue: 0.12) : .white
        let subColor: Color = isLight ? Color.black.opacity(0.62) : Color.white.opacity(0.74)

        ZStack {
            // Theme Background
            switch theme {
            case .liquidGlass:
                ZStack {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 42)
                            .saturation(1.8)
                            .overlay(Color.black.opacity(0.42))
                    } else {
                        LinearGradient(
                            colors: [Color(red: 0.08, green: 0.15, blue: 0.34), Color(red: 0.12, green: 0.06, blue: 0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            case .editorialVinyl:
                LinearGradient(
                    colors: [Color(red: 0.11, green: 0.10, blue: 0.12), Color(red: 0.04, green: 0.04, blue: 0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .obsidianNeon:
                LinearGradient(
                    colors: [Color(red: 0.04, green: 0.08, blue: 0.18), Color(red: 0.26, green: 0.06, blue: 0.28), Color(red: 0.05, green: 0.05, blue: 0.09)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .sunsetGradient:
                LinearGradient(
                    colors: [Color(red: 0.85, green: 0.24, blue: 0.36), Color(red: 0.44, green: 0.14, blue: 0.56), Color(red: 0.09, green: 0.08, blue: 0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .minimalPaper:
                Color(red: 0.95, green: 0.94, blue: 0.91)
            }

            // Inner Glass / Editorial Card
            VStack(alignment: .leading, spacing: 18) {
                // Header: Artwork + Song Info
                HStack(spacing: 12) {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.15))
                            .frame(width: 54, height: 54)
                            .overlay(Image(systemName: "music.note").foregroundStyle(textColor))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(textColor)
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(subColor)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                Spacer(minLength: 8)

                // Lyric Quote Lines
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, text in
                        Text(text)
                            .font(.system(size: lines.count <= 2 ? 24 : 19, weight: .bold, design: .rounded))
                            .foregroundStyle(textColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                // Watermark footer
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.caption.weight(.bold))
                        Text("AURORA MUSIC")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .tracking(1.4)
                    }
                    .foregroundStyle(subColor)
                    Spacer()
                    Text("Liquid Glass")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(subColor.opacity(0.8))
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(isLight ? Color.white.opacity(0.75) : Color.white.opacity(theme == .liquidGlass ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.28),
                        lineWidth: 1.0
                    )
            )
            .padding(aspect == .story9x16 ? 26 : 20)
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
