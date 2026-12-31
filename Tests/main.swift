import Foundation

var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
    if !condition() { fatalError("FAIL: \(label)") }
    checks += 1
}
let origin = Date(timeIntervalSince1970: 1000000)
var timer = Countdown()
timer.setDuration(90)
timer.start(at: origin)
expect(timer.seconds(at: origin.addingTimeInterval(0.2)) == 90, "round up remaining fractional seconds")
expect(timer.seconds(at: origin.addingTimeInterval(30)) == 60, "elapsed time")
timer.pause(at: origin.addingTimeInterval(30.5))
expect(!timer.running && timer.seconds(at: origin.addingTimeInterval(999)) == 60, "pause freezes remaining time")
timer.start(at: origin.addingTimeInterval(100))
expect(timer.seconds(at: origin.addingTimeInterval(110)) == 50, "resume preserves fractional remainder")
expect(timer.tick(at: origin.addingTimeInterval(500)), "sleep past deadline completes timer")
expect(timer.completed && timer.seconds(at: origin.addingTimeInterval(500)) == 0, "finished state")
expect(!timer.tick(at: origin.addingTimeInterval(501)), "completion fires only once")
timer.start(at: origin.addingTimeInterval(600))
expect(timer.seconds(at: origin.addingTimeInterval(600)) == 90, "restart completed timer")
let saved = try JSONEncoder().encode(timer)
var restored = try JSONDecoder().decode(Countdown.self, from: saved)
expect(restored.seconds(at: origin.addingTimeInterval(620)) == 70, "deadline survives relaunch")
expect(restored.tick(at: origin.addingTimeInterval(800)), "expired restored timer completes")
timer.setDuration(0)
expect(timer.duration == 1, "minimum duration")
timer.setDuration(900000)
expect(timer.duration == 359999, "maximum duration")
timer.reset()
expect(!timer.running && !timer.completed && timer.remaining == timer.duration, "reset")
expect(Countdown.format(90) == "01:30", "minute format")
expect(Countdown.format(3661) == "01:01:01", "hour format")
let zh = DisplaySettings(language: .chinese, zoneID: "Asia/Shanghai", region: Locale(identifier: "zh_CN"))
let en = DisplaySettings(language: .english, zoneID: "America/New_York", region: Locale(identifier: "en_US"))
let gb = DisplaySettings(language: .english, zoneID: "Europe/London", region: Locale(identifier: "en_GB"))
let json = #"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":46,"windowDurationMins":300,"resetsAt":2000000000},"secondary":{"usedPercent":34,"windowDurationMins":10080},"planType":"plus"},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":46,"windowDurationMins":300},"secondary":{"usedPercent":34,"windowDurationMins":10080}}}}"#
let quota = try JSONDecoder().decode(QuotaResponse.self, from: Data(json.utf8))
expect(quota.buckets["codex"]?.primary?.remaining == 54, "used converted to remaining")
expect(quota.buckets["codex"]?.secondary?.remaining == 66, "weekly quota")
expect(quota.buckets["codex"]?.primary?.cycle(zh) == "5 小时", "window duration label")
let old = try JSONDecoder().decode(QuotaResponse.self, from: Data(#"{"rateLimits":{"primary":{"usedPercent":120}}}"#.utf8))
expect(old.buckets["codex"]?.primary?.remaining == 0, "legacy response and clamping")
let unknown = try JSONDecoder().decode(QuotaResponse.self, from: Data(#"{"rateLimits":null,"rateLimitsByLimitId":null}"#.utf8))
expect(unknown.buckets.isEmpty, "missing quota is not invented")
let fixtures = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: fixtures) }
func fixture(_ name: String, _ body: String) throws -> String {
    let path = fixtures.appendingPathComponent(name)
    try ("#!/bin/sh\n" + body).write(to: path, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
    return path.path
}
let fake = try fixture("quota", "read line\nprintf '%s\\n' '{\"id\":1,\"result\":{}}'\nread line\nread line\nprintf '%s\\n' '{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":{\"usedPercent\":12}}}}'\n")
let fakeResponse = try QuotaClient.fetch(custom: fake)
expect(fakeResponse.buckets["codex"]?.primary?.remaining == 88, "JSON-RPC handshake and response")
let failed = try fixture("error", "read line\nprintf '%s\\n' '{\"id\":1,\"error\":{\"message\":\"authentication required\"}}'\n")
do { _ = try QuotaClient.fetch(custom: failed); fatalError("expected auth error") }
catch { expect((error as? QuotaError)?.message(zh).contains("登录") == true, "authentication error is actionable") }
let silent = try fixture("timeout", "read line\n/bin/sleep 5\n")
let before = Date()
do { _ = try QuotaClient.fetch(custom: silent, timeout: 0.4); fatalError("expected timeout") }
catch { expect((error as? QuotaError)?.message(en).contains("timed out") == true, "hung service times out") }
expect(Date().timeIntervalSince(before) < 1.5, "timeout never blocks reader on silent subprocess")
if CommandLine.arguments.contains("--live") {
    let live = try QuotaClient.fetch()
    expect(!live.buckets.isEmpty, "live Codex connection")
    print("Live quota: " + live.buckets.keys.sorted().joined(separator: ", "))
}
print("Passed \(checks) checks")
let sample = Data(#"{"response":{"groups":[{"displayName":"Gemini Models","buckets":[{"window":"WEEKLY","remainingFraction":0.4,"resetTime":"2030-01-01T00:00:00.123Z"},{"window":"5h","remainingFraction":1}]},{"displayName":"Claude and GPT models","buckets":[{"bucketId":"weekly","remainingAmount":"65","limit":"100"},{"window":"FIVE_HOURS","remainingFraction":1}]},{"buckets":[{"window":"weekly","resetTime":"2030-01-01T00:00:00Z"},{"window":"5h","disabled":true,"remainingFraction":1}]}]}}"#.utf8)
let groups = try GravityClient.parse(sample)
expect(groups.count == 2, "ignore missing and disabled")
expect(groups[0].windows[10080]?.remaining == 40 && groups[0].windows[10080]?.resetsAt != nil, "weekly reset")
expect(groups[1].windows[10080]?.remaining == 65, "amount")
expect(groups.allSatisfy{$0.windows[300]?.remaining == 100}, "5h")
print("Total passed: \(checks)")
let instant = ISO8601DateFormatter().date(from:"2026-12-31T16:05:00Z")!
var testWindow = QuotaWindow(usedPercent:10, windowDurationMins:300, resetsAt:instant.timeIntervalSince1970)
let earlier = instant.addingTimeInterval(-60)
expect(testWindow.resetLabel(now: earlier, ui: zh) == "1月1日 00:05 重置", "new year in China")
expect(testWindow.resetLabel(now: instant, ui: zh).contains("等待刷新"), "expired window")
expect(testWindow.resetLabel(now: instant, ui: en) == "Waiting for refresh", "English expired window")
expect(testWindow.menuSummary(now: earlier, ui: zh) == "5 小时    剩余 90%    ·    1月1日 00:05 重置", "Chinese menu")
let menu = testWindow.menuSummary(now: earlier, ui: en).replacingOccurrences(of:"\u{202f}",with:" ")
expect(menu == "5h    90% left    ·    Resets Dec 31, 11:05 AM", "English resets in New York")
expect(gb.timestamp(instant) == "31 Dec, 16:05", "UK date order and 24-hour clock")
expect(gb.timestamp(instant, timeOnly: true) == "16:05", "refresh timestamps use the chosen zone")
testWindow.usedPercent = 99.9
expect(testWindow.menuSummary(now: earlier, ui: en).contains("<1% left"), "nonzero menu quota")
testWindow.resetsAt = nil
expect(testWindow.menuSummary(now: instant, ui: zh).contains("暂未提供"), "missing reset in Chinese")
expect(testWindow.menuSummary(now: instant, ui: en).contains("Reset time unavailable"), "missing reset in English")
let beforeDST = ISO8601DateFormatter().date(from:"2027-03-14T06:59:00Z")!
expect(en.timestamp(beforeDST, timeOnly: true).hasPrefix("1:59"), "before daylight saving")
expect(en.timestamp(beforeDST.addingTimeInterval(60), timeOnly: true).hasPrefix("3:00"), "daylight saving transition")
expect(AppLanguage.system.usesChinese(preferred: ["zh-Hans-CN"]), "system Chinese")
expect(!AppLanguage.system.usesChinese(preferred: ["en-GB", "zh-Hans"]), "system English")
expect(!AppLanguage.system.usesChinese(preferred: ["de-DE"]), "other languages default to English")
expect(!AppLanguage.english.usesChinese(preferred: ["zh-Hans"]), "manual English")
expect(AppLanguage.chinese.usesChinese(preferred: ["en"]), "manual Chinese")
let suite = "MomentQuota.tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let automatic = DisplaySettings(defaults: defaults)
expect(automatic.language == .system && automatic.zone == .autoupdatingCurrent, "fresh install follows system")
en.save(to: defaults)
let restoredUI = DisplaySettings(defaults: defaults)
expect(restoredUI.language == .english && restoredUI.zone.identifier == "America/New_York", "preferences persist")
defaults.set("Invalid/Zone", forKey: "timeZoneID")
expect(DisplaySettings(defaults: defaults).zone == .autoupdatingCurrent, "unknown zone uses local time")
print("All passed: \(checks) checks")
