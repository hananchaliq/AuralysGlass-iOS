import Foundation

enum InnerTubeClientProfile: Sendable {
    case webRemix
    case ios
    case iosMusic
    case androidVR
    case tvEmbedded

    var baseURL: String {
        switch self {
        case .webRemix:
            return "https://music.youtube.com/youtubei/v1"
        case .ios, .iosMusic, .androidVR, .tvEmbedded:
            return "https://www.youtube.com/youtubei/v1"
        }
    }

    var origin: String {
        switch self {
        case .webRemix:
            return "https://music.youtube.com"
        case .ios, .iosMusic, .androidVR, .tvEmbedded:
            return "https://www.youtube.com"
        }
    }

    var userAgent: String {
        switch self {
        case .webRemix:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
        case .ios:
            return "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_1 like Mac OS X)"
        case .iosMusic:
            return "com.google.ios.youtubemusic/8.05.2 (iPhone16,2; U; CPU iOS 18_3_1 like Mac OS X)"
        case .androidVR:
            return "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        case .tvEmbedded:
            return "Mozilla/5.0 (PlayStation; PlayStation 4/12.02) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.4 Safari/605.1.15"
        }
    }

    func clientContext(
        hl: String = "id",
        gl: String = Locale.current.region?.identifier ?? "ID",
        visitorData: String? = nil
    ) -> [String: Any] {
        var dict: [String: Any]
        switch self {
        case .webRemix:
            dict = [
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20260401.01.00",
                "hl": hl,
                "gl": gl
            ]
        case .ios:
            dict = [
                "clientName": "IOS",
                "clientVersion": "20.10.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iOS",
                "osVersion": "18.3.1.22D72",
                "hl": hl,
                "gl": gl
            ]
        case .iosMusic:
            dict = [
                "clientName": "IOS_MUSIC",
                "clientVersion": "8.05.2",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iOS",
                "osVersion": "18.3.1.22D72",
                "hl": hl,
                "gl": gl
            ]
        case .androidVR:
            dict = [
                "clientName": "ANDROID_VR",
                "clientVersion": "1.61.48",
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32,
                "hl": hl,
                "gl": gl
            ]
        case .tvEmbedded:
            dict = [
                "clientName": "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
                "clientVersion": "2.0",
                "hl": hl,
                "gl": gl
            ]
        }
        if let visitorData, !visitorData.isEmpty {
            dict["visitorData"] = visitorData
        }
        return dict
    }

    func defaultHeaders(session: YTMusicSession?, visitorData: String? = nil) -> [String: String] {
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": userAgent,
            "Origin": origin,
            "Referer": "\(origin)/",
            "Accept-Language": "id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7"
        ]

        if let visitorData, !visitorData.isEmpty {
            headers["X-Goog-Visitor-Id"] = visitorData
        }

        if let session, let sapisid = session.sapisid {
            headers["Authorization"] = SAPISIDHasher.authorizationHeader(
                sapisid: sapisid,
                origin: origin
            )
            headers["Cookie"] = session.cookieHeaderValue
            headers["X-Goog-AuthUser"] = "0"
            headers["X-Origin"] = origin
        }

        return headers
    }
}
