# Third-party notices

The Volya VPN iOS app is licensed under the Apache License 2.0 (see `LICENSE`).
The app is built with these third-party components, none of which is stored in this repository:

## amneziawg-apple

[amnezia-vpn/amneziawg-apple](https://github.com/amnezia-vpn/amneziawg-apple) v3.1.5, cloned into
`ThirdParty/` by `scripts/bootstrap.sh`. Provides `WireGuardKit` and the Go backend in
`Sources/WireGuardKitGo`.
Copyright © 2018-2023 WireGuard LLC. MIT License (`third_party/licenses/MIT-amneziawg-apple.txt`).

## amneziawg-go

[amnezia-vpn/amneziawg-go](https://github.com/amnezia-vpn/amneziawg-go) v3.1.20260814, the Go module
compiled into the Packet Tunnel extension through `WireGuardKitGo`.
Copyright (C) 2017-2025 WireGuard LLC. MIT License (`third_party/licenses/MIT-amneziawg-go.txt`).

## GoogleSignIn-iOS

[google/GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS) 10.1.0 or later, fetched by
Swift Package Manager. Apache License 2.0 (`LICENSE`). Its own dependencies are fetched by Swift
Package Manager under the licenses stated in their repositories.

## wstunnel protocol

`PacketTunnel/WssBridge.swift` is an independent implementation of the
[wstunnel](https://github.com/erebe/wstunnel) v11 client protocol; it contains no wstunnel code.
