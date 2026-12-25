import Foundation
import os
import WebKit

private let mediaLogger = Logger(
    subsystem: "net.wizard-limit.polyphony",
    category: "media"
)

/// 音声・カメラのキャプチャ許可を要求した画面。ログの区別にだけ使う。
enum MediaCaptureSurface: String, Equatable, Sendable {
    case account
    case browser
    case popup
}

/// ページが要求したキャプチャの種別。
enum MediaCaptureKind: String, Equatable, Sendable {
    case microphone
    case camera
    case cameraAndMicrophone = "cameraAndMicrophone"
    case unsupported

    init(_ type: WKMediaCaptureType) {
        switch type {
        case .microphone:
            self = .microphone
        case .camera:
            self = .camera
        case .cameraAndMicrophone:
            self = .cameraAndMicrophone
        @unknown default:
            self = .unsupported
        }
    }
}

/// 許可しなかった理由。ログにだけ使う。
enum MediaCaptureDenyReason: String, Equatable, Sendable {
    case unsupportedSurface = "unsupported_surface"
    case unsupportedType = "unsupported_type"
    case missingOrigin = "missing_origin"
    case nonHTTPSOrigin = "non_https_origin"
    case notMuseOrigin = "not_muse_origin"
}

/// `getUserMedia` の許可判定結果。
enum MediaCaptureOutcome: Equatable, Sendable {
    case allowed
    case denied(MediaCaptureDenyReason)

    var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }

    var reason: String {
        switch self {
        case .allowed:
            return "allowed"
        case .denied(let reason):
            return reason.rawValue
        }
    }
}

/// Muse の音声通話に必要な範囲だけマイクを許可する判定。
///
/// 対象は Muse アカウントタブと Muse アカウントのポップアップに限る。
/// 許可するのは `https` の `muse.ai`（およびサブドメイン）からの音声要求だけで、
/// ブラウザタブ、カメラ、第三者の iframe、その他のオリジンは拒否する。
enum MediaCapturePolicy {
    static let allowedHostSuffix = "muse.ai"

    static func evaluate(
        surface: MediaCaptureSurface,
        originProtocol: String?,
        originHost: String?,
        kind: MediaCaptureKind
    ) -> MediaCaptureOutcome {
        guard surface == .account || surface == .popup else {
            return .denied(.unsupportedSurface)
        }

        guard kind == .microphone else {
            return .denied(.unsupportedType)
        }

        let scheme = originProtocol?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        let host = originHost?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        guard !scheme.isEmpty, !host.isEmpty else {
            return .denied(.missingOrigin)
        }

        guard scheme == "https" else {
            return .denied(.nonHTTPSOrigin)
        }

        guard host == allowedHostSuffix || host.hasSuffix("." + allowedHostSuffix) else {
            return .denied(.notMuseOrigin)
        }

        return .allowed
    }

    /// 判定結果を `media` カテゴリへ記録する。URL 全体やクエリは記録せず、
    /// 要求元のホスト名までに留める。
    static func log(
        surface: MediaCaptureSurface,
        originHost: String?,
        kind: MediaCaptureKind,
        outcome: MediaCaptureOutcome
    ) {
        let trimmedHost = originHost?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let host = (trimmedHost?.isEmpty == false) ? trimmedHost ?? "-" : "-"
        mediaLogger.info(
            "media_capture surface=\(surface.rawValue, privacy: .public) type=\(kind.rawValue, privacy: .public) decision=\(outcome.isAllowed ? "allow" : "deny", privacy: .public) reason=\(outcome.reason, privacy: .public) host=\(host, privacy: .public)"
        )
    }
}

extension MediaCaptureOutcome {
    /// 許可対象の要求は WebKit の確認ダイアログを経ずに許可し、それ以外は明示的に拒否する。
    /// 最終的な OS のマイク権限（TCC）は OS のダイアログでユーザーが決める。
    var permissionDecision: WKPermissionDecision {
        switch self {
        case .allowed:
            return .grant
        case .denied:
            return .deny
        }
    }
}
