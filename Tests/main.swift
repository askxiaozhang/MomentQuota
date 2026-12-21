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
let json = #"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":46,"windowDurationMins":300,"resetsAt":2000000000},"secondary":{"usedPercent":34,"windowDurationMins":10080},"planType":"plus"},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":46,"windowDurationMins":300},"secondary":{"usedPercent":34,"windowDurationMins":10080}}}}"#
let quota = try JSONDecoder().decode(QuotaResponse.self, from: Data(json.utf8))
expect(quota.buckets["codex"]?.primary?.remaining == 54, "used converted to remaining")
expect(quota.buckets["codex"]?.secondary?.remaining == 66, "weekly quota")
expect(quota.buckets["codex"]?.primary?.label == "5 小时额度", "window duration label")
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
catch { expect(error.localizedDescription.contains("登录"), "authentication error is actionable") }
let silent = try fixture("timeout", "read line\n/bin/sleep 5\n")
let before = Date()
do { _ = try QuotaClient.fetch(custom: silent, timeout: 0.4); fatalError("expected timeout") }
catch { expect(error.localizedDescription.contains("超时"), "hung service times out") }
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
expect(testWindow.beijingReset(now:instant.addingTimeInterval(-60)) == "预计北京时间 1月1日 00:05 重置","Beijing next year")
expect(testWindow.beijingReset(now:instant).contains("等待刷新"),"expired window")
testWindow.resetsAt = nil
expect(testWindow.beijingReset(now:instant).contains("暂未提供"),"no estimated reset")
print("All passed: \(checks)")
testWindow.resetsAt = instant.timeIntervalSince1970
expect(testWindow.menuSummary(now:instant.addingTimeInterval(-60)) == "5 小时    剩余 90%    ·    1月1日 00:05 重置","menu reset uses Beijing")
testWindow.usedPercent = 99.9
expect(testWindow.menuSummary(now:instant).contains("<1%"),"nonzero menu quota")
testWindow.resetsAt = nil
expect(testWindow.menuSummary(now:instant).contains("暂未提供"),"no reset in menu")
print("Menu included: \(checks)")
