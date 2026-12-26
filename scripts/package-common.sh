# Sourced by the packaging entry points from the repository root.
version=$(<VERSION)
build_number=1
output_dir=dist-packages
skip_web=false

fail() { echo "$*" >&2; exit 1; }

prepare_package() {
    python3 -B scripts/generate-app-icon.py --check
    python3 scripts/release-version.py "$version" "$build_number"
    if [[ $skip_web == false ]]; then scripts/build-web.sh; fi
    node scripts/audit-licenses.mjs
    mkdir -p "$output_dir" build
    output_dir=$(cd "$output_dir" && pwd)
    xcode=(xcodebuild -project macOS/Peblo.xcodeproj -scheme Peblo -configuration Release
        -destination generic/platform=macOS 'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO
        "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build_number")
    adhoc=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
}

verify_package() {
    EXPECTED_VERSION="$version" EXPECTED_BUILD="$build_number" scripts/verify-mas-bundle.sh "$1"
}

# Xcode can make the first Release build the Markdown default on a fresh Mac.
# A GitHub-hosted job owns its VM and temp directory. Leave both for job teardown.
package_job_temp() {
    if [[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]; then
        [[ ${RUNNER_TEMP:-} == /* && -d $RUNNER_TEMP ]] || fail 'Expected an absolute RUNNER_TEMP directory'
        echo 'GitHub-hosted runner will discard temporary builds and registrations at job end.' >&2
        printf '%s\n' "$RUNNER_TEMP"
    fi
}

# Only the package work directory is eligible. Keep the build's exit status on failure.
unregister_package_products() {
    xcrun swift scripts/peblo-registrations.swift apply --scope temporary --path "$1"
}
