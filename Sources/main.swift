import ServiceManagement
import AppKit
import SwiftUI
import UserNotifications

let mint = Color(red: 0.63, green: 0.93, blue: 0.75)
let ink = Color(red: 0.075, green: 0.10, blue: 0.095)
let muted = Color(red: 0.57, green: 0.64, blue: 0.60)

final class ReminderModel: ObservableObject {
    @Published var countdown: Countdown
    @Published var now = Date()
    @Published var buckets: [String: QuotaBucket] = [:]
    @Published var selectedBucket = "codex"
    @Published var quotaUpdated: Date?
    @Published var quotaError: String?
    @Published var durationEditor = false
    @Published var hours = 0
    @Published var minutes = 25
    @Published var editSeconds = 0
    @Published var width = 360
    @Published var height = 550
    @Published var gravity = [GravityGroup]()
    @Published var gravityBusy = false
    @Published var gravityTime: Date?
    @Published var loginStatus = ""
    func setupLogin() {
        let service = SMAppService.mainApp
        let prefs = UserDefaults.standard
        if service.status == .notRegistered && !prefs.bool(forKey: "loginConfigured13") {
            try? service.register()
        }
        if service.status == .enabled {
            prefs.set(true, forKey: "loginConfigured13")
            loginStatus = "已启用"
        } else {
            loginStatus = service.status == .requiresApproval ? "待批准" : "查看系统登录项"
        }
        prefs.set(loginStatus, forKey:"lastLoginStatus")
    }
    func refreshGravity() {
        guard !gravityBusy else { return }
        gravityBusy = true
        Task { @MainActor in
            gravity = await GravityClient.fetch()
            gravityTime = gravity.isEmpty ? nil : Date()
            gravityBusy = false
            UserDefaults.standard.set(gravity.count, forKey:"lastGravityGroupCount")
        }
    }
    @Published var refreshing = false
    @Published var settings = false
    @Published var showCountdown: Bool { didSet {
        UserDefaults.standard.set(showCountdown, forKey: "showCountdown")
        applyWindow?(); layoutChanged?()
    } }
    @Published var showReminderText: Bool { didSet { UserDefaults.standard.set(showReminderText, forKey: "showReminderText") } }
    var layoutChanged: (() -> Void)?
    @Published var pin: Bool { didSet { UserDefaults.standard.set(pin, forKey: "pinned"); applyWindow?() } }
    @Published var opacity: Double { didSet { UserDefaults.standard.set(opacity, forKey: "opacity"); applyWindow?() } }
    @Published var sound: Bool { didSet { UserDefaults.standard.set(sound, forKey: "sound") } }
    @Published var notifications: Bool { didSet { UserDefaults.standard.set(notifications, forKey: "notifications") } }
    @Published var title: String { didSet { UserDefaults.standard.set(title, forKey: "reminderTitle") } }
    @Published var cliPath: String { didSet { UserDefaults.standard.set(cliPath, forKey: "cliPath") } }
    var applyWindow: (() -> Void)?
    var showWindow: (() -> Void)?
    var resizeWindow: ((CGFloat, CGFloat) -> Void)?
    private var ticker: Timer?
    private var quotaTimer: Timer?
    var activeBucket: QuotaBucket? { buckets[selectedBucket] ?? buckets["codex"] ?? buckets.sorted(by: { $0.key < $1.key }).first?.value }
    var seconds: Int { countdown.seconds(at: now) }
    var progress: Double { max(0, min(1, Double(seconds) / countdown.duration)) }

    init() {
        let d = UserDefaults.standard
        countdown = d.data(forKey: "countdown").flatMap { try? JSONDecoder().decode(Countdown.self, from: $0) } ?? Countdown()
        showCountdown = d.bool(forKey: "showCountdown")
        showReminderText = d.bool(forKey: "showReminderText")
        pin = d.object(forKey: "pinned") as? Bool ?? true
        opacity = d.object(forKey: "opacity") as? Double ?? 1
        sound = d.object(forKey: "sound") as? Bool ?? true
        notifications = d.bool(forKey: "notifications")
        title = d.string(forKey: "reminderTitle") ?? "专注一会儿，然后休息"
        cliPath = d.string(forKey: "cliPath") ?? ""
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        quotaTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refreshQuota() }
    }
    func persist() { UserDefaults.standard.set(try? JSONEncoder().encode(countdown), forKey: "countdown") }
    func tick() {
        now = Date()
        if countdown.tick(at: now) { persist(); alertFinished() }
    }
    func toggle() {
        tick()
        if countdown.running { countdown.pause(at: now) } else { countdown.start(at: now) }
        persist()
    }
    func reset() { countdown.reset(); now = Date(); persist() }
    func setDuration(_ seconds: Int) { countdown.setDuration(TimeInterval(seconds)); now = Date(); persist() }
    func alertFinished() {
        showWindow?()
        if sound { NSSound(named: "Glass")?.play() }
        NSApp.requestUserAttention(.criticalRequest)
        if notifications {
            let content = UNMutableNotificationContent()
            content.title = "倒计时结束"; content.body = title
            if sound { content.sound = .default }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
    func enableNotifications(_ enabled: Bool) {
        guard enabled else { notifications = false; return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async { self?.notifications = granted }
        }
    }
    func refreshQuota() {
        refreshGravity()
        guard !refreshing else { return }
        refreshing = true
        let path = cliPath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try QuotaClient.fetch(custom: path) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                switch result {
                case .success(let response):
                    self.buckets = response.buckets; self.quotaUpdated = Date(); self.quotaError = nil
                    if self.buckets[self.selectedBucket] == nil { self.selectedBucket = self.buckets.keys.sorted().first ?? "codex" }
                case .failure(let error): self.quotaError = error.localizedDescription
                }
            }
        }
    }
}

struct DragArea: NSViewRepresentable {
    class Area: NSView {
        var original = NSRect.zero
        var start = NSPoint.zero
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            original = window?.frame ?? .zero
            start = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(NSPoint(x: original.minX + point.x - start.x, y: original.minY + point.y - start.y))
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> NSView { Area() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct ResizeGrip: NSViewRepresentable {
    class Grip: NSView {
        var original = NSRect.zero
        var start = NSPoint.zero
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            original = window?.frame ?? .zero
            start = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            let width = max(window.minSize.width, min(window.maxSize.width, original.width + point.x - start.x))
            let height = max(window.minSize.height, min(window.maxSize.height, original.height - point.y + start.y))
            window.setFrame(NSRect(x: original.minX, y: original.maxY - height, width: width, height: height), display: true)
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    }
    func makeNSView(context: Context) -> NSView { Grip() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct IconButton: View {
    var icon: String
    var label: String
    var selected = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? mint : muted)
                .frame(width: 30, height: 30)
                .background(selected ? mint.opacity(0.10) : Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct ReminderView: View {
    @ObservedObject var model: ReminderModel
    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 490
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.dotted.circle.fill").foregroundStyle(mint).font(.system(size: 17))
                    Text("此刻").font(.system(size: 14, weight: .semibold))
                    DragArea().frame(maxWidth: .infinity).frame(height: 30).accessibilityLabel("拖动窗口")
                    IconButton(icon: model.pin ? "pin.fill" : "pin", label: model.pin ? "取消置顶" : "置顶窗口", selected: model.pin) { model.pin.toggle() }
                    IconButton(icon: "slider.horizontal.3", label: "窗口设置", selected: model.settings) { model.settings.toggle() }
                        .popover(isPresented: $model.settings, arrowEdge: .bottom) { SettingsView(model: model) }
                    IconButton(icon: "minus", label: "收起到菜单栏") { NSApp.keyWindow?.orderOut(nil) }
                }.padding(.bottom, 14)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        let wide = geometry.size.width >= 660
                        let layout = wide ? AnyLayout(HStackLayout(alignment:.top,spacing:14)) : AnyLayout(VStackLayout(spacing:14))
                        layout {
                            quotaSection(compact: model.showCountdown ? compact : geometry.size.height < 420).frame(maxWidth:.infinity)
                            gravitySection.frame(maxWidth:.infinity)
                        }
                        if model.showCountdown {
                            VStack(spacing: 12) {
                HStack {
                    Circle().fill(model.countdown.completed ? Color.orange : mint).frame(width: 5, height: 5)
                    Text(model.countdown.completed ? "时间到了，歇一歇" : model.countdown.running ? "倒计时进行中" : "倒计时")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
                    Spacer()
                    Text("COUNTDOWN").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(1.5).foregroundStyle(muted.opacity(0.7))
                }

                if model.showReminderText {
                TextField("提醒内容", text: $model.title).textFieldStyle(.plain)
                    .font(.system(size: compact ? 14 : 16, weight: .medium)).multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.85)).accessibilityLabel("提醒内容")
                }
                Button {
                    let total = Int(model.countdown.duration)
                    model.hours = total / 3600; model.minutes = total / 60 % 60; model.editSeconds = total % 60
                    model.durationEditor = true
                } label: {
                    Text(Countdown.format(model.seconds))
                        .font(.system(size: min(compact ? 62 : 76, geometry.size.width / (model.seconds >= 3600 ? 6 : 4.6)), weight: .light, design: .rounded))
                        .monospacedDigit().tracking(-2).foregroundStyle(model.countdown.completed ? Color.orange : Color.white)
                        .contentTransition(.numericText()).frame(maxWidth: .infinity)
                }.buttonStyle(.plain).help("设置倒计时时长").accessibilityLabel("倒计时 \(Countdown.format(model.seconds))，点击设置时长")
                    .popover(isPresented: $model.durationEditor) { durationPicker }
                GeometryReader { bar in
                    Capsule().fill(Color.white.opacity(0.075))
                    Capsule().fill(model.countdown.completed ? Color.orange : mint).frame(width: bar.size.width * model.progress)
                }.frame(height: 3).padding(.horizontal, 6).padding(.top, 2)

                HStack(spacing: 7) {
                    ForEach([5, 25, 50], id: \.self) { min in
                        Button("\(min) 分钟") { model.setDuration(min * 60) }
                            .buttonStyle(.plain).font(.system(size: 11))
                            .foregroundStyle(model.countdown.duration == Double(min * 60) ? mint : muted)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.white.opacity(0.04), in: Capsule())
                    }
                    Button { let total = Int(model.countdown.duration); model.hours = total / 3600; model.minutes = total / 60 % 60; model.editSeconds = total % 60; model.durationEditor = true } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 27)
                    }.buttonStyle(.plain).foregroundStyle(muted).help("自定义时长")
                }.padding(.top, compact ? 10 : 16)

                HStack(spacing: 10) {
                    Button(action: model.toggle) {
                        Label(model.countdown.running ? "暂停" : model.countdown.completed ? "再来一次" : "开始", systemImage: model.countdown.running ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 39)
                            .foregroundStyle(ink).background(mint, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).keyboardShortcut(.space, modifiers: [])
                    Button(action: model.reset) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 14)).frame(width: 42, height: 39)
                            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).help("重置倒计时").accessibilityLabel("重置倒计时")
                }
                            }.padding(.top, 4)
                        }
                    }.frame(maxWidth: .infinity)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    Text(model.quotaUpdated == nil ? "额度每 5 分钟自动更新" : "Codex 更新于 \(model.quotaUpdated!.formatted(date: .omitted, time: .shortened)) · 每 5 分钟刷新")
                        .font(.system(size: 9)).foregroundStyle(muted.opacity(0.8))
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9)).foregroundStyle(muted)
                        .overlay { ResizeGrip().frame(width: 25, height: 25).help("拖动调整窗口大小") }
                }.padding(.top, compact ? 8 : 12)
            }.padding(compact ? 18 : 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LinearGradient(colors: [Color(red: 0.095, green: 0.13, blue: 0.115), ink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .foregroundStyle(Color.white)
        }.preferredColorScheme(.dark)
    }
    func quotaSection(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack {
                Image(systemName: "terminal").foregroundStyle(mint).font(.system(size: 12))
                Text("Codex 剩余额度").font(.system(size: 12, weight: .semibold))
                Spacer()
                if let plan = model.activeBucket?.planType { Text(plan.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(muted) }
                Button(action: model.refreshQuota) {
                    if model.refreshing { ProgressView().controlSize(.mini).frame(width: 16, height: 16) }
                    else { Image(systemName: "arrow.clockwise").font(.system(size: 11)).foregroundStyle(muted).frame(width: 16, height: 16) }
                }.buttonStyle(.plain).disabled(model.refreshing).help("刷新额度").accessibilityLabel("刷新额度")
            }
            if model.buckets.count > 1 {
                Picker("额度类型", selection: $model.selectedBucket) {
                    ForEach(model.buckets.keys.sorted(), id: \.self) { key in Text(model.buckets[key]?.limitName ?? key).tag(key) }
                }.labelsHidden().controlSize(.small)
            }
            if let bucket = model.activeBucket {
                if let primary = bucket.primary { QuotaRow(window: primary, now: model.now, prominent: !model.showCountdown && !compact) }
                if let secondary = bucket.secondary { QuotaRow(window: secondary, now: model.now, prominent: !model.showCountdown && !compact) }
                if bucket.primary == nil && bucket.secondary == nil { Text("此账户暂未提供周期额度").font(.system(size: 11)).foregroundStyle(muted) }
            } else if model.quotaError == nil {
                Text("正在读取当前登录账户…").font(.system(size: 11)).foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
            }
            if let error = model.quotaError {
                Text((model.quotaUpdated == nil ? "" : "上次数据 · ") + error).font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(compact ? 12 : 14).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
    }
    var gravitySection: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Image(systemName:"sparkles").foregroundStyle(mint)
                Text("Antigravity 剩余额度").fontWeight(.semibold)
                Spacer()
                if let time = model.gravityTime { Text(time,style:.time).font(.caption2).foregroundStyle(muted) }
                Button(action:model.refreshGravity) {
                    Image(systemName:"arrow.clockwise").foregroundStyle(muted)
                }.buttonStyle(.plain).disabled(model.gravityBusy).help("刷新 Antigravity")
            }
            if model.gravity.isEmpty {
                Text(model.gravityBusy ? "正在读取本机额度…" : "未获取到额度，请打开 Antigravity 并登录后刷新。")
                    .foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(model.gravity.indices,id:\.self) { i in
                let group = model.gravity[i]
                Divider()
                Text(group.name).fontWeight(.semibold)
                ForEach([10080,300],id:\.self) { mins in
                    HStack(spacing:5) {
                        Text(mins == 300 ? "5 小时" : "每周").foregroundStyle(muted)
                        Spacer(minLength:2)
                        if let w = group.windows[mins] {
                            if w.resetsAt != nil {
                                let row = QuotaRow(window:w,now:model.now)
                                Text(row.resetClock).monospacedDigit().foregroundStyle(.yellow).help(row.resetLabel)
                            }
                            Text("\(Int(w.remaining.rounded()))%").fontWeight(.bold)
                                .foregroundStyle(w.remaining <= 20 ? Color.orange : mint).frame(width:46,alignment:.trailing)
                        } else { Text("暂无数据").foregroundStyle(muted) }
                    }.lineLimit(1).minimumScaleFactor(0.75)
                    if let w = group.windows[mins] {
                        Text(w.beijingReset(now:model.now))
                            .font(.system(size:12,weight:.medium)).monospacedDigit()
                            .foregroundStyle(Color.white.opacity(w.resetsAt == nil ? 0.55 : 0.9))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth:.infinity,alignment:.trailing).padding(.top,-6)
                    }
                }
            }
        }.font(.system(size:12)).padding(14).background(Color.white.opacity(0.035),in:RoundedRectangle(cornerRadius:15))
    }
    var durationPicker: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("设置倒计时").font(.headline)
            HStack(spacing: 8) {
                durationField("时", value: $model.hours, range: 0...99)
                durationField("分", value: $model.minutes, range: 0...59)
                durationField("秒", value: $model.editSeconds, range: 0...59)
            }
            Text("更改时长会重置当前倒计时").font(.caption).foregroundStyle(.secondary)
            Button("应用时长") { model.setDuration(model.hours * 3600 + model.minutes * 60 + model.editSeconds); model.durationEditor = false }
                .buttonStyle(.borderedProminent).tint(mint).foregroundStyle(ink).disabled(model.hours + model.minutes + model.editSeconds == 0)
        }.padding(20).frame(width: 300).preferredColorScheme(.dark)
    }
    func durationField(_ label: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack {
            TextField(label, value: value, format: .number).textFieldStyle(.roundedBorder).frame(width: 70)
                .onChange(of: value.wrappedValue) { new in value.wrappedValue = min(range.upperBound, max(range.lowerBound, new)) }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct QuotaRow: View {
    var window: QuotaWindow
    var now: Date
    var prominent = false
    var resetLabel: String {
        guard let reset = window.resetsAt else { return "" }
        return reset <= now.timeIntervalSince1970 ? "已到重置时间，等待刷新" : "\(Date(timeIntervalSince1970: reset).formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day().hour().minute())) 重置"
    }
    var resetClock: String {
        guard let reset = window.resetsAt else { return "--:--:--" }
        let total = max(0, Int(ceil(reset - now.timeIntervalSince1970)))
        if total == 0 { return "等待刷新" }
        let clock = String(format: "%02d:%02d:%02d", total / 3600 % 24, total / 60 % 60, total % 60)
        return total >= 86400 ? "\(total / 86400)天 " + clock : clock
    }
    var body: some View {
        VStack(alignment: .leading, spacing: prominent ? 8 : 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(window.label + " · 距重置")
                    .font(.system(size: prominent ? 12 : 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                Spacer(minLength: 0)
                Text("剩余 \(Int(window.remaining.rounded()))%")
                    .font(.system(size: prominent ? 17 : 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(window.remaining <= 15 ? .orange : mint)
            }
            if window.resetsAt != nil {
                Text(resetClock)
                    .font(.system(size: prominent ? 36 : 28, weight: .bold, design: .rounded))
                    .monospacedDigit().tracking(0.3)
                    .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.40))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("距离重置 " + resetClock)
                Text(resetLabel)
                    .font(.system(size: prominent ? 17 : 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.96))
                    .fixedSize(horizontal: false, vertical: true)
            }
            GeometryReader { geometry in
                Capsule().fill(Color.white.opacity(0.09))
                Capsule().fill(window.remaining <= 15 ? .orange : mint).frame(width: geometry.size.width * window.remaining / 100)
            }.frame(height: 4)
        }.padding(prominent ? 12 : 8)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .help(resetLabel)
    }

}

struct SettingsView: View {
    @ObservedObject var model: ReminderModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("窗口设置").font(.headline)
            Toggle("显示倒计时", isOn: $model.showCountdown).toggleStyle(.switch).controlSize(.small)
            if model.showCountdown {
                Toggle("显示提醒文案", isOn: $model.showReminderText).toggleStyle(.switch).controlSize(.small)
            }
            Toggle("始终置顶 · 显示在所有桌面", isOn: $model.pin).toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 8) {
                Text("窗口尺寸").font(.subheadline)
                HStack {
                    TextField("宽", value: $model.width, format: .number).textFieldStyle(.roundedBorder)
                    Text("×").foregroundStyle(.secondary)
                    TextField("高", value: $model.height, format: .number).textFieldStyle(.roundedBorder)
                    Text("pt").font(.caption).foregroundStyle(.secondary)
                    Button("应用") { model.resizeWindow?(CGFloat(model.width), CGFloat(model.height)) }
                }
                HStack {
                    Button("小巧") { model.width = 310; model.height = model.showCountdown ? 490 : 400; model.resizeWindow?(CGFloat(model.width), CGFloat(model.height)) }
                    Button("标准") { model.width = 360; model.height = model.showCountdown ? 990 : 820; model.resizeWindow?(CGFloat(model.width), CGFloat(model.height)) }
                    Button("宽松") { model.width = 420; model.height = model.showCountdown ? 740 : 500; model.resizeWindow?(CGFloat(model.width), CGFloat(model.height)) }
                }.controlSize(.small)
                Text("也可拖动右下角；最小 300 × \(model.showCountdown ? 430 : 380)").font(.caption2).foregroundStyle(.secondary)
            }
            HStack { Text("透明度"); Slider(value: $model.opacity, in: 0.4...1); Text("\(Int(model.opacity * 100))%").monospacedDigit().frame(width: 36) }
            Divider()
            Toggle("到时播放提示音", isOn: $model.sound).toggleStyle(.switch).controlSize(.small)
            Toggle("同时发送系统通知", isOn: Binding(get: { model.notifications }, set: { model.enableNotifications($0) })).toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 6) {
                Button("登录时启动 · " + model.loginStatus) {
                    if SMAppService.mainApp.status == .notRegistered {
                        UserDefaults.standard.removeObject(forKey:"loginConfigured13")
                        model.setupLogin()
                    }
                    if model.loginStatus != "已启用" { SMAppService.openSystemSettingsLoginItems() }
                }.onAppear { model.setupLogin() }
                Text("Codex 额度来源").font(.subheadline)
                Text("读取此电脑 Codex 当前登录账户，每 5 分钟更新。").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(model.cliPath.isEmpty ? "自动查找 Codex 程序" : model.cliPath).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("选择…") {
                        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.canChooseFiles = true
                        panel.showsHiddenFiles = true; panel.message = "选择 Codex 命令行程序"
                        if panel.runModal() == .OK, let url = panel.url { model.cliPath = url.path; model.refreshQuota() }
                    }
                }
                if !model.cliPath.isEmpty { Button("恢复自动查找") { model.cliPath = ""; model.refreshQuota() }.font(.caption) }
            }
            Divider()
            HStack {
                Text("此刻 · 桌面提醒器 1.2").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(20).frame(width: 335).preferredColorScheme(.dark)
            .onChange(of: model.showCountdown) { visible in model.height = visible ? 990 : 820 }
            .onAppear { if let frame = NSApp.windows.first(where: { $0 is ReminderPanel })?.frame { model.width = Int(frame.width); model.height = Int(frame.height) } }
    }
}

final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    var window: ReminderPanel!
    var statusItem: NSStatusItem!
    var model: ReminderModel!
    var menuTimer: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        model = ReminderModel()
        model.setupLogin()
        NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didLaunchApplicationNotification,object:nil,queue:.main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.localizedName == "Antigravity" {
                DispatchQueue.main.asyncAfter(deadline:.now()+10) { self?.model.refreshGravity() }
            }
        }
        installMenu()
        window = ReminderPanel(contentRect: NSRect(x: 100, y: 100, width: 360, height: 550), styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        window.title = "此刻 · 桌面提醒器"
        window.minSize = NSSize(width: 300, height: model.showCountdown ? 430 : 380); window.maxSize = NSSize(width: 1200, height: 1200)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.isReleasedWhenClosed = false; window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = false
        window.contentView = NSHostingView(rootView: ReminderView(model: model))
        window.delegate = self
        restoreFrame()
        model.applyWindow = { [weak self] in self?.applyWindow() }
        model.showWindow = { [weak self] in self?.show() }
        model.resizeWindow = { [weak self] w, h in self?.resize(w, h) }
        model.layoutChanged = { [weak self] in
            guard let self else { return }
            self.resize(self.window.frame.width, self.model.showCountdown ? 990 : 820)
        }
        applyWindow()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "此刻提醒器")
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.toolTip = "此刻 · 查看 Codex 和 Antigravity 额度"
        let menu = NSMenu()
        menu.delegate = self
        populateQuotaMenu(menu)
        statusItem.menu = menu
        menuTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.statusItem.button?.title = self.model.countdown.running ? " " + Countdown.format(self.model.seconds) : ""
        }
        UNUserNotificationCenter.current().delegate = self
        show(); model.tick(); model.refreshQuota()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        populateQuotaMenu(menu)
    }
    func populateQuotaMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date()
        func line(_ text: String, heading: Bool = false, warning: Bool = false) {
            let item = NSMenuItem(title:text, action:nil, keyEquivalent:"")
            item.isEnabled = false
            let font = heading ? NSFont.systemFont(ofSize:13,weight:.semibold) : NSFont.monospacedDigitSystemFont(ofSize:12,weight:.regular)
            let value = NSMutableAttributedString(string:text,attributes:[.font:font,.foregroundColor:warning ? NSColor.systemOrange : NSColor.labelColor])
            if let range = text.range(of:"剩余 [<0-9]+%",options:.regularExpression) {
                value.addAttributes([.font:NSFont.monospacedDigitSystemFont(ofSize:12,weight:.bold),.foregroundColor:warning ? NSColor.systemOrange : NSColor.systemGreen],range:NSRange(range,in:text))
            }
            item.attributedTitle = value
            menu.addItem(item)
        }
        func row(_ w: QuotaWindow) {
            line(w.menuSummary(now:now),warning:w.remaining <= 20)
        }
        line("剩余额度    ·    预计重置时间为北京时间",heading:true)
        menu.addItem(.separator())
        line("Codex" + (model.activeBucket?.planType.map { "  ·  " + $0.uppercased() } ?? ""),heading:true)
        if model.quotaError != nil {
            line(model.quotaUpdated.map { "刷新失败，以下为 " + $0.formatted(date:.abbreviated,time:.shortened) + " 数据" } ?? "暂未读取到 Codex 额度",warning:true)
        }
        let windows = [model.activeBucket?.primary,model.activeBucket?.secondary].compactMap { $0 }
        if windows.isEmpty && model.quotaError == nil { line(model.refreshing ? "正在读取…" : "暂无周期额度") }
        for w in windows { row(w) }
        if model.gravity.isEmpty {
            menu.addItem(.separator())
            line("Antigravity",heading:true)
            line(model.gravityBusy ? "正在读取…" : "请打开 Antigravity 并登录后刷新")
        }
        for group in model.gravity {
            menu.addItem(.separator())
            line("Antigravity  ·  " + group.name,heading:true)
            for minutes in [300,10080] {
                if let w = group.windows[minutes] { row(w) }
                else { line(minutes == 300 ? "5 小时    暂无数据" : "每周    暂无数据") }
            }
        }
        menu.addItem(.separator())
        func command(_ title:String, _ action:Selector, _ key:String = "") {
            menu.addItem(withTitle:title,action:action,keyEquivalent:key).target = self
        }
        command("刷新全部额度",#selector(refreshQuota))
        if window.isVisible { command("收起提醒器",#selector(hidePanel)) }
        else { command("显示提醒器",#selector(show)) }
        command("窗口设置…",#selector(settings))
        menu.addItem(.separator())
        command("开始 / 暂停",#selector(toggleTimer))
        command("重置倒计时",#selector(resetTimer))
        menu.addItem(.separator())
        command("退出此刻",#selector(quit),"q")
    }
    @objc func hidePanel() { window.orderOut(nil) }
    func installMenu() {
        let main = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "此刻提醒器")
        let show = applicationMenu.addItem(withTitle: "显示提醒器", action: #selector(show), keyEquivalent: "0")
        show.target = self
        let settings = applicationMenu.addItem(withTitle: "窗口设置…", action: #selector(settings), keyEquivalent: ",")
        settings.target = self
        applicationMenu.addItem(.separator())
        let quit = applicationMenu.addItem(withTitle: "退出此刻", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        applicationItem.submenu = applicationMenu; main.addItem(applicationItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit; main.addItem(editItem)
        NSApp.mainMenu = main
    }
    func applyWindow() {
        window.minSize = NSSize(width: 300, height: model.showCountdown ? 430 : 380)
        window.level = model.pin ? .floating : .normal
        window.collectionBehavior = model.pin ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.moveToActiveSpace, .fullScreenAuxiliary]
        window.alphaValue = max(0.4, min(1, model.opacity))
    }
    func restoreFrame() {
        let d = UserDefaults.standard
        if let value = d.string(forKey: "windowFrame") {
            var frame = NSRectFromString(value)
            frame.size.width = max(300, min(1200, frame.width)); frame.size.height = max(window.minSize.height, min(1200, frame.height))
            if !d.bool(forKey: "beijingLayout") && !model.showCountdown {
                let height = max(frame.width >= 660 ? 495 : 820, frame.height)
                frame.origin.y += frame.height - height; frame.size.height = height
                d.set(true, forKey: "beijingLayout")
            }
            if let screen = NSScreen.screens.max(by: { $0.visibleFrame.intersection(frame).size.width * $0.visibleFrame.intersection(frame).size.height < $1.visibleFrame.intersection(frame).size.width * $1.visibleFrame.intersection(frame).size.height }) {
                let visible = screen.visibleFrame
                frame.size.width = min(frame.width, visible.width); frame.size.height = min(frame.height, visible.height)
                frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
                frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
            }
            window.setFrame(frame, display: false)
        } else if let visible = NSScreen.main?.visibleFrame {
            window.setContentSize(NSSize(width: 360, height: min(visible.height, model.showCountdown ? 990 : 820)))
            window.setFrameOrigin(NSPoint(x: visible.maxX - 390, y: max(visible.minY, visible.maxY - window.frame.height - 24)))
        }
    }
    func resize(_ w: CGFloat, _ h: CGFloat) {
        let visible = window.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        var frame = window.frame
        let height = max(window.minSize.height, min(h, min(1200, visible.height)))
        frame.origin.y += frame.height - height
        frame.size = NSSize(width: max(300, min(w, min(1200, visible.width))), height: height)
        frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        window.setFrame(frame, display: true, animate: true)
    }
    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidResize(_ notification: Notification) { saveFrame() }
    func saveFrame() { UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: "windowFrame") }
    func applicationWillTerminate(_ notification: Notification) { model.persist(); saveFrame() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    @objc func show() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func toggleTimer() { model.toggle() }
    @objc func resetTimer() { model.reset() }
    @objc func refreshQuota() { model.refreshQuota() }
    @objc func settings() { show(); model.settings = true }
    @objc func quit() { NSApp.terminate(nil) }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner, .sound]) }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate = AppDelegate()
application.delegate = delegate
application.run()
