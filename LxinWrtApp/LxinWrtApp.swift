import SwiftUI
import Security

// LxinWrtApp — luci-theme-lxinwrt (Apache-2.0, https://github.com/52Lxcloud/luci-theme-lxinwrt)
// 仪表盘版式的 SwiftUI 移植，数据走 LuCI ubus JSON-RPC。

@main
struct LxinWrtApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

// MARK: - 钥匙串（密码只存这里，不写日志）
enum Keychain {
    static func save(_ value: String, key: String) {
        let data = Data(value.utf8)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        var add = q; add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }
    static func load(_ key: String) -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
}

// MARK: - 数据模型
struct Client: Identifiable {
    let id = UUID()
    var name: String; var ip: String; var mac: String; var source: String
}
struct WifiInfo: Identifiable {
    let id = UUID()
    var ssid: String; var band: String; var channel: Int; var clients: Int
}
struct Snapshot {
    var model = "—"; var distro = ""; var uptime: Double = 0
    var cpuPct: Double = 0; var load: [Double] = []
    var memUsed: Double = 0; var memTotal: Double = 0
    var memBuffered: Double = 0; var memCached: Double = 0
    var rxRate: Double = 0; var txRate: Double = 0
    var rxTotal: Double = 0; var txTotal: Double = 0
    var wanName = "WAN"
    var clients: [Client] = []
    var wifis: [WifiInfo] = []
    var trafficHistory: [Double] = []
    var cpuHistory: [Double] = []
    static var demo: Snapshot {
        var s = Snapshot()
        s.model = "NanoPi R2S"; s.distro = "ImmortalWrt 25.12.2 · Linux 6.6.86"
        s.uptime = 14 * 86400 + 6 * 3600
        s.cpuPct = 26; s.load = [0.14, 0.18, 0.20]
        s.memUsed = 270e6; s.memTotal = 990e6; s.memBuffered = 40e6; s.memCached = 292e6
        s.rxRate = 11.8e6; s.txRate = 7.43e6; s.rxTotal = 293e9; s.txTotal = 198e9
        s.wanName = "ETH0"
        s.clients = [
            Client(name: "iPhone", ip: "192.168.1.23", mac: "AA:BB:CC:DD:EE:01", source: "Wi-Fi"),
            Client(name: "MacBook Pro", ip: "192.168.1.45", mac: "AA:BB:CC:DD:EE:02", source: "DHCP"),
            Client(name: "客厅电视", ip: "192.168.1.60", mac: "AA:BB:CC:DD:EE:03", source: "DHCP"),
        ]
        s.wifis = [WifiInfo(ssid: "HomeWiFi", band: "5 GHz", channel: 36, clients: 5),
                   WifiInfo(ssid: "HomeWiFi-2.4G", band: "2.4 GHz", channel: 6, clients: 2)]
        s.trafficHistory = (0..<18).map { _ in Double.random(in: 2e6...20e6) }
        s.cpuHistory = (0..<18).map { _ in Double.random(in: 5...45) }
        return s
    }
}

// MARK: - ubus JSON-RPC 客户端
final class UbusClient {
    let base: URL
    private var session = "00000000000000000000000000000000"
    private var rpcId = 0
    init?(address: String) {
        var a = address.trimmingCharacters(in: .whitespaces)
        if !a.hasPrefix("http://") && !a.hasPrefix("https://") { a = "http://" + a }
        guard let u = URL(string: a), u.host?.isEmpty == false, u.user == nil, u.password == nil, u.query == nil, u.fragment == nil, ["", "/"].contains(u.path) else { return nil }
        base = u
    }
    func call(_ object: String, _ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        rpcId += 1
        let body: [String: Any] = ["jsonrpc": "2.0", "id": rpcId, "method": "call",
                                   "params": [session, object, method, params]]
        var req = URLRequest(url: base.appendingPathComponent("ubus"))
        req.httpMethod = "POST"; req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw NSError(domain: "ubus", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "路由器返回异常（HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)），确认地址是 LuCI 后台地址"])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [Any], result.count >= 1 else {
            throw NSError(domain: "ubus", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "响应看不懂，路由器可能没装 LuCI / ubus 接口"])
        }
        let code = (result[0] as? NSNumber)?.intValue ?? -1
        if code != 0 {
            throw NSError(domain: "ubus", code: code,
                          userInfo: [NSLocalizedDescriptionKey: code == 6 ? "账号或密码不对，或没有权限" : "ubus 错误码 \(code)"])
        }
        return (result.count > 1 ? result[1] as? [String: Any] : nil) ?? [:]
    }
    func login(user: String, password: String) async throws {
        let r = try await call("session", "login", ["username": user, "password": password])
        guard let s = r["ubus_rpc_session"] as? String else {
            throw NSError(domain: "ubus", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "登录没拿到会话，检查账号密码"])
        }
        session = s
    }
}

func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }

// MARK: - 状态
@MainActor
final class Store: ObservableObject {
    @Published var address = UserDefaults.standard.string(forKey: "addr") ?? "192.168.1.1" { didSet { if oldValue != address { password = "" } } }
    @Published var username = UserDefaults.standard.string(forKey: "user") ?? "root" { didSet { if oldValue != username { password = "" } } }
    @Published var password = Keychain.load("router-password")
    @Published var demo = false
    @Published var snap: Snapshot? = nil
    @Published var error: String? = nil
    @Published var loading = false
    private var client: UbusClient?
    private var lastRx: Double = 0; private var lastTx: Double = 0
    private var lastTime = Date()
    private var trafficHist: [Double] = []
    private var cpuHist: [Double] = []

    @Published private(set) var refreshing = false

    func disconnect() {
        client = nil
        snap = nil
        error = nil
        trafficHist = []
        cpuHist = []
        demo = false
    }

    func update() async {
        guard snap != nil, !loading, !refreshing, !demo else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            try await refresh()
            self.error = nil
        } catch {
            self.error = "刷新失败，显示上次数据：" + error.localizedDescription
        }
    }

    func connect() async {
        guard !loading, !refreshing else { return }
        let preview = demo
        disconnect()
        demo = preview
        error = nil
        if demo { snap = .demo; return }
        guard let c = UbusClient(address: address) else {
            error = "地址格式不对，填 IP 或 http://IP"; return
        }
        loading = true; defer { loading = false }
        do {
            try await c.login(user: username, password: password)
            client = c
            UserDefaults.standard.set(address, forKey: "addr")
            UserDefaults.standard.set(username, forKey: "user")
            Keychain.save(password, key: "router-password")
            lastRx = 0; lastTx = 0
            try await refresh()
        } catch {
            self.error = "连不上：\(error.localizedDescription)"
        }
    }

    func refresh() async throws {
        if demo { snap = .demo; return }
        guard let c = client else { return }
        var s = Snapshot()
        let board = try await c.call("system", "board")
        s.model = (board["model"] as? String) ?? (board["hostname"] as? String) ?? "OpenWrt"
        if let rel = board["release"] as? [String: Any] {
            s.distro = [rel["distribution"] as? String, rel["version"] as? String]
                .compactMap { $0 }.joined(separator: " ")
            if let k = board["kernel"] as? String { s.distro += " · Linux \(k)" }
        }
        let info = try await c.call("system", "info")
        s.uptime = num(info["uptime"])
        s.load = (info["load"] as? [Any] ?? []).map { num($0) / 65536.0 }
        if let mem = info["memory"] as? [String: Any] {
            s.memTotal = num(mem["total"])
            s.memBuffered = num(mem["buffered"]); s.memCached = num(mem["cached"])
            s.memUsed = s.memTotal - num(mem["free"]) - s.memBuffered - s.memCached
        }
        // CPU：load 粗估（ubus 无直接占用率），封顶 100
        s.cpuPct = min(100, (s.load.first ?? 0) * 100)
        // 流量：network.device status 取总量最大的物理口
        let devs = try await c.call("network.device", "status")
        var best: (String, Double, Double)? = nil
        for (name, v) in devs {
            guard let d = v as? [String: Any],
                  let st = d["statistics"] as? [String: Any] else { continue }
            if name == "lo" || name.hasPrefix("br-") { continue }
            let rx = num(st["rx_bytes"]), tx = num(st["tx_bytes"])
            if best == nil || rx + tx > best!.1 + best!.2 { best = (name, rx, tx) }
        }
        if let b = best {
            s.wanName = b.0.uppercased(); s.rxTotal = b.1; s.txTotal = b.2
            let dt = max(0.5, Date().timeIntervalSince(lastTime))
            if lastRx > 0 {
                s.rxRate = max(0, (b.1 - lastRx) / dt)
                s.txRate = max(0, (b.2 - lastTx) / dt)
            }
            lastRx = b.1; lastTx = b.2; lastTime = Date()
        }
        trafficHist.append(s.rxRate + s.txRate)
        cpuHist.append(s.cpuPct)
        s.trafficHistory = Array(trafficHist.suffix(18))
        s.cpuHistory = Array(cpuHist.suffix(18))
        // 在线终端：DHCP 租约
        if let leases = try? await c.call("luci-rpc", "getDHCPLeases"),
           let v4 = leases["dhcp_leases"] as? [[String: Any]] {
            s.clients = v4.map {
                Client(name: ($0["hostname"] as? String) ?? "未知设备",
                       ip: ($0["ipaddr"] as? String) ?? "—",
                       mac: ($0["macaddr"] as? String) ?? "—", source: "DHCP")
            }
        }
        // WiFi：iwinfo devices + info
        if let dev = try? await c.call("iwinfo", "devices"),
           let names = dev["devices"] as? [String] {
            for n in names {
                if let w = try? await c.call("iwinfo", "info", ["device": n]) {
                    let freq = num(w["frequency"]) / 1000.0
                    var count = 0
                    if let assoc = try? await c.call("iwinfo", "assoclist", ["device": n]),
                       let list = assoc["results"] as? [Any] { count = list.count }
                    s.wifis.append(WifiInfo(
                        ssid: (w["ssid"] as? String) ?? n,
                        band: freq >= 5 ? "5 GHz" : "2.4 GHz",
                        channel: Int(num(w["channel"])), clients: count))
                }
            }
        }
        trafficHist = s.trafficHistory
        cpuHist = s.cpuHistory
        snap = s
    }
}

// MARK: - 格式化
func fmtBytes(_ b: Double) -> String {
    let u = ["B", "KB", "MB", "GB", "TB"]; var v = b; var i = 0
    while v >= 1024 && i < 4 { v /= 1024; i += 1 }
    return String(format: v >= 100 || i == 0 ? "%.0f %@" : "%.2f %@", v, u[i])
}
func fmtRate(_ b: Double) -> String { fmtBytes(b) + "/s" }
func fmtUptime(_ sec: Double) -> String {
    let s = Int(sec); let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    return d > 0 ? "\(d)d \(h)h" : (h > 0 ? "\(h)h \(m)m" : "\(m)m")
}

// MARK: - 版式（照 lxinwrt 移动端：白卡、圆角、药丸、点阵）
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(18)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .stroke(Color.primary.opacity(0.06)))
    }
}
struct Pill: View {
    var text: String; var color: Color
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.12)).clipShape(Capsule())
    }
}
struct DotMatrix: View {
    var samples: [Double]; var accent: Color
    var body: some View {
        let slice = Array(samples.suffix(18))
        let maxV = max(slice.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<18, id: \.self) { i in
                let v = i < 18 - slice.count ? 0 : slice[i - (18 - slice.count)]
                let lit = v <= 0 ? 0 : max(1, Int((min(1, v / maxV) * 5).rounded()))
                VStack(spacing: 5) {
                    ForEach(0..<5, id: \.self) { r in
                        Circle().frame(width: 5, height: 5)
                            .foregroundStyle(4 - r < lit
                                ? (i == 17 ? accent : Color.gray.opacity(0.55))
                                : Color.gray.opacity(0.15))
                    }
                }
            }
        }.frame(maxWidth: .infinity)
    }
}
struct CardTitle: View {
    var icon: String; var title: String; var badge: String?; var badgeColor = Color.gray
    var body: some View {
        HStack {
            Label(title, systemImage: icon).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            if let badge { Pill(text: badge, color: badgeColor) }
        }
    }
}

struct ContentView: View {
    @StateObject var store = Store()
    @State var showSettings = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let s = store.snap { dashboard(s) } else { loginCard }
                    if let e = store.error {
                        Card { Label(e, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red).font(.subheadline) }
                    }
                }.padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("仪表盘")
            .toolbar {
                Button { Task { await store.update() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .disabled(store.loading || store.refreshing)
            .sheet(isPresented: $showSettings) { settings }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if !showSettings && !Task.isCancelled && store.snap != nil && !store.demo { await store.update() }
                }
            }
        }
    }
    var loginCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("连接路由器").font(.title3.bold())
                TextField("路由器地址，如 192.168.1.1", text: $store.address)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("账号", text: $store.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("密码（只存钥匙串）", text: $store.password)
                Toggle("演示数据（先看版式）", isOn: $store.demo)
                Button {
                    Task { await store.connect() }
                } label: {
                    if store.loading { ProgressView() }
                    else { Text("连接").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .textFieldStyle(.roundedBorder)
        }
    }
    var settings: some View {
        NavigationStack {
            Form {
                Section("路由器") {
                    TextField("地址", text: $store.address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("账号", text: $store.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("密码", text: $store.password)
                    Toggle("演示数据", isOn: $store.demo)
                }
                Section {
                    Button("重新连接") {
                        showSettings = false
                        Task { await store.connect() }
                    }
                    Button("断开", role: .destructive) {
                        store.disconnect(); showSettings = false
                    }
                }
                Section("关于") {
                    Text("版式移植自 luci-theme-lxinwrt（Apache-2.0）")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("设置")
        }
    }
    @ViewBuilder func dashboard(_ s: Snapshot) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.model).font(.title.bold())
                Text(s.distro).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Pill(text: store.demo ? "● 演示" : (store.error == nil ? "● 实时" : "已过期"), color: store.error == nil ? .green : .orange)
        }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(icon: "arrow.up.arrow.down", title: "实时流量", badge: s.wanName)
                Text(fmtRate(s.rxRate + s.txRate)).font(.system(size: 36, weight: .bold))
                HStack {
                    Pill(text: "↓ \(fmtRate(s.rxRate))", color: .green)
                    Pill(text: "↑ \(fmtRate(s.txRate))", color: .orange)
                }
                Text("累计 ↓ \(fmtBytes(s.rxTotal)) · ↑ \(fmtBytes(s.txTotal))")
                    .font(.subheadline).foregroundStyle(.secondary)
                DotMatrix(samples: s.trafficHistory, accent: .orange)
            }
        }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(icon: "cpu", title: "CPU 负载估算")
                Text(String(format: "%.0f%%", s.cpuPct)).font(.system(size: 36, weight: .bold))
                Text("负载 " + s.load.map { String(format: "%.2f", $0) }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                DotMatrix(samples: s.cpuHistory, accent: .blue)
            }
        }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                let pct = s.memTotal > 0 ? s.memUsed / s.memTotal * 100 : 0
                CardTitle(icon: "memorychip", title: "内存",
                          badge: String(format: "%.1f%%", pct), badgeColor: .green)
                Text("\(fmtBytes(s.memUsed)) / \(fmtBytes(s.memTotal))")
                    .font(.system(size: 30, weight: .bold))
                GeometryReader { g in
                    HStack(spacing: 2) {
                        let w = g.size.width
                        Rectangle().fill(Color.primary)
                            .frame(width: s.memTotal > 0 ? w * s.memUsed / s.memTotal : 0)
                        Rectangle().fill(Color.orange)
                            .frame(width: s.memTotal > 0 ? w * s.memBuffered / s.memTotal : 0)
                        Rectangle().fill(Color.green)
                            .frame(width: s.memTotal > 0 ? w * s.memCached / s.memTotal : 0)
                        Spacer()
                    }.background(Color.gray.opacity(0.15))
                     .clipShape(Capsule())
                }.frame(height: 8)
                HStack(spacing: 14) {
                    Label("已用", systemImage: "square.fill").foregroundStyle(.primary)
                    Label("缓冲", systemImage: "square.fill").foregroundStyle(.orange)
                    Label("缓存 \(fmtBytes(s.memCached))", systemImage: "square.fill")
                        .foregroundStyle(.green)
                }.font(.caption)
            }
        }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(icon: "person.2", title: "DHCP 租约",
                          badge: "● LAN", badgeColor: .green)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(s.clients.count)").font(.system(size: 36, weight: .bold))
                    Text("台").foregroundStyle(.secondary)
                }
                Text("已运行 \(fmtUptime(s.uptime))")
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(s.clients) { c in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.subheadline.weight(.medium))
                            Text("\(c.ip) · MAC \(c.mac)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Pill(text: c.source, color: c.source == "Wi-Fi" ? .green : .blue)
                    }
                }
            }
        }
        if !s.wifis.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(icon: "wifi", title: "WiFi")
                    ForEach(s.wifis) { w in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.ssid).font(.subheadline.weight(.medium))
                                Text("\(w.band) · 信道 \(w.channel)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Pill(text: "\(w.clients) 台连接", color: .blue)
                        }
                        if w.id != s.wifis.last?.id { Divider() }
                    }
                }
            }
        }
    }
}
