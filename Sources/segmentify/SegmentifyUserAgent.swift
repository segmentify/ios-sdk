//
//  SegmentifyUserAgent.swift
//  Segmentify

import Foundation

/// The `User-Agent` header of every request the SDK sends:
///
///     SegmentifySDK/<sdkVersion> (ios; iOS <osVersion>; <model>) <appId>/<appVersion>
///
/// The backend reads the device and operating system from it (SFY-28912), so the
/// format is a contract shared with the Android and React Native SDKs.
enum SegmentifyUserAgent {
    static let headerName = "User-Agent"
    private static let unknown = "unknown"
    private static let maxModelLength = 50
    private static let maxAppIdLength = 100
    private static let maxAppVersionLength = 24
    private static let maxOsVersionLength = 16

    /// The header for this app on this device. Built once.
    static let current: String = make(
        sdkVersion: SDKVersion.value.replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression),
        osVersion: operatingSystemVersion(),
        model: hardwareModel(),
        appId: Bundle.main.bundleIdentifier,
        appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    )

    static func make(sdkVersion: String, osVersion: String, model: String?, appId: String?, appVersion: String?) -> String {
        var device = "ios; iOS \(cap(version(osVersion), maxOsVersionLength).nonEmpty ?? unknown)"
        if let model = model.map({ cap(text($0), maxModelLength) }), !model.isEmpty {
            device += "; \(model)"
        }
        var header = "SegmentifySDK/\(version(sdkVersion).nonEmpty ?? unknown) (\(device))"

        if let appId = appId.map({ cap(token($0), maxAppIdLength) }), !appId.isEmpty {
            header += " \(appId)"
            if let appVersion = appVersion.map({ cap(version($0), maxAppVersionLength) }), !appVersion.isEmpty {
                header += "/\(appVersion)"
            }
        }
        return header
    }

    static func apply(to request: inout URLRequest) {
        request.setValue(current, forHTTPHeaderField: headerName)
    }

    /// Printable ASCII without the characters that delimit the parts of the header.
    private static func text(_ value: String) -> String {
        let kept = value.unicodeScalars.filter { scalar in
            scalar.value >= 0x20 && scalar.value < 0x7F && !";()".unicodeScalars.contains(scalar)
        }
        return String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
    }

    /// `text` without spaces and slashes, for the app id, which is a single token.
    private static func token(_ value: String) -> String {
        text(value).filter { $0 != " " && $0 != "/" }
    }

    /// `text` as a single token for a version: no slashes, spaces become `_`.
    private static func version(_ value: String) -> String {
        text(value).replacingOccurrences(of: "/", with: "").replacingOccurrences(of: " +", with: "_", options: .regularExpression)
    }

    private static func cap(_ value: String, _ length: Int) -> String {
        String(value.prefix(length)).trimmingCharacters(in: .whitespaces)
    }

    /// The operating system version, for example `17.4` or `17.4.1`.
    /// `UIDevice` is main-thread only, and the header can first be built on a
    /// background queue.
    static func operatingSystemVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var text = "\(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 {
            text += ".\(version.patchVersion)"
        }
        return text
    }

    /// The hardware identifier, for example `iPhone14,2`. On the simulator,
    /// the simulated device rather than the Mac's architecture.
    static func hardwareModel() -> String {
        #if targetEnvironment(simulator)
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty {
            return simulated
        }
        #endif
        var systemInfo = utsname()
        uname(&systemInfo)
        return Mirror(reflecting: systemInfo.machine).children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else {
                return identifier
            }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
