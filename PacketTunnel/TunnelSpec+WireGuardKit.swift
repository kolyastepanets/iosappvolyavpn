import Foundation
import WireGuardKit

enum TunnelSpecError: Error {
    case missing
    case invalid(String)
}

extension TunnelSpec {
    func tunnelConfiguration() throws -> TunnelConfiguration {
        guard let privateKey = PrivateKey(base64Key: privateKey) else {
            throw TunnelSpecError.invalid("private key")
        }

        var interface = InterfaceConfiguration(privateKey: privateKey)
        interface.addresses = try addresses.map { value in
            guard let range = IPAddressRange(from: value) else { throw TunnelSpecError.invalid("address \(value)") }
            return range
        }
        interface.dns = try dns.map { value in
            guard let server = DNSServer(from: value) else { throw TunnelSpecError.invalid("dns \(value)") }
            return server
        }
        if mtu > 0 {
            interface.mtu = try Self.uint16(mtu, "mtu")
        }
        if let obfuscation {
            interface.junkPacketCount = try Self.uint16(obfuscation.jc, "jc")
            interface.junkPacketMinSize = try Self.uint16(obfuscation.jmin, "jmin")
            interface.junkPacketMaxSize = try Self.uint16(obfuscation.jmax, "jmax")
            interface.initPacketJunkSize = try Self.uint16(obfuscation.s1, "s1")
            interface.responsePacketJunkSize = try Self.uint16(obfuscation.s2, "s2")
            interface.initPacketMagicHeader = obfuscation.h1
            interface.responsePacketMagicHeader = obfuscation.h2
            interface.underloadPacketMagicHeader = obfuscation.h3
            interface.transportPacketMagicHeader = obfuscation.h4
        }

        guard let peerKey = PublicKey(base64Key: peerPublicKey) else {
            throw TunnelSpecError.invalid("peer public key")
        }
        var peer = PeerConfiguration(publicKey: peerKey)
        guard let resolvedEndpoint = Endpoint(from: endpoint) else {
            throw TunnelSpecError.invalid("endpoint \(endpoint)")
        }
        peer.endpoint = resolvedEndpoint
        peer.allowedIPs = try allowedIPs.map { value in
            guard let range = IPAddressRange(from: value) else { throw TunnelSpecError.invalid("allowed ip \(value)") }
            return range
        }
        if persistentKeepalive > 0 {
            peer.persistentKeepAlive = String(persistentKeepalive)
        }

        return TunnelConfiguration(name: "volya", interface: interface, peers: [peer])
    }

    private static func uint16(_ value: Int, _ field: String) throws -> UInt16 {
        guard let result = UInt16(exactly: value) else { throw TunnelSpecError.invalid(field) }
        return result
    }
}
