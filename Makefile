.DEFAULT_GOAL := help
.PHONY: help bootstrap verify-app-icon verify-release-notes web build build-dev test test-web test-native test-ui audit package-dmg package-dmg-dev package-mas-dry-run package-mas clean build-integration
.PHONY: clean-plan registrations registrations-plan registrations-check registrations-clean registrations-clean-orphans test-registrations test-registrations-live

REGISTRATIONS = xcrun swift scripts/peblo-registrations.swift

XCODE = xcodebuild -project macOS/Peblo.xcodeproj -scheme Peblo -configuration Debug -derivedDataPath build/dd -destination 'platform=macOS'
ADHOC = CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM=
SIGN_MODE ?= adhoc

help:
	@printf '%s\n' 'bootstrap            Install web dependencies and Playwright WebKit' 'verify-app-icon      Verify the checked-in source and generated icon assets' 'verify-release-notes Check required GitHub Release note details' 'build / build-dev    Build the Debug app with ad-hoc / Apple Development signing' 'test                 Run web, native and UI tests (unlocked desktop)' 'test-web             Type-check, run Vitest and Playwright WebKit' 'test-native          Run SwiftPM and hosted XCTest' 'test-ui              Run XCUITest on the current desktop' 'audit                Verify licenses and notices' 'package-dmg          Build and verify a Universal DMG and ZIP' 'package-dmg-dev      Package with Apple Development signing' 'package-mas-dry-run  Archive and verify with ad-hoc signing' 'package-mas          Archive and export a signed Mac App Store installer' 'build-integration    Build Peblo Dev with Markdown and Quick Look integration' \
		'registrations        Show application, Markdown and Quick Look registrations' \
		'registrations-plan   Preview current and orphaned Debug registrations' \
		'registrations-check  Check current and orphaned Debug registrations' \
		'registrations-clean  Unregister current builds without deleting files' \
		'registrations-clean-orphans  Unregister verified abandoned Debug apps' \
		'test-registrations   Test registration policy and clean in disposable fixtures' \
		'test-registrations-live  Exercise macOS with two disposable test bundles' \
		'clean-plan           Preview project cleanup including output paths' \
		'clean                Unregister project builds and remove disposable outputs, keeping archives and packages'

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

build-integration: verify-app-icon web
	$(XCODE) $(ADHOC) PEBLO_DEBUG_PLIST=Info.plist build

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

registrations:
	@$(REGISTRATIONS) status

registrations-plan:
	@$(REGISTRATIONS) plan --scope project
	@$(REGISTRATIONS) plan --scope orphan-debug

registrations-check:
	@$(REGISTRATIONS) check --scope project
	@$(REGISTRATIONS) check --scope orphan-debug

registrations-clean:
	@$(REGISTRATIONS) apply --scope project

registrations-clean-orphans:
	@$(REGISTRATIONS) apply --scope orphan-debug

test-registrations:
	@tests/registrations/test-registrations.sh

test-registrations-live:
	@tests/registrations/test-registrations.sh --live

clean-plan:
	@$(REGISTRATIONS) clean-plan

clean:
	@$(REGISTRATIONS) clean
