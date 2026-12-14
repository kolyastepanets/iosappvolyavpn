#!/bin/sh
set -eu

ACTION_NAME="${1:-build}"
GO_DIR="$PROJECT_DIR/ThirdParty/amneziawg-apple/Sources/WireGuardKitGo"
OUT_DIR="${CONFIGURATION_BUILD_DIR:?}"
STUB_DIR="${CONFIGURATION_TEMP_DIR:?}/wireguard-go-stub"

if [ ! -f "$GO_DIR/Makefile" ]; then
  echo "error: amneziawg-apple is missing. Run scripts/bootstrap.sh"
  exit 1
fi

if [ "${PLATFORM_NAME:-}" = "iphonesimulator" ]; then
  if [ "$ACTION_NAME" = "clean" ]; then
    rm -rf "$STUB_DIR" "$OUT_DIR/libwg-go.a"
    exit 0
  fi
  mkdir -p "$STUB_DIR" "$OUT_DIR"
  archives=""
  for arch in ${ARCHS:-arm64}; do
    xcrun --sdk iphonesimulator clang \
      -target "$arch-apple-ios${IPHONEOS_DEPLOYMENT_TARGET:-16.0}-simulator" \
      -isysroot "$SDKROOT" \
      -I "$GO_DIR" \
      -c "$PROJECT_DIR/scripts/wireguard-go-stub.c" \
      -o "$STUB_DIR/stub-$arch.o"
    libtool -static -o "$STUB_DIR/libwg-go-$arch.a" "$STUB_DIR/stub-$arch.o"
    archives="$archives $STUB_DIR/libwg-go-$arch.a"
  done
  lipo -create $archives -output "$OUT_DIR/libwg-go.a"
  echo "warning: Simulator build links a stub WireGuard backend; the VPN tunnel only works on a real device."
  exit 0
fi

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/local/go/bin:$HOME/go/bin:$PATH"
export GOTOOLCHAIN=local

if ! command -v go >/dev/null 2>&1; then
  echo "error: Go toolchain not found. Install it with: brew install go"
  exit 1
fi

go_version="$(go env GOVERSION)"
go_minor="$(echo "$go_version" | sed -E 's/^go1\.([0-9]+).*/\1/')"
case "$go_minor" in
  ''|*[!0-9]*) ;;
  *)
    if [ "$go_minor" -lt 26 ]; then
      echo "error: amneziawg-apple needs Go 1.26+, found $go_version. Run: brew upgrade go"
      exit 1
    fi
    ;;
esac

echo "Building WireGuard Go bridge with $go_version (first build downloads modules and takes several minutes)"
cd "$GO_DIR"
exec /usr/bin/make "$ACTION_NAME"
