#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="CleanThyMac"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICONSET_DIR="${DIST_DIR}/AppIcon.iconset"
BASE_PNG="${DIST_DIR}/AppIcon-1024.png"

SWIFT_BUILD_ARGS=(-c release -Xlinker -dead_strip)
SWIFT_SCRIPT_ARGS=()

# Work around Apple CommandLineTools leftover duplicate modulemap / stale private.swiftinterface if present.
# Only applies when the active toolchain is actually Command Line Tools; full Xcode toolchains are left untouched.
CLT_SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"
CLT_SWIFT_LIB="/Library/Developer/CommandLineTools/usr/lib/swift"
if [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" \
    && -f "${CLT_SWIFT_INC}/module.modulemap" \
    && -f "${CLT_SWIFT_INC}/bridging.modulemap" ]]; then
    SHIM_DIR="/tmp/cleanthymac-clt-shim"
    rm -rf "${SHIM_DIR}"
    mkdir -p "${SHIM_DIR}/toolchain/usr/lib" "${SHIM_DIR}/toolchain/usr/include/swift"
    ln -s "${CLT_SWIFT_LIB}" "${SHIM_DIR}/toolchain/usr/lib/swift"
    ln -s "${CLT_SWIFT_INC}/bridging" "${SHIM_DIR}/toolchain/usr/include/swift/bridging"
    ln -s "${CLT_SWIFT_INC}/bridging.modulemap" "${SHIM_DIR}/toolchain/usr/include/swift/bridging.modulemap"

    mkdir -p "${SHIM_DIR}/pm/ManifestAPI/PackageDescription.swiftmodule"
    for item in llbuild PluginAPI SwiftBuild.framework XCBuild.framework; do
        [[ -e "${CLT_SWIFT_LIB}/pm/${item}" ]] && ln -s "${CLT_SWIFT_LIB}/pm/${item}" "${SHIM_DIR}/pm/${item}"
    done
    ln -s "${CLT_SWIFT_LIB}/pm/ManifestAPI/libPackageDescription.dylib" "${SHIM_DIR}/pm/ManifestAPI/libPackageDescription.dylib"
    ln -s "${CLT_SWIFT_LIB}/pm/ManifestAPI/CompilerPluginSupport.swiftmodule" "${SHIM_DIR}/pm/ManifestAPI/CompilerPluginSupport.swiftmodule"
    for f in arm64-apple-macos.swiftinterface arm64-apple-macos.swiftdoc x86_64-apple-macos.swiftinterface x86_64-apple-macos.swiftdoc; do
        ln -s "${CLT_SWIFT_LIB}/pm/ManifestAPI/PackageDescription.swiftmodule/${f}" "${SHIM_DIR}/pm/ManifestAPI/PackageDescription.swiftmodule/${f}"
    done

    export SWIFTPM_CUSTOM_LIBS_DIR="${SHIM_DIR}/pm"
    export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-cache}"
    SWIFT_BUILD_ARGS+=(--disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-security -Xswiftc -resource-dir -Xswiftc "${SHIM_DIR}/toolchain/usr/lib/swift")
    SWIFT_SCRIPT_ARGS+=(-resource-dir "${SHIM_DIR}/toolchain/usr/lib/swift")
fi

echo "Building ${APP_NAME} (release)..."
cd "${ROOT_DIR}"
swift build "${SWIFT_BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_DIR}" "${ICONSET_DIR}" "${BASE_PNG}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${ICONSET_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
strip -x "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

echo "Generating app icon..."
swift ${SWIFT_SCRIPT_ARGS[@]+"${SWIFT_SCRIPT_ARGS[@]}"} "${ROOT_DIR}/scripts/generate_icon.swift" "${BASE_PNG}"

sips -z 16 16     "${BASE_PNG}" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "${BASE_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "${BASE_PNG}" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "${BASE_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "${BASE_PNG}" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "${BASE_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "${BASE_PNG}" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "${BASE_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "${BASE_PNG}" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
cp "${BASE_PNG}" "${ICONSET_DIR}/icon_512x512@2x.png"

if ! iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns" 2>/dev/null; then
    python3 - "${ICONSET_DIR}" "${RESOURCES_DIR}/AppIcon.icns" <<'PY'
import os, struct, sys

iconset_dir, out_path = sys.argv[1], sys.argv[2]
mapping = [
    ("icp4", "icon_16x16.png"),
    ("ic11", "icon_16x16@2x.png"),
    ("icp5", "icon_32x32.png"),
    ("ic12", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic13", "icon_128x128@2x.png"),
    ("ic08", "icon_256x256.png"),
    ("ic14", "icon_256x256@2x.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for ostype, filename in mapping:
    with open(os.path.join(iconset_dir, filename), "rb") as f:
        data = f.read()
    chunks += ostype.encode("ascii") + struct.pack(">I", len(data) + 8) + data

with open(out_path, "wb") as f:
    f.write(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
PY
fi
rm -rf "${ICONSET_DIR}" "${BASE_PNG}"

echo "Code signing ${APP_DIR}..."
codesign --force --deep --sign - "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"

echo "Successfully packaged: ${APP_DIR}"
