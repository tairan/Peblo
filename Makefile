.DEFAULT_GOAL := help
.PHONY: help bootstrap verify-app-icon verify-release-notes web build build-dev test test-web test-native test-ui audit package-dmg package-dmg-dev package-mas-dry-run package-mas clean

XCODE = xcodebuild -project macOS/Peblo.xcodeproj -scheme Peblo -configuration Debug -derivedDataPath build/dd -destination 'platform=macOS'
ADHOC = CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM=
SIGN_MODE ?= adhoc

help:
	@printf '%s\n' 'bootstrap            Install web dependencies and Playwright WebKit' 'verify-app-icon      Verify the checked-in source and generated icon assets' 'verify-release-notes Check required GitHub Release note details' 'build / build-dev    Build the Debug app with ad-hoc / Apple Development signing' 'test                 Run web, native and UI tests (unlocked desktop)' 'test-web             Type-check, run Vitest and Playwright WebKit' 'test-native          Run SwiftPM and hosted XCTest' 'test-ui              Run XCUITest on the current desktop' 'audit                Verify licenses and notices' 'package-dmg          Build and verify a Universal DMG and ZIP' 'package-dmg-dev      Package with Apple Development signing' 'package-mas-dry-run  Archive and verify with ad-hoc signing' 'package-mas          Archive and export a signed Mac App Store installer' 'clean                Remove generated build and packaging output'

bootstrap:
	pnpm --dir web-engine install --frozen-lockfile
	pnpm --dir web-engine exec playwright install webkit
	node scripts/generate-large-fixture.mjs

verify-app-icon:
	python3 -B scripts/generate-app-icon.py --check

verify-release-notes:
	python3 -B scripts/verify-release-notes.py

web:
	scripts/build-web.sh

build: verify-app-icon web
	$(XCODE) $(ADHOC) build

build-dev: verify-app-icon web
	@team=$$(scripts/development-team.sh) && $(XCODE) -xcconfig macOS/Config/Development.xcconfig -allowProvisioningUpdates DEVELOPMENT_TEAM="$$team" build

test: test-web test-native test-ui

test-web: web
	pnpm --dir web-engine run typecheck
	pnpm --dir web-engine test
	pnpm --dir web-engine run test:e2e

test-native: web
	cd macOS/PebloCore && swift test
	$(XCODE) $(ADHOC) -parallel-testing-enabled NO test -only-testing:PebloTests

test-ui: web
	$(XCODE) $(ADHOC) -parallel-testing-enabled NO test -only-testing:PebloUITests

audit:
	node scripts/audit-licenses.mjs

package-dmg: verify-app-icon
	scripts/package-dmg.sh --sign-mode "$(SIGN_MODE)"

package-dmg-dev: verify-app-icon
	scripts/package-dmg.sh --sign-mode development

package-mas-dry-run: verify-app-icon
	scripts/package-mas.sh --dry-run

package-mas: verify-app-icon
	scripts/package-mas.sh

clean:
	rm -rf build dist-packages web-engine/dist web-engine/test-results web-engine/playwright-report macOS/PebloCore/.build macOS/Peblo/Resources/WebApp macOS/PebloQuickLook/Resources/QuickLook
