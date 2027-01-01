import SwiftUI
import Network
import WebKit

enum RouterAddress {
    static func parse(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value.contains("://") ? value : "http://" + value),
              let host = url.host?.lowercased(), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil, (1...65535).contains(url.port ?? 80),
              host == "router.ctc" || isPrivate(host) else { return nil }
        return url
    }

    static func isPrivate(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard bytes.count == 4, bytes.map({ String($0) }).joined(separator: ".") == host else { return false }
        return bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
            || (bytes[0] == 192 && bytes[1] == 168)
    }
}

final class GatewayReader: ObservableObject {
    @Published var gateway: String?
    private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ip = path.gateways.compactMap { endpoint -> String? in
                guard case .hostPort(let host, _) = endpoint, case .ipv4(let address) = host else { return nil }
                let text = address.rawValue.map { String($0) }.joined(separator: ".")
                return RouterAddress.isPrivate(text) ? text : nil
            }.first
            DispatchQueue.main.async { self?.gateway = ip }
        }
        monitor.start(queue: DispatchQueue(label: "com.tongcore.luci.gateway"))
    }
    deinit { monitor.cancel() }
}

struct FactoryLogin: View {
    @StateObject private var reader = GatewayReader()
    @State private var manual = ""
    @State private var target: URL?
    private var address: String { manual.isEmpty ? reader.gateway ?? "192.168.2.1" : manual }

    var body: some View {
        Form {
            Section {
                Label(reader.gateway.map { "Wi-Fi 网关  " + $0 } ?? "未获取网关，默认使用 WTA302 地址", systemImage: "wifi")
                    .font(.subheadline)
                TextField(address, text: $manual)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if let url = RouterAddress.parse(address) {
                    Button { target = url } label: {
                        Label("打开管理面板", systemImage: "rectangle.connected.to.line.below")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                } else {
                    Text("请输入局域网 IPv4 地址或 router.ctc，可带 http:// 或 https:// 和端口。").foregroundStyle(.red)
                }
            } header: { Text("路由器地址") } footer: {
                Text("先连接自家 Wi-Fi，确认地址后在原厂网页输入管理密码。HTTP 连接未加密。")
            }
            Section("切换地址") {
                if let ip = reader.gateway { Button("使用自动识别的网关  " + ip) { manual = "" } }
                Button("电信 WTA302  ·  192.168.2.1") { manual = "192.168.2.1" }
                Button("电信管理域名  ·  router.ctc") { manual = "router.ctc" }
            }
            Section("登录后可用右上角菜单定位设置") {
                ForEach(PanelTask.allCases, id: \.self) { item in
                    Label(item.rawValue, systemImage: item.icon)
                }
                Text("实际功能由原厂固件和账号权限决定。更改无线名称或密码后需要重新连接。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("原厂路由器")
        .navigationDestination(isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
            if let target { FactoryBrowser(url: target) }
        }
    }
}

enum PanelTask: String, CaseIterable {
    case devices = "设备管理与改名", speed = "设备限速", block = "拉黑与解除限制"
    case wifi = "修改 Wi-Fi 名称或密码", admin = "修改管理密码"

    var icon: String {
        switch self {
        case .devices: return "laptopcomputer.and.iphone"
        case .speed: return "speedometer"
        case .block: return "hand.raised"
        case .wifi: return "wifi"
        case .admin: return "key"
        }
    }
    var keywords: [String] {
        switch self {
        case .devices: return ["设备管理","终端管理","已连设备","接入设备","我的设备","在线设备"]
        case .speed: return ["限速","带宽控制","网速控制","QoS","设备管理","终端管理"]
        case .block: return ["黑名单","禁止上网","拉黑","访问控制","设备管理","终端管理"]
        case .wifi: return ["无线设置","Wi-Fi设置","WiFi设置","无线网络","无线名称","SSID"]
        case .admin: return ["修改管理密码","登录密码","修改密码","账户管理","系统管理","系统工具"]
        }
    }
    var hint: String {
        switch self {
        case .devices: return "打开设备管理，选择终端，点名称旁的编辑或备注。"
        case .speed: return "选择目标设备，设置上行和下行限速，核对单位后保存。"
        case .block: return "核对设备后选择禁止上网，恢复时从黑名单移除。请勿拉黑本机。"
        case .wifi: return "进入无线设置，修改网络名称或密码。保存后请重新连接 Wi-Fi。"
        case .admin: return "在系统管理中修改登录密码，保存后重新登录后台。"
        }
    }
}

@MainActor
final class PanelSession: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    @Published var message = ""
    @Published var location = ""
    @Published var loading = false
    private var initialHost = ""

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }
    func open(_ url: URL) {
        initialHost = url.host ?? ""
        web.load(URLRequest(url: url, timeoutInterval: 16))
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false && action.request.url?.absoluteString == "about:blank" {
            decisionHandler(.allow); return
        }
        guard let url = action.request.url, RouterAddress.parse(url.absoluteString) != nil,
              let host = url.host, host == initialHost ||
                (["router.ctc","192.168.2.1"].contains(initialHost) && ["router.ctc","192.168.2.1"].contains(host)) else {
            message = "已拦截其他地址。请核实路由器地址后重新打开。"
            decisionHandler(.cancel); return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            web.load(action.request)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        message = ""
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        location = (web.url?.scheme ?? "") + "://" + (web.url?.host ?? "") + (web.url?.port.map { ":\($0)" } ?? "")
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false
        if (error as NSError).code != NSURLErrorCancelled {
            message = error.localizedDescription + " 请检查 Wi-Fi、本地网络权限和管理地址。"
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func locate(_ item: PanelTask) {
        let script = """
        function collect(doc) {
          let nodes = Array.from(doc.querySelectorAll('a,button,li,span,label,td,div,[role=button]'))
            .filter(e => e.childElementCount < 3 && e.getClientRects().length && e.innerText && e.innerText.length < 45);
          for (const frame of doc.querySelectorAll('iframe,frame')) {
            try { if (frame.contentDocument) nodes.push(...collect(frame.contentDocument)); } catch {}
          }
          return nodes;
        }
        const nodes = collect(document);
        for (const word of words) {
          const match = nodes.find(e => e.innerText.replaceAll(' ','').toLowerCase().includes(word.toLowerCase()));
          if (!match) continue;
          match.scrollIntoView({block:'center',inline:'center'});
          match.animate([{outline:'4px solid #ff9500'},{outline:'4px solid transparent'}],{duration:1800,iterations:3});
          return true;
        }
        return false;
        """
        web.callAsyncJavaScript(script, arguments: ["words": item.keywords], in: nil, in: .defaultClient) { [weak self] result in
            let found = (try? result.get()) as? Bool == true
            self?.message = (found ? "已标出相关入口。" : "当前页未找到入口，请登录或展开菜单。") + item.hint
        }
    }

    private func dialog(_ text: String, confirm: Bool, field: String? = nil, reply: @escaping (String?) -> Void) {
        guard var presenter = web.window?.rootViewController else { reply(nil); return }
        while let next = presenter.presentedViewController { presenter = next }
        guard !(presenter is UIAlertController) else { reply(nil); return }
        let alert = UIAlertController(title: location, message: text, preferredStyle: .alert)
        if let field { alert.addTextField { $0.text = field } }
        if confirm { alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in reply(nil) }) }
        alert.addAction(UIAlertAction(title: "确定", style: .default) { [weak alert] _ in
            reply(alert?.textFields?.first?.text ?? "")
        })
        presenter.present(alert, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        dialog(message, confirm: false) { _ in completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        dialog(message, confirm: true) { completionHandler($0 != nil) }
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        dialog(prompt, confirm: true, field: defaultText ?? "", reply: completionHandler)
    }
}

private struct PanelWebView: UIViewRepresentable {
    let session: PanelSession
    let url: URL
    func makeUIView(context: Context) -> WKWebView { session.open(url); return session.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct FactoryBrowser: View {
    let url: URL
    @StateObject private var session = PanelSession()
    var body: some View {
        VStack(spacing: 0) {
            if session.loading { ProgressView().progressViewStyle(.linear) }
            if !session.message.isEmpty {
                HStack {
                    Text(session.message).font(.footnote)
                    Spacer()
                    Button("关闭") { session.message = "" }
                }.padding(12).background(.thinMaterial)
            }
            PanelWebView(session: session, url: url)
        }
        .navigationTitle(session.location.isEmpty ? "原厂后台" : session.location)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(PanelTask.allCases, id: \.self) { item in
                        Button(item.rawValue, systemImage: item.icon) { session.locate(item) }
                    }
                } label: { Label("管理", systemImage: "slider.horizontal.3") }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("后退", systemImage: "chevron.left") { session.web.goBack() }
                Spacer()
                Button("首页", systemImage: "house") { session.open(url) }
                Spacer()
                Button("刷新", systemImage: "arrow.clockwise") {
                    if session.web.url == nil { session.open(url) } else { session.web.reload() }
                }
            }
        }
    }
}
