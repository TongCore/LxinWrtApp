import Foundation

// Read only named elements from TR-064 device, SCPD and SOAP documents.
final class GatewayXML: NSObject, XMLParserDelegate {
    var fields = [String:String]()
    var services = [[String:String]]()
    var actions = Set<String>()
    var responses = Set<String>()
    private var service: [String:String]?
    private var path = [String]()
    private var text = ""

    static func parse(_ data: Data) throws -> GatewayXML {
        let doc = GatewayXML()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = doc
        guard parser.parse(), doc.path.isEmpty else { throw RouterError("响应不是有效的 TR-064 文档") }
        return doc
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String:String] = [:]) {
        if path.last == "Body" { responses.insert(elementName) }
        path.append(elementName)
        if path.count > 64 { parser.abortParsing() }
        if elementName == "service" { service = [:] }
        text = ""
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        path.removeLast()
        if name == "service", let record = service { services.append(record); service = nil }
        if !value.isEmpty {
            fields[name] = value
            if path.last == "service" { service?[name] = value }
            if path.last == "action", name == "name" { actions.insert(value) }
        }
        text = ""
    }
}

struct GatewayService: Identifiable {
    let type: String
    let control: URL
    let actions: Set<String>
    var id: String { type + control.absoluteString }
    var kind: String { String(type.split(separator: ":").dropLast().last ?? "") }
}

private final class GatewayAuth: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let user: String
    let password: String
    init(_ user: String, _ password: String) { self.user = user; self.password = password }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        let method = space.authenticationMethod
        guard !space.isProxy(), challenge.previousFailureCount == 0, !user.isEmpty,
              method == NSURLAuthenticationMethodHTTPDigest ||
                (method == NSURLAuthenticationMethodHTTPBasic && space.protocol == "https") else {
            completionHandler(.performDefaultHandling, nil); return
        }
        completionHandler(.useCredential, URLCredential(user: user, password: password, persistence: .none))
    }
}

final class GatewayClient {
    let root: URL
    private let session: URLSession
    init(address: String, gateway: String?, user: String, password: String) throws {
        guard let gateway, let root = URL(string: address), root.host == gateway,
              ["http","https"].contains(root.scheme ?? ""), root.user == nil, root.password == nil,
              !root.path.isEmpty, root.path != "/" else {
            throw RouterError("请填写当前 Wi-Fi 网关提供的完整 TR-064 设备描述 URL，包含协议、端口和路径。")
        }
        self.root = root
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        config.urlCredentialStorage = nil
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: GatewayAuth(user, password), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    private func local(_ path: String) -> URL? {
        guard let url = URL(string: path, relativeTo: root)?.absoluteURL, url.scheme == root.scheme,
              url.host == root.host, url.port == root.port, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private func fetch(_ request: URLRequest) async throws -> GatewayXML {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw RouterError("无效响应") }
        if [401,403].contains(http.statusCode) { throw RouterError("管理账号或权限不符，请核实本地服务授权。") }
        var body = Data()
        for try await byte in bytes {
            guard body.count < 1048576 else { bytes.task.cancel(); throw RouterError("网关响应超出限制") }
            body.append(byte)
        }
        guard http.statusCode == 200 else {
            let detail = (try? GatewayXML.parse(body))?.fields["errorDescription"] ?? ""
            throw RouterError("网关请求失败（HTTP \(http.statusCode)）" + detail)
        }
        let doc = try GatewayXML.parse(body)
        if let fault = doc.fields["faultstring"] { throw RouterError(fault) }
        return doc
    }

    func load() async throws -> [GatewayService] {
        let device = try await fetch(URLRequest(url: root))
        var result = [GatewayService]()
        for item in device.services.prefix(100) {
            guard let type = item["serviceType"],
                  type.range(of: #"^urn:(dslforum-org|schemas-upnp-org):service:(DeviceInfo|DeviceConfig|Hosts|WLANConfiguration|WANIPConnection|WANPPPConnection):[0-9]+$"#, options: .regularExpression) != nil,
                  let control = item["controlURL"].flatMap(local),
                  let description = item["SCPDURL"].flatMap(local),
                  let spec = try? await fetch(URLRequest(url: description)), !spec.actions.isEmpty,
                  !result.contains(where: { $0.type == type && $0.control == control }) else { continue }
            result.append(GatewayService(type: type, control: control, actions: spec.actions))
        }
        guard !result.isEmpty else { throw RouterError("未找到兼容的本地服务。普通网页地址和小翼管家登录地址不能用于此处。") }
        return result
    }

    func call(_ service: GatewayService, _ action: String, _ args: [(String,String)] = []) async throws -> [String:String] {
        guard service.actions.contains(action) else { throw RouterError("该网关未声明此功能") }
        let parameters = args.map { key, raw in
            let value = raw.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            return "<\(key)>\(value)</\(key)>"
        }.joined()
        var request = URLRequest(url: service.control)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(service.type)#\(action)\"", forHTTPHeaderField: "SOAPAction")
        request.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
        <s:Body><u:\(action) xmlns:u="\(service.type)">\(parameters)</u:\(action)></s:Body></s:Envelope>
        """.utf8)
        let response = try await fetch(request)
        guard response.responses.contains(action + "Response") else { throw RouterError("未收到网关的操作确认") }
        return response.fields
    }
}
