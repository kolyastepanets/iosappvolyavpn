import Foundation

extension TunnelSpec {
    init(session: VpnSessionDTO, privateKey: String, serverName: String) {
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
            endpoint: session.peer.endpoint,
            allowedIPs: Self.splitList(session.peer.allowedIps),
            persistentKeepalive: session.peer.persistentKeepalive
        )
    }
}
