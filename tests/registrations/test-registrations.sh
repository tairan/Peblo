#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ ${1:-} == --live ]]; then
    mkdir -p build
    work=$(mktemp -d "$PWD/build/registration-test.XXXXXX")
    cleanup_live() {
        local status=$? path
        for path in "$work"/{build/dd/Build/Products/Debug,Applications}/Peblo.app; do
            if [[ $status != 0 && -d $path ]]; then
                /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$path" >/dev/null 2>&1 || true
            fi
        done
        rm -rf "$work"
    }
    trap cleanup_live EXIT
    cat scripts/peblo-registrations.swift tests/registrations/LiveTests.swift > "$work/main.swift"
    (cd "$work" && xcrun swift -D PEBLO_REGISTRATION_TEST main.swift)
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Bash 3.2 can continue after a false [[ ... ]] even with errexit enabled.
fail_test() { echo "Registration test failed: $*" >&2; exit 1; }
project="$work/项目 with spaces"
mkdir -p "$project/scripts" "$project/macOS/Peblo.xcodeproj"
cp Makefile "$project/"
cat scripts/peblo-registrations.swift tests/registrations/PolicyTests.swift > "$work/main.swift"
xcrun swiftc -D PEBLO_REGISTRATION_TEST "$work/main.swift" -o "$work/fixture"
(cd "$work" && ./fixture test)
# Run only in this throwaway checkout. The real project has release archives in build/.
(
    cd "$project"
    mkdir -p build/dd/Build build/mas.abc123/Peblo.xcarchive dist-packages web-engine/dist
    echo keep > build/mas.abc123/Peblo.xcarchive/Info.plist
    echo keep > build/unknown
    echo keep > dist-packages/Peblo.pkg
    echo keep > dist-packages/SHA256SUMS.txt
    touch build/dd/Build/generated web-engine/dist/generated
    make REGISTRATIONS=../fixture clean-plan
    [[ -e build/dd/Build/generated && -e web-engine/dist/generated ]] || fail_test 'clean-plan removed outputs'
    make REGISTRATIONS=../fixture clean
    for protected in build/mas.abc123/Peblo.xcarchive/Info.plist build/unknown dist-packages/{Peblo.pkg,SHA256SUMS.txt}; do
        [[ -f $protected && $(cat "$protected") == keep ]] || { echo "Lost $protected" >&2; exit 1; }
    done
    [[ ! -e build/dd && ! -e web-engine/dist ]] || fail_test 'clean retained disposable outputs'
    make REGISTRATIONS=../fixture clean
)

# Regeneration and release signing metadata must stay independent of the Debug policy.
mkdir -p "$project/macOS/"{Config,Peblo,PebloQuickLook}
cp VERSION "$project/"
cp scripts/generate-xcodeproj.py "$project/scripts/"
cp macOS/Config/Base.xcconfig "$project/macOS/Config/"
for name in Peblo PebloQuickLook; do cp "macOS/$name/Info.plist" "$project/macOS/$name/"; done
python3 "$project/scripts/generate-xcodeproj.py"
python3 - "$project" <<'PY'
import json, plistlib, subprocess, sys
from pathlib import Path
generated = Path(sys.argv[1]) / 'macOS'
for target in ('Peblo', 'PebloQuickLook'):
    def info(root, name):
        return plistlib.loads((root / target / name).read_bytes())
    debug = info(generated, 'DevInfo.plist')
    assert debug == info(Path('macOS'), 'DevInfo.plist')
    release = info(generated, 'Info.plist')
    if target == 'Peblo':
        assert 'CFBundleDocumentTypes' not in debug and 'UTExportedTypeDeclarations' not in debug
        assert any(t['LSHandlerRank'] == 'Alternate' and 'net.daringfireball.markdown' in t['LSItemContentTypes']
                   for t in release['CFBundleDocumentTypes'])
    else:
        def types(plist):
            return plist['NSExtension']['NSExtensionAttributes']['QLSupportedContentTypes']
        assert 'net.daringfireball.markdown' in types(release)
        assert set(types(release)).isdisjoint(types(debug))
for root in (generated, Path('macOS')):
    project = root / 'Peblo.xcodeproj/project.pbxproj'
    objects = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', project]))['objects']
    settings = sorted((o['name'], o['buildSettings']['INFOPLIST_FILE']) for o in objects.values()
                      if 'INFOPLIST_FILE' in o.get('buildSettings', {}))
    assert settings == sorted((config, target + '/' + ('Info.plist' if config == 'Release' else '$(PEBLO_DEBUG_PLIST)'))
                              for config in ('Release', 'Debug') for target in ('Peblo', 'PebloQuickLook'))
print('Debug and Release metadata verified in checked-in and regenerated projects')
PY

# Fail Xcode and cleanup independently. No signing, uploads or real registration commands.
cp scripts/package-{common,dmg,mas}.sh "$project/scripts/"
cat >> "$project/scripts/package-common.sh" <<'STUB'
prepare_package() {
    mkdir -p "$output_dir" build
    output_dir="$PWD/$output_dir"
    xcode=(xcodebuild)
    adhoc=(stub)
}
xcodebuild() {
    [[ $1 == -derivedDataPath ]] || exit 91
    echo "$2" >> "$PWD/build-paths"
    return 31
}
xcrun() {
    [[ $1 == swift && $2 == scripts/peblo-registrations.swift && $3 == apply && $4 == --scope && $5 == temporary && $6 == --path ]] || exit 90
    echo "$7" >> "$PWD/calls"
    return "$FAIL_CLEANUP"
}
STUB
(
    cd "$project"
    unset GITHUB_ACTIONS RUNNER_ENVIRONMENT RUNNER_TEMP
    expect_build_failure() {
        local status=0
        "$@" 2>fixture.err || status=$?
        [[ $status == 31 ]] || fail_test "$1 lost Xcode exit status (got $status)"
    }
    for environment in local self-hosted; do
        if [[ $environment == self-hosted ]]; then
            export GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=self-hosted RUNNER_TEMP="$PWD/job temp"
            mkdir "$RUNNER_TEMP"
        fi
        : > calls
        for FAIL_CLEANUP in 0 19; do
            export FAIL_CLEANUP
            expect_build_failure scripts/package-dmg.sh --sign-mode adhoc
            workdir=$(tail -1 calls)
            [[ $workdir == "$PWD"/dist-packages/.dmg.?????? ]] || fail_test 'unexpected DMG cleanup path'
            if [[ $FAIL_CLEANUP == 0 ]]; then
                [[ ! -d $workdir ]] || fail_test 'DMG cleanup left work directory'
            else
                [[ -d $workdir ]] || fail_test 'deleted DMG work directory after cleanup failed'
            fi
            expect_build_failure scripts/package-mas.sh --dry-run
            [[ $(tail -1 calls) == "$PWD/build/mas-dd" ]] || fail_test 'unexpected MAS cleanup path'
        done
        [[ $(wc -l < calls) -eq 4 ]] || fail_test "$environment cleanup count"
    done
    echo 'Packaging failures preserved the Xcode exit status and bounded cleanup scope'

    export RUNNER_ENVIRONMENT=github-hosted
    : > calls
    : > build-paths
    expect_build_failure scripts/package-dmg.sh --sign-mode adhoc
    [[ $(tail -1 build-paths) == "$RUNNER_TEMP"/.dmg.??????/dd ]] || fail_test 'hosted DMG outside runner temp'
    expect_build_failure scripts/package-mas.sh --dry-run
    [[ $(tail -1 build-paths) == "$RUNNER_TEMP"/mas-dd.?????? ]] || fail_test 'hosted MAS outside runner temp'
    [[ ! -s calls ]] || fail_test 'unexpected registration changes on a disposable runner'
    unset RUNNER_TEMP
    status=0
    scripts/package-dmg.sh --sign-mode adhoc 2>fixture.err || status=$?
    [[ $status == 1 && $(wc -l < build-paths) -eq 2 ]] || fail_test 'missing RUNNER_TEMP must stop packaging'
    echo 'Only GitHub-hosted jobs delegated temporary builds to the runner'
)
