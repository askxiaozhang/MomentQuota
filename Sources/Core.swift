import Foundation
import Darwin

struct Countdown: Codable {
    var duration: TimeInterval = 25 * 60
    var remaining: TimeInterval = 25 * 60
    var deadline: Date?
    var completed = false

    var running: Bool { deadline != nil }
    func seconds(at now: Date = Date()) -> Int {
        max(0, Int(ceil(deadline.map { $0.timeIntervalSince(now) } ?? remaining)))
    }
    mutating func start(at now: Date = Date()) {
        if completed || remaining <= 0 { remaining = duration; completed = false }
        deadline = now.addingTimeInterval(remaining)
    }
    mutating func pause(at now: Date = Date()) {
        remaining = max(0, deadline?.timeIntervalSince(now) ?? remaining)
        deadline = nil
    }
    mutating func reset() { remaining = duration; deadline = nil; completed = false }
    mutating func setDuration(_ value: TimeInterval) {
        duration = min(359999, max(1, value)); reset()
    }
    @discardableResult mutating func tick(at now: Date = Date()) -> Bool {
        guard let deadline, deadline <= now else { return false }
        remaining = 0; self.deadline = nil; completed = true
        return true
    }
    static func format(_ seconds: Int) -> String {
        if seconds >= 3600 { return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

enum AppLanguage: String {
    case system, english, chinese

    func usesChinese(preferred: [String] = Locale.preferredLanguages) -> Bool {
        switch self {
        case .system: return preferred.first?.lowercased().hasPrefix("zh") == true
        case .english: return false
        case .chinese: return true
        }
    }
}

struct DisplaySettings {
    var language: AppLanguage = .system
    var zoneID = ""
    var region: Locale = .autoupdatingCurrent

    init(language: AppLanguage = .system, zoneID: String = "", region: Locale = .autoupdatingCurrent) {
        self.language = language
        self.zoneID = TimeZone(identifier: zoneID) == nil ? "" : zoneID
        self.region = region
    }

    init(defaults: UserDefaults) {
        self.init(language: AppLanguage(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "") ?? .system,
                  zoneID: defaults.string(forKey: "timeZoneID") ?? "")
    }

    func save(to defaults: UserDefaults) {
        defaults.set(language.rawValue, forKey: "interfaceLanguage")
        defaults.set(zoneID, forKey: "timeZoneID")
    }

    func text(_ english: String, _ chinese: String) -> String {
        language.usesChinese() ? chinese : english
    }

    var zone: TimeZone { TimeZone(identifier: zoneID) ?? .autoupdatingCurrent }
    var zoneName: String {
        if zoneID.isEmpty { return text("Local Time", "本地时间") }
        return String(zoneID.split(separator: "/").last ?? "").replacingOccurrences(of: "_", with: " ")
    }

    // Keep the system region and clock preference when overriding the UI language.
    var locale: Locale {
        let code = text("en", "zh")
        if region.language.languageCode?.identifier == code { return region }
        var parts = Locale.Components(locale: region)
        parts.languageComponents = Locale.Language.Components(identifier: code)
        parts.languageComponents.region = region.region
        parts.hourCycle = region.hourCycle
        return Locale(components: parts)
    }

    func timestamp(_ date: Date, timeOnly: Bool = false) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: zone)
        let time = date.formatted(style.hour().minute())
        if timeOnly { return time }
        return date.formatted(style.month(.abbreviated).day()) + text(", ", " ") + time
    }
}

struct QuotaWindow: Codable {
    var usedPercent: Double
    var windowDurationMins: Int?
    var resetsAt: Double?
    var remaining: Double { max(0, min(100, 100 - usedPercent)) }
    func cycle(_ ui: DisplaySettings) -> String {
        guard let mins = windowDurationMins else { return ui.text("Current", "当前周期") }
        if mins == 10080 { return ui.text("Weekly", "每周") }
        if mins >= 1440 && mins % 1440 == 0 { return ui.text("\(mins / 1440)d", "\(mins / 1440) 天") }
        if mins >= 60 && mins % 60 == 0 { return ui.text("\(mins / 60)h", "\(mins / 60) 小时") }
        return ui.text("\(mins) min", "\(mins) 分钟")
    }

    func amount(_ ui: DisplaySettings) -> String {
        let value = remaining > 0 && remaining < 1 ? "<1%" : "\(Int(remaining.rounded()))%"
        return ui.text("\(value) left", "剩余 \(value)")
    }

    func resetLabel(now: Date, ui: DisplaySettings) -> String {
        guard let reset = resetsAt else { return ui.text("Reset time unavailable", "暂未提供重置时间") }
        guard reset > now.timeIntervalSince1970 else { return ui.text("Waiting for refresh", "已到重置时间，等待刷新") }
        let stamp = ui.timestamp(Date(timeIntervalSince1970: reset))
        return ui.text("Resets \(stamp)", "\(stamp) 重置")
    }

    func menuSummary(now: Date, ui: DisplaySettings) -> String {
        "\(cycle(ui))    \(amount(ui))    ·    \(resetLabel(now: now, ui: ui))"
    }
}

struct QuotaBucket: Codable {
    var limitId: String?
    var limitName: String?
    var primary: QuotaWindow?
    var secondary: QuotaWindow?
    var planType: String?
}

struct QuotaResponse: Decodable {
    var rateLimits: QuotaBucket?
    var rateLimitsByLimitId: [String: QuotaBucket]?
    var buckets: [String: QuotaBucket] {
        if let all = rateLimitsByLimitId, !all.isEmpty { return all }
        if let one = rateLimits { return [one.limitId ?? "codex": one] }
        return [:]
    }
}

enum QuotaError: LocalizedError {
    case missingCLI, timeout, service(String), invalidResponse
    var errorDescription: String? { message(DisplaySettings(defaults: .standard)) }

    func message(_ ui: DisplaySettings) -> String {
        switch self {
        case .missingCLI: return ui.text("Choose the Codex executable in Settings.", "未找到 Codex。请在设置中选择 Codex 程序。")
        case .timeout: return ui.text("Request timed out. Check your connection and refresh.", "额度读取超时，请检查网络后刷新。")
        case .service(let message):
            if message.lowercased().contains("auth") || message.lowercased().contains("login") { return ui.text("Sign in to ChatGPT in Codex, then refresh.", "请先在 Codex 中登录 ChatGPT 账户，再刷新额度。") }
            return ui.text("Quota unavailable: ", "额度暂不可用：") + String(message.prefix(180))
        case .invalidResponse: return ui.text("No quota data from Codex. Try again later.", "Codex 未返回可用额度，请稍后刷新。")
        }
    }
}

enum QuotaClient {
    static func executable(custom: String = "") -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [custom, home + "/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex", "/Applications/ChatGPT.app/Contents/Resources/codex"]
        return paths.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
    }

    // Account-only JSON-RPC: never creates a chat or requests a model turn.
    static func fetch(custom: String = "", timeout: TimeInterval = 25) throws -> QuotaResponse {
        guard let path = executable(custom: custom) else { throw QuotaError.missingCLI }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["app-server"]
        process.standardInput = input; process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = home + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = env
        try process.run()
        let started = Date()
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning {
                process.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
            try? output.fileHandleForReading.close()
        }
        func send(_ value: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: value)
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
        }
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "desktop_reminder", "title": "MomentQuota", "version": "1.0.0"]]])
        var pending = Data()
        while Date().timeIntervalSince(started) < timeout {
            var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let wait = min(250, max(1, Int((timeout - Date().timeIntervalSince(started)) * 1000)))
            let ready = poll(&descriptor, 1, Int32(wait))
            if ready == 0 { continue }
            if ready < 0 { if errno == EINTR { continue }; break }
            var bytes = [UInt8](repeating: 0, count: 65536)
            let count = Darwin.read(descriptor.fd, &bytes, bytes.count)
            if count <= 0 { break }
            pending.append(contentsOf: bytes.prefix(count))
            guard pending.count < 4_000_000 else { throw QuotaError.invalidResponse }
            while let end = pending.firstIndex(of: 10) {
                let line = pending.subdata(in: 0..<end)
                pending.removeSubrange(0...end)
                guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let id = object["id"] as? Int else { continue }
                if let error = object["error"] as? [String: Any] { throw QuotaError.service(error["message"] as? String ?? "Request failed") }
                if id == 1 {
                    try send(["method": "initialized"])
                    try send(["id": 2, "method": "account/rateLimits/read"])
                } else if id == 2, let result = object["result"] {
                    let response = try JSONDecoder().decode(QuotaResponse.self, from: JSONSerialization.data(withJSONObject: result))
                    guard !response.buckets.isEmpty else { throw QuotaError.invalidResponse }
                    return response
                }
            }
        }
        if Date().timeIntervalSince(started) >= timeout - 0.5 { throw QuotaError.timeout }
        throw QuotaError.invalidResponse
    }
}

struct GravityGroup {
    var name: String
    var windows: [Int: QuotaWindow]
}

final class GravityClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    typealias Object = [String:Any]
    static func parse(_ data: Data) throws -> [GravityGroup] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let groups = ((root["response"] as? Object) ?? root)["groups"] as? [Object] else { return [] }
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        var result = [GravityGroup]()
        for g in groups {
            let title = (g["displayName"] ?? g["name"] ?? g["groupId"]) as? String ?? ""
            var windows = [Int:QuotaWindow]()
            for b in g["buckets"] as? [Object] ?? [] {
                if b["disabled"] as? Bool == true { continue }
                let key = ["window","bucketId","id"].compactMap { b[$0] as? String }.joined().lowercased()
                let minutes: Int
                if key.contains("week") || key.contains("7d") { minutes = 10080 }
                else if key.contains("5h") || key.contains("hour") || key.contains("18000s") { minutes = 300 }
                else { continue }
                func number(_ value: Any?) -> Double? {
                    guard let value, CFGetTypeID(value as CFTypeRef) != CFBooleanGetTypeID() else { return nil }
                    return Double(String(describing:value))
                }
                var fraction = number(b["remainingFraction"] ?? b["remaining_fraction"] ?? b["fraction"])
                if fraction == nil, let amount = number(b["remainingAmount"] ?? b["remaining_amount"] ?? b["remaining"]) {
                    if amount == 0 { fraction = 0 }
                    else if let limit = number(b["limit"] ?? b["totalAmount"] ?? b["total"]), limit > 0 { fraction = amount / limit }
                }
                guard let f = fraction, (0...1).contains(f) else { continue }
                let raw = (b["resetTime"] ?? b["reset_time"]) as? String ?? ""
                let reset = (precise.date(from: raw) ?? standard.date(from: raw))?.timeIntervalSince1970
                let w = QuotaWindow(usedPercent: (1-f)*100, windowDurationMins: minutes, resetsAt: reset)
                if w.remaining < (windows[minutes]?.remaining ?? 101) { windows[minutes] = w }
            }
            if !windows.isEmpty { result.append(GravityGroup(name:title, windows:windows)) }
        }
        return result
    }
    static func fetch() async -> [GravityGroup] {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/daemon")
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func stamp(_ file: URL) -> Date { (try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration:config,delegate:GravityClient(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        for file in files.filter({$0.lastPathComponent.hasPrefix("hub_") && $0.pathExtension == "json"}).sorted(by:{stamp($0)>stamp($1)}).prefix(4) {
            guard let data = try? Data(contentsOf:file), let info = try? JSONSerialization.jsonObject(with:data) as? Object,
                  let port = info["httpPort"] as? Int, (1...65535).contains(port),
                  let token = info["csrfToken"] as? String, !token.isEmpty else { continue }
            var request = URLRequest(url:URL(string:"http://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary")!)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.setValue("1",forHTTPHeaderField:"Connect-Protocol-Version")
            request.setValue(token,forHTTPHeaderField:"x-codeium-csrf-token")
            if let (body,response) = try? await session.data(for:request), (response as? HTTPURLResponse)?.statusCode == 200,
               let groups = try? parse(body), !groups.isEmpty { return groups }
        }
        return []
    }
}
