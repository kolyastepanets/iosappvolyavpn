import Foundation

extension TunnelSpec {
    init(
        session: VpnSessionDTO,
        privateKey: String,
        serverName: String,
        endpoint: String? = nil,
        wss: TransportDTO? = nil,
        handshakeTimeout: TimeInterval? = nil
    ) {
        let iface = session.interface
        let awg = iface.awg
        self.init(
            serverName: serverName,
            privateKey: privateKey,
            addresses: Self.splitList(iface.address),
            dns: Self.splitList(iface.dns),
            mtu: iface.mtu,
            obfuscation: iface.amnezia
                ? Obfuscation(
                    jc: awg.jc, jmin: awg.jmin, jmax: awg.jmax, s1: awg.s1, s2: awg.s2,
                    h1: awg.h1, h2: awg.h2, h3: awg.h3, h4: awg.h4
                )
                : nil,
            peerPublicKey: session.peer.publicKey,
            endpoint: wss.map { "127.0.0.1:\($0.localPort)" } ?? endpoint ?? session.peer.endpoint,
            allowedIPs: Self.splitList(session.peer.allowedIps),
            persistentKeepalive: session.peer.persistentKeepalive,
            handshakeTimeout: handshakeTimeout,
            wss: wss.map { Wss(host: $0.host, port: $0.port, path: $0.path, localPort: $0.localPort, remotePort: $0.remotePort) }
        )
    }
}
