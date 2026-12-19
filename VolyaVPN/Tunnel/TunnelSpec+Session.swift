import Foundation

extension TunnelSpec {
    init(
        session: VpnSessionDTO,
        privateKey: String,
        serverName: String,
        serverId: Int? = nil,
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
            endpoint: wss.map { Self.loopbackEndpoint(port: $0.localPort) } ?? endpoint ?? session.peer.endpoint,
            allowedIPs: Self.splitList(session.peer.allowedIps),
            persistentKeepalive: session.peer.persistentKeepalive,
            handshakeTimeout: handshakeTimeout,
            wss: wss.map { Wss($0) },
            peerId: session.peerId,
            serverId: serverId,
            routes: Self.routes(for: session)
        )
    }

    static func routes(for session: VpnSessionDTO) -> [Route] {
        let plan = ConnectPlan.routes(for: session)
        return plan.indices.map { index in
            let route = plan[index]
            let wss = route.wssTransport
            return Route(
                transport: route.transportName,
                endpoint: wss.map { loopbackEndpoint(port: $0.localPort) } ?? route.endpointOverride ?? session.peer.endpoint,
                wss: wss.map { Wss($0) },
                handshakeTimeout: ConnectPlan.timeout(routes: plan, index: index)
            )
        }
    }
}

extension TunnelSpec.Wss {
    init(_ transport: TransportDTO) {
        self.init(
            host: transport.host,
            port: transport.port,
            path: transport.path,
            localPort: transport.localPort,
            remotePort: transport.remotePort
        )
    }
}
