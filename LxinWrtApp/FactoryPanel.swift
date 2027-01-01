import SwiftUI
import Network
import Darwin

struct LANService: Identifiable {
    let name: String
    let kind: String
    var id: String { kind + "/" + name }
    var label: String {
        switch kind {
        case "_airplay._tcp": return "隔空播放"
        case "_ipp._tcp": return "打印机"
        case "_googlecast._tcp": return "投屏"
        default: return "网络服务"
        }
    }
}

final class HomeNetwork: ObservableObject {
    @Published private(set) var phoneAddress: String?

    private static func wifiAddress() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(first) }
        var next: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = next {
            let item = entry.pointee
            next = item.ifa_next
            guard String(cString: item.ifa_name) == "en0",
                  let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                           socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: buffer)
            }
        }
        return nil
    }
    @Published private(set) var gateway: String?
    @Published private(set) var wifi = false
    @Published private(set) var active = false
    @Published private(set) var error: String?
    @Published private var results: [String: [LANService]] = [:]
    private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private var browsers: [NWBrowser] = []
    private var generation = UUID()

    var services: [LANService] {
        var byName: [String: LANService] = [:]
        for item in results.values.flatMap({ $0 }).sorted(by: { $0.id < $1.id }) {
            byName[item.id] = item
        }
        return byName.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let address = path.gateways.compactMap { endpoint -> String? in
                guard case .hostPort(let host, _) = endpoint, case .ipv4(let ip) = host else { return nil }
                return ip.rawValue.map { String($0) }.joined(separator: ".")
            }.first
            DispatchQueue.main.async {
                guard let self else { return }
                if self.gateway != address || path.status != .satisfied { self.stop() }
                self.wifi = path.status == .satisfied
                self.phoneAddress = self.wifi ? Self.wifiAddress() : nil
                self.gateway = self.wifi ? address : nil
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.tongcore.luci.wifi"))
    }

    func start() {
        stop()
        guard wifi else { return }
        active = true
        let token = generation
        for type in ["_airplay._tcp", "_ipp._tcp", "_googlecast._tcp", "_http._tcp"] {
            let parameters = NWParameters()
            parameters.requiredInterfaceType = .wifi
            let browser = NWBrowser(for: .bonjour(type: type, domain: "local."), using: parameters)
            browser.browseResultsChangedHandler = { [weak self] entries, _ in
                guard let self, self.generation == token else { return }
                self.results[type] = entries.compactMap { result -> LANService? in
                    guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                    return LANService(name: name, kind: type)
                }
            }
            browser.stateUpdateHandler = { [weak self] state in
                guard let self, self.generation == token else { return }
                switch state {
                case .failed(_), .waiting(_):
                    self.error = "部分发现服务不可用，请检查 Wi-Fi 和「设置 → 隐私与安全性 → 本地网络」中的 LuCI 权限。"
                default: break
                }
            }
            browsers.append(browser)
            browser.start(queue: .main)
        }
    }

    func stop() {
        generation = UUID()
        browsers.forEach { $0.cancel() }
        browsers.removeAll()
        results.removeAll()
        error = nil
        active = false
    }

    deinit {
        monitor.cancel()
        browsers.forEach { $0.cancel() }
    }
}

struct FactoryPanel: View {
    @StateObject private var network = HomeNetwork()
    @AppStorage("localServiceAliases") private var data = Data()
    @AppStorage("hg5582a.localName") private var gatewayName = "天翼网关"
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var selected: LANService?
    @State private var draft = ""
    private var aliases: [String:String] {
        (try? JSONDecoder().decode([String:String].self, from: data)) ?? [:]
    }
    private func key(_ service: LANService) -> String {
        (network.gateway ?? "wifi") + "/" + service.id
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 12) {
                        Image(systemName: "wifi.router.fill")
                            .font(.title2).foregroundStyle(.blue)
                            .frame(width: 46, height: 46)
                            .background(Color.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(gatewayName).font(.headline)
                            Text("HG5582A · 本机档案").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            nameDraft = gatewayName
                            editingName = true
                        } label: { Image(systemName: "pencil").accessibilityLabel("修改本机备注") }
                        .buttonStyle(.borderless)
                    }
                    Divider()
                    LabeledContent("手机网络") {
                        Label(network.wifi ? "Wi-Fi 已连接" : "未连接 Wi-Fi", systemImage: "wifi")
                            .foregroundStyle(network.wifi ? Color.green : Color.secondary)
                    }
                    LabeledContent("当前网关", value: network.gateway ?? "未获取")
                    LabeledContent("本机 IP", value: network.phoneAddress ?? "未获取")
                }.font(.subheadline).padding(.vertical, 8).textSelection(.enabled)
            } footer: {
                Text("地址来自当前 Wi-Fi。若中间连接了其他路由器，显示的网关可能不是 HG5582A。")
            }
            Section {
                Button {
                    if network.active { network.stop() } else { network.start() }
                } label: {
                    Label(network.active ? "停止发现" : "发现设备", systemImage: network.active ? "stop.circle" : "antenna.radiowaves.left.and.right")
                }.disabled(!network.wifi)
                if let error = network.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                if network.active && network.services.isEmpty {
                    Text("暂未发现公开服务的设备").foregroundStyle(.secondary)
                }
                ForEach(network.services) { service in
                    Button {
                        draft = aliases[key(service)] ?? ""
                        selected = service
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(aliases[key(service)] ?? service.name).foregroundStyle(.primary)
                                Text(service.label + (aliases[key(service)] == nil ? "" : " · " + service.name))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "pencil")
                        }
                    }
                }
            } header: { Text("局域网设备") } footer: {
                Text("仅显示通过 Bonjour 公告的服务，同一设备可能出现多次。点铅笔添加本机备注，不会修改路由器配置。")
            }
            Section("天翼网关管理") {
                NavigationLink { GatewayManagement(gateway: network.gateway) } label: {
                    Label("标准本地管理 · TR-064", systemImage: "network")
                }
                Label("尚未接入运营商管理接口", systemImage: "lock.shield")
                Text("请在小翼管家中管理设备限速、黑名单和 Wi-Fi 名称及密码。可用功能以网关固件和绑定账号权限为准。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("网关设置")
        .alert("网关本机备注", isPresented: $editingName) {
            TextField("天翼网关", text: $nameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                gatewayName = name.isEmpty ? "天翼网关" : String(name.prefix(32))
            }
        } message: {
            Text("只改变此 App 中的显示名称。")
        }
        .onDisappear { network.stop() }
        .alert("本机备注", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { item in
            TextField("留空可恢复原名", text: $draft)
            Button("保存") {
                var updated = aliases
                let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                updated[key(item)] = value.isEmpty ? nil : value
                if let encoded = try? JSONEncoder().encode(updated) { data = encoded }
            }
            Button("取消", role: .cancel) {}
        } message: { item in Text(item.name) }
    }
}
