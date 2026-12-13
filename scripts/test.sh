#!/usr/bin/env bash
# Runs the Swift Testing suite, working around a known Apple Command Line Tools
# packaging issue where duplicate module.modulemap files break SwiftPM manifests.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SWIFT_TEST_ARGS=()

CLT_SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"
CLT_SWIFT_LIB="/Library/Developer/CommandLineTools/usr/lib/swift"
if [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" \
    && -f "${CLT_SWIFT_INC}/module.modulemap" \
    && -f "${CLT_SWIFT_INC}/bridging.modulemap" ]]; then
    SHIM_DIR="${TMPDIR:-/tmp}/cleanthymac-clt-shim"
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
    for file in arm64-apple-macos.swiftinterface arm64-apple-macos.swiftdoc x86_64-apple-macos.swiftinterface x86_64-apple-macos.swiftdoc; do
        ln -s "${CLT_SWIFT_LIB}/pm/ManifestAPI/PackageDescription.swiftmodule/${file}" "${SHIM_DIR}/pm/ManifestAPI/PackageDescription.swiftmodule/${file}"
    done

    export SWIFTPM_CUSTOM_LIBS_DIR="${SHIM_DIR}/pm"
    export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-cache}"
    SWIFT_TEST_ARGS+=(
        --disable-sandbox
        --cache-path /tmp/swiftpm-cache
        --config-path /tmp/swiftpm-config
        --security-path /tmp/swiftpm-security
        -Xswiftc -resource-dir
        -Xswiftc "${SHIM_DIR}/toolchain/usr/lib/swift"
    )
fi

cd "${ROOT_DIR}"
swift test ${SWIFT_TEST_ARGS[@]+"${SWIFT_TEST_ARGS[@]}"} "$@"
