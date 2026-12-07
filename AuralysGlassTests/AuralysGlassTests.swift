import XCTest
@testable import Aurora

final class AuroraTests: XCTestCase {

    func testSAPISIDHashMatchesDeterministicSHA1() {
        let header = SAPISIDHasher.authorizationHeader(
            sapisid: "TEST_SAPISID_VALUE",
            origin: "https://music.youtube.com",
            timestamp: 1_700_000_000
        )
        XCTAssertTrue(header.hasPrefix("SAPISIDHASH 1700000000_"))
        let hexPart = header.replacingOccurrences(of: "SAPISIDHASH 1700000000_", with: "")
        XCTAssertEqual(hexPart.count, 40)
    }

    func testLRCParserParsesSyncedTimestampsAndMultiTags() {
        let sample = """
        [00:12.50]I didn't want to be the one to forget
        [00:16.250]I thought of everything I'd never regret
        [00:20.00][01:05.50]And we will never be alone again
        """

        let lines = LRCParser.parse(sample)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0].timeSeconds ?? -1, 12.5, accuracy: 0.01)
        XCTAssertEqual(lines[1].timeSeconds ?? -1, 16.25, accuracy: 0.01)
        XCTAssertEqual(lines[2].timeSeconds ?? -1, 20.0, accuracy: 0.01)
        XCTAssertEqual(lines[3].timeSeconds ?? -1, 65.5, accuracy: 0.01)
        XCTAssertEqual(lines[3].text, "And we will never be alone again")
    }

    func testSponsorBlockParserExtractsNonMusicSegments() {
        let json = """
        [
          {
            "videoID": "khnokW3Mw24",
            "segments": [
              { "category": "music_offtopic", "segment": [0.0, 14.5] },
              { "category": "sponsor", "segment": [120.0, 145.0] }
            ]
          }
        ]
        """.data(using: .utf8)!

        let segs = SponsorBlockService.parseSegments(from: json, videoId: "khnokW3Mw24")
        XCTAssertEqual(segs.count, 2)
        XCTAssertEqual(segs[0].startSeconds, 0.0, accuracy: 0.01)
        XCTAssertEqual(segs[0].endSeconds, 14.5, accuracy: 0.01)
        XCTAssertEqual(segs[1].category, "sponsor")
    }

    func testListeningStreakComputation() {
        let cal = Calendar(identifier: .gregorian)
        let today = Date()
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: today)!

        let days: Set<String> = [
            ListeningStatsManager.dayKey(for: today),
            ListeningStatsManager.dayKey(for: yesterday),
            ListeningStatsManager.dayKey(for: twoDaysAgo)
        ]

        let result = ListeningStatsManager.computeStreak(activeDays: days, today: today)
        XCTAssertEqual(result.days, 3)
        XCTAssertTrue(result.listenedToday)
    }

    func testAudioStreamSelectorPrefersAVPlayerNativeMP4() {
        let candidates = [
            AudioStreamSelector.AdaptiveFormatCandidate(
                itag: 251,
                url: URL(string: "https://example.com/opus")!,
                mimeType: "audio/webm; codecs=\"opus\"",
                bitrate: 165_000
            ),
            AudioStreamSelector.AdaptiveFormatCandidate(
                itag: 139,
                url: URL(string: "https://example.com/heaac")!,
                mimeType: "audio/mp4; codecs=\"mp4a.40.5\"",
                bitrate: 50_600
            ),
            AudioStreamSelector.AdaptiveFormatCandidate(
                itag: 140,
                url: URL(string: "https://example.com/aac128")!,
                mimeType: "audio/mp4; codecs=\"mp4a.40.2\"",
                bitrate: 131_300
            )
        ]

        let high = AudioStreamSelector.selectBestCandidate(from: candidates, quality: .high)
        XCTAssertEqual(high?.itag, 140)

        let saver = AudioStreamSelector.selectBestCandidate(from: candidates, quality: .dataSaver)
        XCTAssertEqual(saver?.itag, 139)
    }

    func testInnerTubeSearchParserExtractsTrack() {
        let sampleJSON: [String: Any] = [
            "contents": [
                "tabbedSearchResultsRenderer": [
                    "tabs": [[
                        "tabRenderer": [
                            "content": [
                                "sectionListRenderer": [
                                    "contents": [[
                                        "musicShelfRenderer": [
                                            "contents": [[
                                                "musicResponsiveListItemRenderer": [
                                                    "playlistItemData": ["videoId": "khnokW3Mw24"],
                                                    "flexColumns": [
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Instant Crush"]]]]],
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Daft Punk"], ["text": " • "], ["text": "5:37"]]]]]
                                                    ]
                                                ]
                                            ]]
                                        ]
                                    ]]
                                ]
                            ]
                        ]
                    ]]
                ]
            ]
        ]

        let result = InnerTubeParser.parseSearchResults(from: sampleJSON)
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertEqual(result.tracks[0].id, "khnokW3Mw24")
        XCTAssertEqual(result.tracks[0].title, "Instant Crush")
        XCTAssertEqual(result.tracks[0].artist, "Daft Punk")
        XCTAssertEqual(result.tracks[0].durationSeconds, 337)
    }
}
