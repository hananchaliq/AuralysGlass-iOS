import SwiftUI

/// Auvalys-inspired Synchronized Guitar Chords View inside Full Player:
/// - Chords aligned right above singing lyrics with live sync scrolling
/// - Interactive Transpose (`-6 ... +6`), Capo (`0 ... 7`), and 1-Tap Easy Key `C` toggle
/// - Tap any chord pill to inspect its 6-string visual fretboard fingering diagram!
struct GuitarChordsView: View {
    let track: Track

    @Environment(AudioPlayerEngine.self) private var player

    @State private var transposeSemitones: Int = 0
    @State private var capoFret: Int = 0
    @State private var selectedDiagramChord: String? = nil

    private var chart: SongChordChart {
        GuitarChordService.generateChart(for: track, lyrics: player.currentLyrics)
    }

    /// Net shift applied to chord symbols shown to the guitarist (`transpose - capo`)
    private var netDisplayShift: Int {
        transposeSemitones - capoFret
    }

    private var activeLineID: Int? {
        guard player.currentLyrics?.isSynced == true else { return nil }
        let now = player.currentTime + 0.15 + player.lyricsTimingOffsetSeconds
        var matched: Int?
        for line in chart.lines {
            if let t = line.timeSeconds, t <= now {
                matched = line.id
            } else {
                break
            }
        }
        return matched
    }

    var body: some View {
        VStack(spacing: 10) {
            // Auvalys Chord Toolbar: Key / Easy C / Transpose / Capo
            chordControlsBar
                .padding(.horizontal, 20)

            // Interactive Fretboard Drawer when user taps any chord pill
            if let chordName = selectedDiagramChord {
                let diagram = GuitarChordService.diagram(for: chordName)
                HStack(spacing: 16) {
                    GuitarFretboardDiagramView(diagram: diagram)
                        .frame(width: 112, height: 116)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Kunci \(diagram.symbol)")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                        Text(capoFret > 0 ? "Bentuk jari (Capo Fret \(capoFret))" : "Posisi standar (Tanpa Capo)")
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.accentCyan)
                        Text("Senar: E A D G B e")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AuralysTheme.textSecondary)
                        Text(diagram.frets.map { $0 < 0 ? "X" : "\($0)" }.joined(separator: " "))
                            .font(.caption.monospaced().weight(.bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Spacer()
                    Button {
                        withAnimation(AuralysTheme.glassSpring) {
                            selectedDiagramChord = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .liquidGlass(.rounded(18))
                .padding(.horizontal, 20)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Synchronized Lyrics + Aligned Guitar Chords
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(chart.lines) { line in
                            let isSynced = player.currentLyrics?.isSynced == true
                            let isActive = isSynced ? (line.id == activeLineID) : true

                            VStack(alignment: .leading, spacing: 6) {
                                // Chord badges row above the full unobstructed lyric line (no cramped columns!)
                                HStack(spacing: 10) {
                                    ForEach(line.segments) { seg in
                                        if let rawChord = seg.chord {
                                            let shown = GuitarChordService.transpose(chord: rawChord, semitones: netDisplayShift)
                                            Button {
                                                Haptics.selection()
                                                withAnimation(AuralysTheme.glassSpring) {
                                                    selectedDiagramChord = (selectedDiagramChord == shown) ? nil : shown
                                                }
                                            } label: {
                                                Text(shown)
                                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isActive ? .black : AuralysTheme.accentCyan)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 3.5)
                                                    .background(
                                                        isActive ? AuralysTheme.accentCyan : Color.white.opacity(0.12),
                                                        in: Capsule()
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }

                                Text(line.segments.map(\.words).joined())
                                    .font(.system(
                                        size: isActive ? 20 : 17,
                                        weight: isActive ? .bold : .medium,
                                        design: .rounded
                                    ))
                                    .foregroundStyle(isActive ? .white : Color.white.opacity(0.46))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let t = line.timeSeconds {
                                    Haptics.light()
                                    player.seek(to: max(0, t - player.lyricsTimingOffsetSeconds), forceResume: true)
                                }
                            }
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 24)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.08),
                            .init(color: .black, location: 0.90),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onChange(of: activeLineID) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    private var chordControlsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Detected Key Badge
                let shownKey = GuitarChordService.transpose(chord: chart.detectedKey, semitones: netDisplayShift)
                Label("Nada: \(shownKey)", systemImage: "guitars.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .liquidGlass(.capsule)

                // Transpose - / +
                HStack(spacing: 6) {
                    Button {
                        Haptics.selection()
                        transposeSemitones = max(-6, transposeSemitones - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.caption2.weight(.bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)

                    Text("Transpos \(transposeSemitones >= 0 ? "+\(transposeSemitones)" : "\(transposeSemitones)")")
                        .font(.caption.monospacedDigit().weight(.semibold))

                    Button {
                        Haptics.selection()
                        transposeSemitones = min(6, transposeSemitones + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption2.weight(.bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .liquidGlass(.capsule)

                // Capo Cycle (0...7)
                Button {
                    Haptics.selection()
                    capoFret = (capoFret + 1) % 8
                } label: {
                    Text(capoFret == 0 ? "Capo: Off" : "Capo Fret \(capoFret)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(capoFret > 0 ? .black : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(capoFret > 0 ? AuralysTheme.accentCyan : Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                // 1-Tap Easy Key C / G (Auvalys signature shortcut — works for ALL 12 keys!)
                Button {
                    Haptics.medium()
                    let easy = GuitarChordService.recommendedEasySetting(forKey: chart.detectedKey, isMinor: chart.isMinorKey)
                    capoFret = easy.capo
                    transposeSemitones = easy.transpose
                } label: {
                    Text("Kunci Mudah")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .liquidGlass(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Crisp SwiftUI Canvas 6-string × 4-fret Guitar Fingering Diagram
struct GuitarFretboardDiagramView: View {
    let diagram: GuitarChordDiagram

    var body: some View {
        Canvas { ctx, size in
            let leftPad: CGFloat = 16
            let rightPad: CGFloat = 12
            let topPad: CGFloat = 20
            let botPad: CGFloat = 10
            let w = size.width - leftPad - rightPad
            let h = size.height - topPad - botPad
            let stringGap = w / 5.0
            let fretGap = h / 4.0

            // Nut or fret label
            if diagram.baseFret == 1 {
                var nut = Path()
                nut.move(to: CGPoint(x: leftPad, y: topPad))
                nut.addLine(to: CGPoint(x: leftPad + w, y: topPad))
                ctx.stroke(nut, with: .color(.white.opacity(0.92)), lineWidth: 3.0)
            } else {
                ctx.draw(
                    Text("\(diagram.baseFret)fr").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.7)),
                    at: CGPoint(x: 8, y: topPad + fretGap * 0.5)
                )
            }

            // 5 horizontal fret lines
            for f in 0...4 {
                let y = topPad + CGFloat(f) * fretGap
                var line = Path()
                line.move(to: CGPoint(x: leftPad, y: y))
                line.addLine(to: CGPoint(x: leftPad + w, y: y))
                ctx.stroke(line, with: .color(.white.opacity(0.28)), lineWidth: 1.0)
            }

            // 6 vertical guitar strings
            for s in 0..<6 {
                let x = leftPad + CGFloat(s) * stringGap
                var line = Path()
                line.move(to: CGPoint(x: x, y: topPad))
                line.addLine(to: CGPoint(x: x, y: topPad + h))
                ctx.stroke(line, with: .color(.white.opacity(0.42)), lineWidth: CGFloat(1.6 - Double(s) * 0.14))
            }

            // Barre bar if applicable
            if let barre = diagram.barreFret {
                let relFret = barre - diagram.baseFret + 1
                if (1...4).contains(relFret) {
                    let y = topPad + (CGFloat(relFret) - 0.5) * fretGap
                    let firstString = diagram.frets.firstIndex(where: { $0 >= barre }) ?? 0
                    let x0 = leftPad + CGFloat(firstString) * stringGap
                    let x1 = leftPad + w
                    let barreRect = CGRect(x: x0 - 4, y: y - 5, width: (x1 - x0) + 8, height: 10)
                    ctx.fill(Path(roundedRect: barreRect, cornerRadius: 5), with: .color(AuralysTheme.accentCyan.opacity(0.85)))
                }
            }

            // Dots, open circles, and muted X markers
            for (s, fret) in diagram.frets.prefix(6).enumerated() {
                let x = leftPad + CGFloat(s) * stringGap
                if fret < 0 {
                    ctx.draw(
                        Text("×").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.5)),
                        at: CGPoint(x: x, y: topPad - 10)
                    )
                } else if fret == 0 {
                    let circle = Path(ellipseIn: CGRect(x: x - 3.5, y: topPad - 13.5, width: 7, height: 7))
                    ctx.stroke(circle, with: .color(AuralysTheme.accentCyan), lineWidth: 1.3)
                } else {
                    let rel = fret - diagram.baseFret + 1
                    if (1...4).contains(rel) {
                        let y = topPad + (CGFloat(rel) - 0.5) * fretGap
                        let dot = Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10))
                        ctx.fill(dot, with: .color(.white))
                    }
                }
            }
        }
    }
}
