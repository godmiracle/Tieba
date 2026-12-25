#!/bin/bash
# Main-only development packaging. Local device tests and approval precede
# merge; this job never signs, starts a simulator, or publishes a release.
set -euo pipefail

[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REF:-}" == refs/heads/main &&
   "${GITHUB_EVENT_NAME:-}" == push ]] || { echo "Only main push packaging is supported" >&2; exit 2; }
[[ $# == 1 && -n "${RUNNER_TEMP:-}" && -n "${GITHUB_OUTPUT:-}" &&
   -n "${GITHUB_SHA:-}" && -n "${GITHUB_RUN_ID:-}" && -n "${GITHUB_RUN_ATTEMPT:-}" ]] || exit 2

repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"
commit="$(git rev-parse HEAD)"
[[ "$commit" == "$GITHUB_SHA" ]] || { echo "Checked-out commit mismatch" >&2; exit 1; }
[[ -d "${DEVELOPER_DIR:-/nonexistent}" ]] || { echo "Validated Xcode 27.3 is unavailable on runner" >&2; exit 1; }
xcode_version="$(xcodebuild -version)"
sdk_version="$(xcrun --sdk iphoneos --show-sdk-version)"
printf '%s\niPhoneOS SDK %s\n' "$xcode_version" "$sdk_version"
[[ "$xcode_version" == $'Xcode 27.3\nBuild version 27C47' && "$sdk_version" == 27.3 ]] ||
  { echo "Runner toolchain differs from the locally validated Xcode 27.3/27C47; update only after verification" >&2; exit 1; }

# All temporary files are owned by this hosted job. Never delete another
# directory or fall back to a developer's internal DerivedData.
[[ "$1" == "$RUNNER_TEMP/tieba-unsigned" ]] || { echo "Unexpected output directory" >&2; exit 2; }
mkdir -p "$1"
output="$(cd "$1" && pwd -P)"
runner_temp="$(cd "$RUNNER_TEMP" && pwd -P)"
[[ "$output" == "$runner_temp/"* ]] || { echo "Output must be under RUNNER_TEMP" >&2; exit 2; }
[[ -z "$(ls -A "$output")" ]] || { echo "Nonempty output directory" >&2; exit 2; }
work="$(mktemp -d "$output/work.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT

# Read both app target configs, validate invariant instead of inventing
# version/build metadata or mutating it during packaging.
plutil -convert json -o "$work/project.json" Tieba.xcodeproj/project.pbxproj
versions="$(python3 - "$work/project.json" <<'PY'
import json, re, sys
p=json.load(open(sys.argv[1]))
objects=p["objects"]
targets=[objects[t] for t in objects[p["rootObject"]]["targets"]]
target=next(t for t in targets if t["name"]=="Tieba" and t["productType"]=="com.apple.product-type.application")
configs=[objects[c] for c in objects[target["buildConfigurationList"]]["buildConfigurations"]]
def values(c):
    s=c["buildSettings"]
    return str(s["MARKETING_VERSION"]), str(s["CURRENT_PROJECT_VERSION"]), s["PRODUCT_BUNDLE_IDENTIFIER"]
items={c["name"]:values(c) for c in configs}
assert set(items)=={"Debug","Release"} and items["Debug"]==items["Release"], "App configurations disagree"
version,build,bundle=items["Release"]
assert re.fullmatch(r"0\.[0-9]+\.[0-9]+",version), "Expected a 0.x development version"
assert re.fullmatch(r"[1-9][0-9]*",build), "Expected a positive integer build"
assert bundle=="com.godmiracle.Tieba", "Unexpected bundle identity"
print(version,build)
PY
)"
read -r version build <<< "$versions"

# Lock package versions to the checked-in Package.resolved.
xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$work/DerivedData" \
  -clonedSourcePackagesDirPath "$work/SourcePackages" \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY= DEVELOPMENT_TEAM= build

app="$work/DerivedData/Build/Products/Release-iphoneos/Tieba.app"
plist="$app/Info.plist"
test -f "$plist"
read_plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
[[ "$(read_plist CFBundleIdentifier)" == com.godmiracle.Tieba &&
   "$(read_plist CFBundlePackageType)" == APPL &&
   "$(read_plist CFBundleShortVersionString)" == "$version" &&
   "$(read_plist CFBundleVersion)" == "$build" &&
   "$(read_plist CFBundleSupportedPlatforms:0)" == iPhoneOS &&
   "$(read_plist MinimumOSVersion)" == 27.0 &&
   "$(read_plist CFBundleExecutable)" == Tieba ]]
test -f "$app/Tieba"
[[ "$(xcrun lipo -archs "$app/Tieba")" == arm64 ]]
xcrun vtool -show-build "$app/Tieba" | grep -Eq '^[[:space:]]*platform[[:space:]]+IOS[[:space:]]*$'
# Never label a signed app unsigned. Reject signing material anywhere in the bundle.
[[ -z "$(find "$app" \( -name embedded.mobileprovision -o -name _CodeSignature \) -print -quit)" ]]
if codesign --display "$app" >/dev/null 2>&1; then
  echo "Unexpected executable signature; refusing unsigned IPA label" >&2
  exit 1
fi

mkdir "$work/Payload"
ditto "$app" "$work/Payload/Tieba.app"
filename="Tieba-$version-$build-unsigned-${commit:0:12}.ipa"
ipa="$work/$filename"
(cd "$work" && /usr/bin/zip -qry "$ipa" Payload)
/usr/bin/unzip -tq "$ipa"
python3 - "$ipa" "$version" "$build" <<'PY'
import plistlib,sys,zipfile
path,version,build=sys.argv[1:]
with zipfile.ZipFile(path) as z:
    names=z.namelist()
    prefix="Payload/Tieba.app/"
    assert all(n=="Payload/" or n.startswith(prefix) for n in names)
    assert not any(".." in n.split("/") for n in names)
    assert prefix+"Info.plist" in names
    info=plistlib.loads(z.read(prefix+"Info.plist"))
    assert info["CFBundleIdentifier"]=="com.godmiracle.Tieba"
    assert info["CFBundleShortVersionString"]==version and info["CFBundleVersion"]==build
    assert info["MinimumOSVersion"]=="27.0" and "iPhoneOS" in info["CFBundleSupportedPlatforms"]
    assert prefix+info["CFBundleExecutable"] in names
    assert not any("/_CodeSignature/" in n or n.endswith("/embedded.mobileprovision") for n in names)
print("Verified IPA payload, bundle metadata, and absence of provisioning/signature files")
PY

mv "$ipa" "$output/$filename"
(cd "$output" && shasum -a 256 "$filename" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
python3 - "$output" "$filename" "$version" "$build" "$commit" "$xcode_version" "$sdk_version" <<'PY'
import json, os, pathlib, sys
directory, filename, version, build, commit, xcode, sdk = sys.argv[1:]
root=pathlib.Path(directory)
sha=(root/"SHA256SUMS").read_text().split()[0]
manifest={
    "artifact":filename, "sha256":sha, "version":version, "build":build,
    "bundleIdentifier":"com.godmiracle.Tieba", "commit":commit,
    "xcode":xcode, "iphoneOSSDK":sdk, "architecture":"arm64", "minimumOS":"27.0",
    "signed":False, "requiresSigning":True, "cloudVerification":"unsigned build and package verification; not a physical device test",
    "workflowRun":os.environ["GITHUB_RUN_ID"], "runAttempt":os.environ["GITHUB_RUN_ATTEMPT"]
}
(root/"manifest.json").write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+"\n")
PY
echo "artifact_name=Tieba-$version-$build-unsigned-${commit:0:12}-run-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT" >> "$GITHUB_OUTPUT"
