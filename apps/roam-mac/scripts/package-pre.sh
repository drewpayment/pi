#!/bin/bash
# Build the fork's ad-hoc signed Apple Silicon ZIP. No Apple account, feed or upstream publishing keys.
# Usage: scripts/package-pre.sh <pieces folder> <new output folder>
set -euo pipefail
[[ $# == 2 && ! -e $2 ]] || {
	echo 'Expected a pieces folder and a new output folder' >&2; exit 1
}
pieces=$(cd "$1" && pwd -P)
mkdir -p "$2"
out=$(cd "$2" && pwd -P)
cd "$(dirname "$0")/.."
export PI_VARIANT=pre DEVELOPMENT_TEAM='' CODE_SIGN_IDENTITY='' PI_FEED_URL='' PI_SPARKLE_PUBLIC_KEY=''
app='Pi Roam Pre.app'
zip=Pi-Roam-Pre-arm64.zip
scripts/payload.sh "$pieces"
scripts/build-app.sh
cp ../../LICENSE "build/$app/Contents/Resources/LICENSE"
scripts/sign-app.sh "build/$app"
sha=$(scripts/app-zip.sh pack "build/$app" "$out/$zip")
work=$(mktemp -d /tmp/pre.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
copy=$(scripts/app-zip.sh unpack "$out/$zip" "$sha" "$work/expanded")
codesign --verify --deep --strict "$copy"
info="$copy/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$info") == com.drewpayment.pi-roam-pre ]]
[[ $(plutil -extract CFBundleDisplayName raw "$info") == 'Pi Roam Pre' ]]
for key in SUFeedURL SUPublicEDKey PiCheckout; do
	value=$(plutil -extract "$key" raw "$info")
	[[ -z $value ]] || {
		echo "Unexpected $key in Pre" >&2; exit 1
	}
done
cmp ../../LICENSE "$copy/Contents/Resources/LICENSE"
scripts/smoke-app.sh "$copy"
printf '%s  %s\n' "$sha" "$zip" >"$out/SHA256SUMS"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
