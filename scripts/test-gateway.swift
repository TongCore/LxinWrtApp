import Foundation

struct RouterError: Error {
    let message: String
    init(_ value: String) { message = value }
}

@main struct GatewayTests {
    static func main() throws {
        let doc = try GatewayXML.parse(Data("""
        <root><serviceList><service><serviceType>urn:dslforum-org:service:Hosts:1</serviceType><controlURL>/hosts</controlURL></service>
        <service><serviceType>urn:dslforum-org:service:DeviceConfig:1</serviceType><controlURL>/config</controlURL></service></serviceList></root>
        """.utf8))
        precondition(doc.services.map { $0["controlURL"] } == ["/hosts","/config"])
        let scpd = try GatewayXML.parse(Data("<scpd><action><name>GetInfo</name><argument><name>NewSSID</name></argument></action></scpd>".utf8))
        precondition(scpd.actions == ["GetInfo"])
        let soap = try GatewayXML.parse(Data("""
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetInfoResponse xmlns:u="urn:dslforum-org:service:WLANConfiguration:1"><NewSSID>A &amp; B</NewSSID></u:GetInfoResponse></s:Body></s:Envelope>
        """.utf8))
        precondition(soap.responses.contains("GetInfoResponse") && soap.fields["NewSSID"] == "A & B")
        for address in ["https://other.invalid/test", "http://192.168.1.1/", "http://user@192.168.1.1/config"] {
            let invalid = try? GatewayClient(address: address, gateway: "192.168.1.1", user: "", password: "")
            precondition(invalid == nil)
        }
        print("Gateway XML and URL validation passed")
    }
}
