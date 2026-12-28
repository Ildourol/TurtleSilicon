APP_NAME := WoWSilicon
BINARY_NAME := WoWSilicon
BUILD_DIR := $(CURDIR)/.build
PLIST_BUDDY := /usr/libexec/PlistBuddy
XCRUN := /usr/bin/xcrun

# Deferred (= / ?=) so `make -n` and non-macOS inspections do not invoke
# PlistBuddy or xcrun unnecessarily when unused.
VERSION ?= $(if $(wildcard $(PLIST_BUDDY)),$(shell "$(PLIST_BUDDY)" -c 'Print :CFBundleShortVersionString' Packaging/Info.plist),)
BUILD_NUMBER ?= $(if $(wildcard $(PLIST_BUDDY)),$(shell "$(PLIST_BUDDY)" -c 'Print :CFBundleVersion' Packaging/Info.plist),)
DEBUG_BIN := $(BUILD_DIR)/arm64-apple-macosx/debug/$(BINARY_NAME)
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app

# Fork release automation and Sparkle appcast publishing are intentionally
# disabled on Ildourol/TurtleSilicon (TS-02 / ADR-005). Variables and targets
# below preserve the inherited Makefile contract without enabling publishing.
SPARKLE_ACCOUNT ?= com.wowsilicon.updates
SPARKLE_GENERATE_APPCAST := $(BUILD_DIR)/artifacts/sparkle/Sparkle/bin/generate_appcast
DOWNLOAD_URL_PREFIX ?= https://github.com/WoWSilicon/WoWSilicon/releases/download/v$(VERSION)/
CODESIGN_IDENTITY ?= -
ARCHIVE_DIR := $(BUILD_DIR)/release-archives
DMG_STAGING_DIR := $(BUILD_DIR)/dmg-staging
DMG_PATH = $(ARCHIVE_DIR)/$(APP_NAME)-$(VERSION).dmg
APPCAST_DIR := $(BUILD_DIR)/appcast
APPCAST_PATH := $(APPCAST_DIR)/appcast.xml
ICON_SRC := Sources/WoWSiliconSwift/Resources/Icons/turtlesilicon_icon.png
ICONSET := $(BUILD_DIR)/turtle.iconset
APP_ICON := $(BUILD_DIR)/turtle.icns
ICON_SCRIPT := $(BUILD_DIR)/make_icns.py

SWIFT_ENV := SWIFT_MODULECACHE_PATH="$(BUILD_DIR)/swift-module-cache" CLANG_MODULE_CACHE_PATH="$(BUILD_DIR)/clang-module-cache"
MACOS_SDK_PATH = $(if $(wildcard $(XCRUN)),$(shell "$(XCRUN)" --sdk macosx --show-sdk-path),)
MACOS_SDK_VERSION = $(if $(wildcard $(XCRUN)),$(shell "$(XCRUN)" --sdk macosx --show-sdk-version),)
# Shared flags keep `build`, `debug`, `bundle`, and `bin-path-release` aligned
# on target arch (arm64), deployment target (14.0 for base/r17), and build dir.
SWIFT_COMMON_FLAGS = --arch arm64 --disable-sandbox --build-path "$(BUILD_DIR)" --cache-path "$(BUILD_DIR)/spm-cache" --manifest-cache none
SWIFT_PLATFORM_FLAGS = --sdk "$(MACOS_SDK_PATH)" -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$(MACOS_SDK_VERSION)"
SWIFT_BUILD = $(SWIFT_ENV) swift build $(SWIFT_COMMON_FLAGS) $(SWIFT_PLATFORM_FLAGS)

WINE_RUNTIME_DIR ?= $(CURDIR)/.wine-runtime
RUNTIME_CHANNEL ?= lightweight
VERIFY_BUNDLE_SCRIPT ?= scripts/ci/verify-bundle-dlls.py
VERIFY_PYTHON ?= python3
AUDIO_HELPER_SRC := tools/wine-audio-helper/wowsilicon-audio.c
AUDIO_HELPER_DIR := $(BUILD_DIR)/audio-helper
AUDIO_HELPER := $(AUDIO_HELPER_DIR)/wowsilicon-audio.exe
AUDIO_HELPER_CC ?= i686-w64-mingw32-gcc
AUDIO_HELPER_CFLAGS ?= -std=c11 -Os -s -municode

.PHONY: all build debug test xcode run build-info bin-path-release verify_bundle bundle dmg appcast clean app_icon audio_helper validate_wine_runtime package_wine_runtime update-mtld3d update-x87sidecar

all: bundle

build:
	@echo "Building release binary..."
	$(SWIFT_BUILD) -c release

debug:
	@echo "Building debug binary..."
	$(SWIFT_BUILD) -c debug

# Unit tests run in SwiftPM's debug configuration under BUILD_DIR, kept separate
# from release artifacts built by `make build` (`-c release`). Do not disable
# or skip tests in this target.
test:
	@echo "Running Swift unit tests (debug configuration)..."
	$(SWIFT_ENV) swift test --build-path "$(BUILD_DIR)" --cache-path "$(BUILD_DIR)/spm-cache" --manifest-cache none

bin-path-release:
	@$(SWIFT_BUILD) -c release --show-bin-path

build-info:
	@echo "APP_NAME=$(APP_NAME)"
	@echo "BINARY_NAME=$(BINARY_NAME)"
	@echo "BUILD_DIR=$(BUILD_DIR)"
	@echo "SWIFT_ARCH=arm64"
	@echo "MACOS_DEPLOYMENT_TARGET=14.0"
	@echo "RUNTIME_CHANNEL=$(RUNTIME_CHANNEL)"
	@echo "CODESIGN_IDENTITY=$(CODESIGN_IDENTITY)"
	@echo "AUDIO_HELPER_CC=$(AUDIO_HELPER_CC)"
	@echo "AUDIO_HELPER_CFLAGS=$(AUDIO_HELPER_CFLAGS)"
	@if [ -x "$(PLIST_BUDDY)" ]; then \
		echo "VERSION=$(VERSION)"; \
		echo "BUILD_NUMBER=$(BUILD_NUMBER)"; \
	else \
		echo "VERSION=unavailable (PlistBuddy not present)"; \
		echo "BUILD_NUMBER=unavailable (PlistBuddy not present)"; \
	fi
	@if [ -x "$(XCRUN)" ]; then \
		echo "MACOS_SDK_PATH=$(MACOS_SDK_PATH)"; \
		echo "MACOS_SDK_VERSION=$(MACOS_SDK_VERSION)"; \
	else \
		echo "MACOS_SDK_PATH=unavailable (xcrun not present)"; \
		echo "MACOS_SDK_VERSION=unavailable (xcrun not present)"; \
	fi

xcode:
	@echo "Opening Xcode project..."
	tuist generate

run: bundle
	@echo "Launching $(APP_NAME).app..."
	open "$(APP_BUNDLE)"

validate_wine_runtime:
	@test -d "$(WINE_RUNTIME_DIR)" || (echo "Wine runtime not found at $(WINE_RUNTIME_DIR)" >&2; exit 1)
	@tools/wine-runtime/validate.sh --runtime "$(WINE_RUNTIME_DIR)"

package_wine_runtime:
	@tools/wine-runtime/package.sh --runtime "$(WINE_RUNTIME_DIR)"

update-mtld3d:
	@tools/wine-runtime/update-mtld3d.sh $(if $(TAG),--tag $(TAG),)

update-x87sidecar:
	@tools/wine-runtime/update-x87sidecar.sh $(if $(TAG),--tag $(TAG),)

audio_helper: $(AUDIO_HELPER)

$(AUDIO_HELPER): $(AUDIO_HELPER_SRC)
	@echo "Building Wine audio helper..."
	@mkdir -p "$(AUDIO_HELPER_DIR)"
	@$(AUDIO_HELPER_CC) $(AUDIO_HELPER_CFLAGS) "$<" -o "$@" -lole32 -luuid -ldsound -ldxguid -lwinmm

# Optional Preview-channel bundle verification hook. Leaves base r17
# `make bundle` and `make dmg` behavior unchanged.
PREVIEW_LOCK ?= Packaging/WineRuntime/preview-runtime-lock.json
RESOURCE_BUNDLE_NAME := WoWSilicon-swift_WoWSiliconSwift.bundle
verify_bundle:
	@if [ "$(RUNTIME_CHANNEL)" = "preview-3.3.0-fex" ]; then \
		test -f "$(VERIFY_BUNDLE_SCRIPT)" || { echo "Missing $(VERIFY_BUNDLE_SCRIPT)" >&2; exit 1; }; \
		bundle_path="$${BUNDLE_PATH:-$(APP_BUNDLE)/Contents/Resources/$(RESOURCE_BUNDLE_NAME)}"; \
		$(VERIFY_PYTHON) "$(VERIFY_BUNDLE_SCRIPT)" --mode "$${VERIFY_MODE:-post-sign}" --channel "$(RUNTIME_CHANNEL)" --lock "$(PREVIEW_LOCK)" --bundle "$$bundle_path" $(VERIFY_BUNDLE_ARGS); \
	else \
		echo "Skipping Preview DLL verification for RUNTIME_CHANNEL=$(RUNTIME_CHANNEL) (base r17 uses validate_wine_runtime)."; \
	fi

bundle: build validate_wine_runtime audio_helper
	@$(MAKE) app_icon
	@echo "Staging $(APP_NAME).app..."

	@rm -rf "$(APP_BUNDLE)"
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(APP_BUNDLE)/Contents/Frameworks"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	@cp Packaging/Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" "$(APP_BUNDLE)/Contents/Info.plist"
	@/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" "$(APP_BUNDLE)/Contents/Info.plist"
	@release_dir="$$( $(SWIFT_BUILD) -c release --show-bin-path )"; \
		release_bin="$$release_dir/$(BINARY_NAME)"; \
		sparkle_framework="$$release_dir/Sparkle.framework"; \
		resource_bundle="$$release_dir/WoWSilicon-swift_WoWSiliconSwift.bundle"; \
		test -x "$$release_bin" || { echo "Release binary not found at $$release_bin" >&2; exit 1; }; \
		test -d "$$sparkle_framework" || { echo "Sparkle framework not found at $$sparkle_framework" >&2; exit 1; }; \
		cp "$$release_bin" "$(APP_BUNDLE)/Contents/MacOS/$(BINARY_NAME)"; \
		chmod +x "$(APP_BUNDLE)/Contents/MacOS/$(BINARY_NAME)"; \
		cp -R "$$sparkle_framework" "$(APP_BUNDLE)/Contents/Frameworks/"; \
		if [ -d "$$resource_bundle" ]; then \
		cp -R "$$resource_bundle" "$(APP_BUNDLE)/Contents/Resources/"; \
	else \
		echo "warning: resource bundle not found at $$resource_bundle"; \
		rsync -a Sources/WoWSiliconSwift/Resources/ "$(APP_BUNDLE)/Contents/Resources/"; \
	fi
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources/Wine"
	@cp -R "$(WINE_RUNTIME_DIR)/." "$(APP_BUNDLE)/Contents/Resources/Wine/"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources/Audio"
	@cp "$(AUDIO_HELPER)" "$(APP_BUNDLE)/Contents/Resources/Audio/"
	@find "$(APP_BUNDLE)/Contents/Resources/Wine" -name '.DS_Store' -delete
	@cp "$(APP_ICON)" "$(APP_BUNDLE)/Contents/Resources/turtle.icns"
	@xattr -cr "$(APP_BUNDLE)"
	@if [ -n "$(CODESIGN_IDENTITY)" ]; then \
		echo "Signing $(APP_BUNDLE) with identity $(CODESIGN_IDENTITY)..."; \
		codesign --force --deep --sign "$(CODESIGN_IDENTITY)" "$(APP_BUNDLE)"; \
	fi
	@echo "Bundle created at $(APP_BUNDLE)"

dmg: bundle
	@echo "Creating $(DMG_PATH)..."
	@rm -rf "$(DMG_STAGING_DIR)"
	@mkdir -p "$(DMG_STAGING_DIR)"
	@mkdir -p "$(ARCHIVE_DIR)"
	@cp -R "$(APP_BUNDLE)" "$(DMG_STAGING_DIR)/"
	@ln -s /Applications "$(DMG_STAGING_DIR)/Applications"
	@rm -f "$(DMG_PATH)"
	@hdiutil create -volname "$(APP_NAME)" -fs HFS+ -format UDZO -srcfolder "$(DMG_STAGING_DIR)" "$(DMG_PATH)" >/dev/null
	@echo "DMG created at $(DMG_PATH)"

# NOTE (ADR-005 / TS-02): Fork release automation and upstream Sparkle appcast
# publishing are disabled on Ildourol/TurtleSilicon. Do not run this target to
# publish to WoWSilicon/wowsilicon.github.io; kept only to preserve the
# inherited Makefile contract until fork-owned signing/keys/feed are approved.
appcast: dmg
	@echo "ERROR: appcast publishing is disabled on Ildourol/TurtleSilicon (TS-02 / ADR-005)." >&2; exit 1
	@echo "Generating Sparkle appcast..."
	@test -x "$(SPARKLE_GENERATE_APPCAST)" || (echo "Sparkle generate_appcast not found. Run swift build first." >&2; exit 1)
	@rm -rf "$(APPCAST_DIR)"
	@mkdir -p "$(APPCAST_DIR)"
	@cp "$(DMG_PATH)" "$(APPCAST_DIR)/"
	@if [ -n "$${RELEASE_NOTES_FILE:-}" ] && [ -f "$${RELEASE_NOTES_FILE}" ]; then \
		cp "$${RELEASE_NOTES_FILE}" "$(APPCAST_DIR)/$(APP_NAME)-$(VERSION).md"; \
	else \
		printf '# WoWSilicon %s\n\nSee the GitHub release for changes.\n' "$(VERSION)" > "$(APPCAST_DIR)/$(APP_NAME)-$(VERSION).md"; \
	fi
	@if [ -n "$${EXISTING_APPCAST:-}" ] && [ -f "$${EXISTING_APPCAST}" ]; then \
		cp "$${EXISTING_APPCAST}" "$(APPCAST_PATH)"; \
	fi
	@if [ -n "$${SPARKLE_PRIVATE_KEY:-}" ]; then \
		printf '%s' "$${SPARKLE_PRIVATE_KEY}" | "$(SPARKLE_GENERATE_APPCAST)" \
			--ed-key-file - \
			--embed-release-notes \
			--download-url-prefix "$(DOWNLOAD_URL_PREFIX)" \
			--link "https://wowsilicon.github.io/" \
			"$(APPCAST_DIR)"; \
	else \
		"$(SPARKLE_GENERATE_APPCAST)" \
			--account "$(SPARKLE_ACCOUNT)" \
			--embed-release-notes \
			--download-url-prefix "$(DOWNLOAD_URL_PREFIX)" \
			--link "https://wowsilicon.github.io/" \
			"$(APPCAST_DIR)"; \
	fi
	@echo "Appcast generated at $(APPCAST_PATH)"

clean:
	@echo "Cleaning build artifacts..."
	@swift package clean
	@rm -rf "$(BUILD_DIR)"

app_icon: $(APP_ICON)

$(APP_ICON): $(ICON_SRC)
	@echo "Generating app icon..."
	@rm -rf "$(ICONSET)"
	@mkdir -p "$(ICONSET)"
	@sips -z 16 16 "$<" --out "$(ICONSET)/icon_16x16.png" >/dev/null
	@sips -z 32 32 "$<" --out "$(ICONSET)/icon_16x16@2x.png" >/dev/null
	@sips -z 32 32 "$<" --out "$(ICONSET)/icon_32x32.png" >/dev/null
	@sips -z 64 64 "$<" --out "$(ICONSET)/icon_32x32@2x.png" >/dev/null
	@sips -z 64 64 "$<" --out "$(ICONSET)/icon_64x64.png" >/dev/null
	@sips -z 128 128 "$<" --out "$(ICONSET)/icon_64x64@2x.png" >/dev/null
	@sips -z 128 128 "$<" --out "$(ICONSET)/icon_128x128.png" >/dev/null
	@sips -z 256 256 "$<" --out "$(ICONSET)/icon_128x128@2x.png" >/dev/null
	@sips -z 256 256 "$<" --out "$(ICONSET)/icon_256x256.png" >/dev/null
	@sips -z 512 512 "$<" --out "$(ICONSET)/icon_256x256@2x.png" >/dev/null
	@sips -z 512 512 "$<" --out "$(ICONSET)/icon_512x512.png" >/dev/null
	@sips -z 1024 1024 "$<" --out "$(ICONSET)/icon_512x512@2x.png" >/dev/null
	@printf '{\n  "images" : [\n    { "idiom" : "mac", "size" : "16x16", "filename" : "icon_16x16.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "16x16", "filename" : "icon_16x16@2x.png", "scale" : "2x" },\n    { "idiom" : "mac", "size" : "32x32", "filename" : "icon_32x32.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "32x32", "filename" : "icon_32x32@2x.png", "scale" : "2x" },\n    { "idiom" : "mac", "size" : "64x64", "filename" : "icon_64x64.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "64x64", "filename" : "icon_64x64@2x.png", "scale" : "2x" },\n    { "idiom" : "mac", "size" : "128x128", "filename" : "icon_128x128.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "128x128@2x.png", "scale" : "2x" },\n    { "idiom" : "mac", "size" : "256x256", "filename" : "icon_256x256.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "256x256@2x.png", "scale" : "2x" },\n    { "idiom" : "mac", "size" : "512x512", "filename" : "icon_512x512.png", "scale" : "1x" },\n    { "idiom" : "mac", "size" : "512x512@2x.png", "scale" : "2x" }\n  ],\n  "info" : { "version" : 1, "author" : "xcode" }\n}\n' > "$(ICONSET)/Contents.json"
	@printf '%s\n' \
	'import struct' \
	'from pathlib import Path' \
	'' \
	'iconset = Path("$(ICONSET)")' \
	'entries = [' \
	'    ("icp4", "icon_16x16.png"),' \
	'    ("icp5", "icon_32x32.png"),' \
	'    ("icp6", "icon_64x64.png"),' \
	'    ("ic07", "icon_128x128.png"),' \
	'    ("ic11", "icon_32x32@2x.png"),' \
	'    ("ic12", "icon_64x64@2x.png"),' \
	'    ("ic08", "icon_256x256.png"),' \
	'    ("ic13", "icon_256x256@2x.png"),' \
	'    ("ic09", "icon_512x512.png"),' \
	'    ("ic10", "icon_512x512@2x.png"),' \
	'    ("ic14", "icon_512x512@2x.png"),' \
	']' \
	'' \
	'chunks = []' \
	'total = 8' \
	'for typ, name in entries:' \
	'    data = (iconset / name).read_bytes()' \
	'    chunk = typ.encode("ascii") + struct.pack(">I", len(data) + 8) + data' \
	'    chunks.append(chunk)' \
	'    total += len(chunk)' \
	'' \
	'Path("$(APP_ICON)").write_bytes(' \
	'    b"icns" + struct.pack(">I", total) + b"".join(chunks)' \
	')' \
	> "$(ICON_SCRIPT)"
	@python3 "$(ICON_SCRIPT)"
	@rm -f "$(ICON_SCRIPT)"
	@rm -rf "$(ICONSET)"
