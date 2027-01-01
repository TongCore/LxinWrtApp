import SwiftUI

struct GatewayManagement: View {
    let gateway: String?
    @State private var address = ""
    @State private var user = ""
    @State private var password = ""
    @State private var client: GatewayClient?
    @State private var services: [GatewayService] = []
    @State private var busy = false
    @State private var error = ""
    @State private var connectedAddress = ""

    var body: some View {
        Form {
            if let client, connectedAddress == gateway {
                Section("已连接 · " + connectedAddress) {
                    ForEach(services) { service in
                        NavigationLink {
                            GatewayDetail(client: client, service: service)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(title(service.kind))
                                Text(service.control.path).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("断开连接", role: .destructive) { disconnect() }
                }
            } else {
                Section {
                    LabeledContent("当前网关", value: gateway ?? "未获取")
                    TextField("设备描述 URL", text: $address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    TextField("本地管理账号", text: $user).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("本地管理密码", text: $password)
                    Button {
                        Task { await connect() }
                    } label: {
                        if busy { ProgressView() } else { Text("读取网关支持的功能") }
                    }.disabled(busy || gateway == nil || address.isEmpty)
                } header: { Text("标准 TR-064 服务") } footer: {
                    Text("仅在运营商明确提供本地 TR-064 地址时使用。HG5582A 兼容性未确认。请勿输入小翼管家账号或宽带密码。仅在可信 Wi-Fi 下操作，HTTP 不加密。")
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle("本地管理").navigationBarTitleDisplayMode(.inline)
        .onChange(of: gateway) { _,_ in disconnect(); address = ""; user = "" }
    }

    private func title(_ kind: String) -> String {
        switch kind {
        case "DeviceInfo": return "系统信息"
        case "DeviceConfig": return "网关维护"
        case "Hosts": return "终端列表"
        case "WLANConfiguration": return "无线网络"
        default: return "外网连接"
        }
    }

    private func disconnect() {
        client = nil
        services = []
        password = ""
        error = ""
    }

    @MainActor private func connect() async {
        busy = true
        error = ""
        defer { busy = false; password = "" }
        do {
            let api = try GatewayClient(address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                                        gateway: gateway, user: user, password: password)
            let list = try await api.load()
            services = list
            connectedAddress = api.root.host ?? ""
            client = api
        } catch { self.error = error.localizedDescription }
    }
}

struct GatewayDetail: View {
    let client: GatewayClient
    let service: GatewayService
    @State private var fields = [String:String]()
    @State private var hosts = [[String:String]]()
    @State private var name = ""
    @State private var pending = ""
    @State private var busy = false
    @State private var message = ""
    private let labels = ["NewModelName":"网关型号","NewManufacturer":"厂商","NewSoftwareVersion":"软件版本",
                          "NewHardwareVersion":"硬件版本","NewUpTime":"运行时间（秒）","NewSSID":"Wi-Fi 名称",
                          "NewChannel":"信道","NewStatus":"状态","NewConnectionStatus":"连接状态",
                          "NewExternalIPAddress":"外网地址","NewUptime":"连接时长（秒）","NewEnable":"启用状态",
                          "NewHostNumberOfEntries":"终端记录数","NewTotalAssociations":"无线连接数"]
    private var readable: String? {
        switch service.kind {
        case "Hosts": return "GetHostNumberOfEntries"
        case "WANIPConnection", "WANPPPConnection": return "GetStatusInfo"
        case "DeviceConfig": return nil
        default: return "GetInfo"
        }
    }
    private var validName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        name.utf8.count <= 32 && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    var body: some View {
        Form {
            Section(client.root.host ?? "网关") {
                if busy { ProgressView() }
                if !message.isEmpty { Text(message).font(.subheadline) }
                ForEach(fields.keys.sorted(), id: \.self) { key in
                    LabeledContent(labels[key] ?? key, value: fields[key] ?? "")
                }
                if let readable, service.actions.contains(readable) {
                    Button("刷新状态") { Task { await refresh() } }
                }
            }
            if !hosts.isEmpty {
                Section("终端记录 · 最多显示 128 条") {
                    ForEach(hosts.indices, id: \.self) { index in
                        let host = hosts[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(host["NewHostName"] ?? "未命名设备").font(.headline)
                            Text([host["NewIPAddress"], host["NewMACAddress"]].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).textSelection(.enabled)
                            if let state = host["NewActive"] {
                                Text(["1","true"].contains(state.lowercased()) ? "在线" : "离线").font(.caption)
                            }
                        }
                    }
                }
            }
            if service.kind == "WLANConfiguration", service.actions.contains("SetSSID"), fields["NewSSID"] != nil {
                Section("修改此无线网络") {
                    TextField("新 Wi-Fi 名称", text: $name).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Text("\(name.utf8.count) / 32 字节").font(.caption)
                    Button("保存新名称") { pending = "SetSSID" }.disabled(!validName || name == fields["NewSSID"])
                }
            }
            if service.kind == "DeviceConfig", service.actions.contains("Reboot") {
                Section { Button("立即重启网关", role: .destructive) { pending = "Reboot" } }
            }
        }
        .disabled(busy)
        .navigationTitle("网关管理").navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .alert(pending == "Reboot" ? "确定重启网关？" : "将无线名称改为“" + name + "”？",
               isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = "" } }),
               presenting: pending) { action in
            Button("取消", role: .cancel) {}
            Button("确认", role: .destructive) { Task { await apply(action) } }
        } message: { _ in Text("目标 " + (client.root.host ?? "") + "。网络可能中断，请确保其他用户不受影响。") }
    }

    @MainActor private func refresh() async {
        guard let action = readable, service.actions.contains(action) else {
            if !service.actions.contains("Reboot") { message = "该服务没有提供当前版本支持的管理操作。" }
            return
        }
        busy = true
        defer { busy = false }
        message = ""
        fields = [:]
        hosts = []
        do {
            let result = try await client.call(service, action)
            fields = result.filter { labels[$0.key] != nil }
            name = fields["NewSSID"] ?? ""
            if service.actions.contains("GetExternalIPAddress") {
                let ip = try await client.call(service, "GetExternalIPAddress")
                fields["NewExternalIPAddress"] = ip["NewExternalIPAddress"]
            }
            if service.kind == "Hosts", service.actions.contains("GetGenericHostEntry"),
               let count = Int(result["NewHostNumberOfEntries"] ?? "") {
                for index in 0..<min(128, max(0, count)) {
                    try Task.checkCancellation()
                    let row = try await client.call(service, "GetGenericHostEntry", [("NewIndex",String(index))])
                    hosts.append(row)
                }
            }
        } catch { message = "状态读取未完成：" + error.localizedDescription }
    }

    @MainActor private func apply(_ action: String) async {
        guard !busy, action == "Reboot" || (action == "SetSSID" && validName) else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await client.call(service, action, action == "Reboot" ? [] : [("NewSSID",name)])
            message = action == "Reboot" ? "网关已接受重启请求，请等待网络恢复。" : "网关已接受修改，请重新连接并刷新确认。"
        } catch { message = "未收到确认，请核对网关状态后再操作。" + error.localizedDescription }
    }
}
