#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

AWG_REPO="https://github.com/amnezia-vpn/amneziawg-apple.git"
AWG_REF="v3.1.5"
AWG_DIR="ThirdParty/amneziawg-apple"

for tool in git go xcodegen; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: '$tool' not found. Install with: brew install $tool" >&2
    exit 1
  fi
done

if [ ! -d "$AWG_DIR/.git" ]; then
  git clone --depth 1 --branch "$AWG_REF" "$AWG_REPO" "$AWG_DIR"
else
  current="$(git -C "$AWG_DIR" describe --tags --exact-match 2>/dev/null || true)"
  if [ "$current" != "$AWG_REF" ]; then
    git -C "$AWG_DIR" fetch --depth 1 origin "refs/tags/$AWG_REF:refs/tags/$AWG_REF"
    git -C "$AWG_DIR" checkout --quiet "$AWG_REF"
  fi
fi

if [ ! -f Config/Local.xcconfig ]; then
  cp Config/Local.xcconfig.example Config/Local.xcconfig
  echo "Created Config/Local.xcconfig — set DEVELOPMENT_TEAM and GOOGLE_IOS_CLIENT_ID_PREFIX."
fi

xcodegen generate
echo "Done. Open VolyaVPN.xcodeproj"
