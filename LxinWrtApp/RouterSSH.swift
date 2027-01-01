import Foundation
import CryptoKit
import Citadel
import NIOCore
import NIOSSH

enum LoginMode: String, CaseIterable {
    case web = "ubus", password = "SSH 密码", key = "SSH 私钥"
}

struct RouterError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class HostCheck: NIOSSHClientServerAuthenticationDelegate {
    let id: String
    let report: @Sendable (String) -> Void

    init(id: String, report: @escaping @Sendable (String) -> Void) {
        self.id = id
        self.report = report
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise promise: EventLoopPromise<Void>) {
        let fields = String(openSSHPublicKey: hostKey).split(separator: " ")
        guard fields.count >= 2, let bytes = Data(base64Encoded: String(fields[1])) else {
            promise.fail(RouterError("主机密钥无效"))
            return
        }
        let fingerprint = "SHA256:" + Data(SHA256.hash(data: bytes)).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        if UserDefaults.standard.string(forKey: id) == fingerprint {
            promise.succeed(())
        } else {
            report(fingerprint)
            promise.fail(RouterError("请核对主机指纹"))
        }
    }
}

final class RouterSSH {
    let connection: SSHClient
    init(_ connection: SSHClient) { self.connection = connection }

    static func open(host: String, port: Int, user: String, password: String,
                     key: String?, check: HostCheck) async throws -> RouterSSH {
        let auth: SSHAuthenticationMethod
        if let key {
            do {
                let secret = try Curve25519.Signing.PrivateKey(sshEd25519: key,
                    decryptionKey: password.isEmpty ? nil : Data(password.utf8))
                auth = .ed25519(username: user, privateKey: secret)
            } catch { throw RouterError("请检查 OpenSSH Ed25519 私钥和密钥口令") }
        } else {
            auth = .passwordBased(username: user, password: password)
        }
        return try await RouterSSH(SSHClient.connect(host: host, port: port,
            authenticationMethod: auth, hostKeyValidator: .custom(check),
            reconnect: .never, connectTimeout: .seconds(12)))
    }

    func close() async { try? await connection.close() }

    private func run(_ command: String) async throws -> Data {
        let buffer = try await connection.executeCommand(command, maxResponseSize: 1048576, mergeStreams: false)
        return Data(buffer.readableBytesView)
    }

    func call(_ object: String, _ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        let name = object + " " + method
        guard ["system board", "system info", "network.device status", "luci-rpc getDHCPLeases",
               "iwinfo devices", "iwinfo info", "iwinfo assoclist"].contains(name) else {
            throw RouterError("不支持的状态请求")
        }
        if name == "luci-rpc getDHCPLeases" {
            let data = try await run("cat /tmp/dhcp.leases")
            let rows = String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line -> [String:String]? in
                let parts = line.split(separator: " ")
                guard parts.count >= 4 else { return nil }
                return ["macaddr": String(parts[1]), "ipaddr": String(parts[2]), "hostname": String(parts[3])]
            }
            return ["dhcp_leases": rows]
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: params), as: UTF8.self)
        let quoted = json.replacingOccurrences(of: "'", with: "'\"'\"'")
        let data = try await run("ubus call " + name + " '" + quoted + "'")
        guard let result = try JSONSerialization.jsonObject(with: data) as? [String:Any] else {
            throw RouterError("请确认路由器支持本地 ubus")
        }
        return result
    }

    func install() async throws -> String {
        let result = try await run("""
        {
          [ "$(id -u)" = 0 ] || { echo '需要 root 权限'; exit 1; }
          [ -f /etc/openwrt_release ] || { echo '未检测到 OpenWrt'; exit 1; }
          if command -v apk >/dev/null; then
            apk update && apk add luci-ssl
          elif command -v opkg >/dev/null; then
            opkg update && opkg install luci-ssl
          else
            echo '没有 apk 或 opkg'; exit 1
          fi && /etc/init.d/uhttpd enable && /etc/init.d/uhttpd restart && echo LX_INSTALL_OK
        } 2>&1
        """)
        let output = String(decoding: result, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard output.hasSuffix("LX_INSTALL_OK") else { throw RouterError(String(output.suffix(600))) }
        return "LuCI 已安装，uHTTPd 已启动。请在可信内网检查 HTTPS 管理页面。"
    }
}
