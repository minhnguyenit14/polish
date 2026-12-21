#!/bin/zsh
# Builds Polish.app in ./build and signs it locally.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/build/Polish.app"
CONTENTS="$APP/Contents"

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

swiftc \
  -O \
  -target arm64-apple-macos26.0 \
  -framework AppKit \
  -framework SwiftUI \
  -framework Carbon \
  -framework FoundationModels \
  -framework ServiceManagement \
  -o "$CONTENTS/MacOS/Polish" \
  "$ROOT"/Sources/Polish/*.swift

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

codesign --force --sign - --identifier com.anandrew.polish "$APP"

echo "Built $APP"
