# Day-to-day commands. `make` lists them; recipes run in /bin/sh, whatever your shell is.
# Override variables per call, e.g. `make run SIM="iPhone 18 Pro Max"` or `make test FILTER=AppGroup`.

SIM ?= iPhone 18 Pro
FILTER ?=
# Extra launch arguments for `make run` and `make device`.
ARGS ?=
# UDID of the first physical device CoreDevice knows about (USB or Wi-Fi); `xcrun devicectl list devices` lists them.
DEVICE ?= $(shell xcrun devicectl list devices --filter "Reality = 'physical'" --hide-default-columns --columns Identifier --hide-headers 2>/dev/null | awk 'NR == 1 {print $$1}')
XCODEBUILD_BASE = xcodebuild -project Capere.xcodeproj -scheme Capere -derivedDataPath build
XCODEBUILD = $(XCODEBUILD_BASE) -destination 'platform=iOS Simulator,name=$(SIM)'
APP = build/Build/Products/Debug-iphonesimulator/Capere.app
# Build configuration for `make device`: Release to try what App Review gets.
CONFIG ?= Debug
DEVICE_APP = build/Build/Products/$(CONFIG)-iphoneos/Capere.app
BUNDLE_ID = /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier'
SOURCES = Capere CapereAction CapereShare Packages/CapereKit

.DEFAULT_GOAL := help
.PHONY: help generate test build test-sim run device archive upload hooks format lint check lsp clean

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-12s %s\n", $$1, $$2}'

generate: ## Regenerate Capere.xcodeproj from project.yml
	xcodegen --quiet

test: ## CapereKit tests on macOS, no simulator (FILTER=<suite or test>)
	swift test --package-path Packages/CapereKit $(if $(FILTER),--filter $(FILTER))

build: generate ## Build the app and its extension for the simulator (SIM=<device name>)
	$(XCODEBUILD) build

test-sim: generate ## CapereKit tests on the iOS simulator (the Capere scheme's test action)
	$(XCODEBUILD) test

run: build ## Build, then install and launch on the simulator
	xcrun simctl bootstatus '$(SIM)' -b
# DeviceHub (Simulator.app before Xcode 27) shows the window; it is optional, a headless simulator runs the app too.
	-open -a DeviceHub
	xcrun simctl install '$(SIM)' $(APP)
	xcrun simctl launch '$(SIM)' "$$($(BUNDLE_ID) $(APP)/Info.plist)" $(ARGS)

device: generate ## Build, install and launch on a connected iPhone (DEVICE=<UDID>, CONFIG=Release)
	@test -n "$(DEVICE)" || { echo 'No physical device found: connect and unlock the iPhone, or pass DEVICE=<UDID>.'; exit 1; }
# With the Xcode account, xcodebuild registers the device, the App IDs and the App Group on first use.
	$(XCODEBUILD_BASE) -configuration $(CONFIG) -destination 'platform=iOS,id=$(DEVICE)' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
	xcrun devicectl device install app --device '$(DEVICE)' $(DEVICE_APP)
	xcrun devicectl device process launch --device '$(DEVICE)' "$$($(BUNDLE_ID) $(DEVICE_APP)/Info.plist)" $(ARGS)

ARCHIVE = build/Capere.xcarchive

archive: generate ## Release archive for the App Store (signs with the Xcode account's team)
	$(XCODEBUILD_BASE) -configuration Release -destination 'generic/platform=iOS' -archivePath $(ARCHIVE) -allowProvisioningUpdates archive

upload: archive ## Archive, then upload to App Store Connect for TestFlight (the app must exist there first)
# Xcode packs the .ipa with /usr/bin/rsync, which starts its peer from PATH; Homebrew's rsync 3.x rejects Apple's
# --extended-attributes and the export fails with "Copy failed". A system-only PATH keeps both ends Apple's.
	env PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportOptionsPlist Config/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates

hooks: ## Use the repo's git hooks (.githooks: lint + test before every push)
	git config core.hooksPath .githooks

format: ## Format Swift sources in place
	swift format --in-place --recursive $(SOURCES)

lint: ## Lint Swift sources; fails on any warning
	swift format lint --strict --recursive $(SOURCES)

check: lint test test-sim ## Everything a step must pass before a commit

lsp: build ## Point SourceKit-LSP at the app build (then: Swift: Restart LSP Server)
	xcode-build-server config -project Capere.xcodeproj -scheme Capere --build_root '$(CURDIR)/build'
	mv buildServer.json Capere/

clean: ## Delete build products (build/ and the package's .build/)
	rm -rf build Packages/CapereKit/.build
