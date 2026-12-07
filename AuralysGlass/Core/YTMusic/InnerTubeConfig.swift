import Foundation

enum InnerTubeClientProfile: Sendable {
    case webRemix
    case ios
    case iosMusic
    case androidVR

    var baseURL: String {
        switch self {
        case .webRemix:
            return "https://music.youtube.com/youtubei/v1"
        case .ios, .iosMusic, .androidVR:
            return "https://www.youtube.com/youtubei/v1"
        }
    }

    var origin: String {
        switch self {
        case .webRemix:
            return "https://music.youtube.com"
        case .ios, .iosMusic, .androidVR:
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
        }
    }

    func clientContext(hl: String = "en", gl: String = Locale.current.region?.identifier ?? "US") -> [String: Any] {
        switch self {
        case .webRemix:
            return [
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20260401.01.00",
                "hl": hl,
                "gl": gl
            ]
        case .ios:
            return [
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
            return [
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
            return [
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
        }
    }

    func defaultHeaders(session: YTMusicSession?) -> [String: String] {
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": userAgent,
            "Origin": origin,
            "Referer": "\(origin)/",
            "Accept-Language": "en-US,en;q=0.9,id;q=0.8"
        ]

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
