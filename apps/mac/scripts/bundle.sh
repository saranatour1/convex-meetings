#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
configuration="${CONFIGURATION:-release}"
convex_url="${CONVEX_URL:-https://happy-otter-123.convex.cloud}"
site_url="${SITE_URL:-https://convex-meetings.stream}"
app="$root/build/Meetings.app"

cd "$root"
swift build -c "$configuration" --product Meetings
binary="$(swift build -c "$configuration" --show-bin-path)/Meetings"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Meetings"
sed -e "s#\$(CONVEX_URL)#$convex_url#" -e "s#\$(SITE_URL)#$site_url#" Info.plist > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" > /dev/null
codesign --force --sign - --timestamp=none "$app"

echo "$app"
echo "Convex: $convex_url"
echo "Site:   $site_url"
