SHELL := /bin/sh
APP := dist/RAZ.app
BIN := $(APP)/Contents/MacOS/RAZ
SIGN_IDENTITY ?= -
# Never replace a running app (or register another copy) for tests.
CHECK_BUNDLE := .build/verification/RAZ.bundle
CHECK_BIN := $(CHECK_BUNDLE)/Contents/MacOS/RAZ
BLOOD := Tools/blood
VERSION := 0.0.25
export TMPDIR := $(CURDIR)/.build/tmp
export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/clang-cache

.PHONY: build setup check test simulation preview animation inspect run verify

build: .build/RAZ.icns
	$(BLOOD) build -o "$(CURDIR)/.build/RAZ"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp .build/RAZ "$(BIN).new"
	mv -f "$(BIN).new" "$(BIN)"
	cp .build/RAZ.icns "$(APP)/Contents/Resources/"
	cp Resources/Info.plist "$(APP)/Contents/"
ifeq ($(APP),$(CHECK_BUNDLE))
	plutil -replace CFBundleIdentifier -string com.shravankb301.raz.verification "$(APP)/Contents/Info.plist"
endif
	plutil -lint "$(APP)/Contents/Info.plist"
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP)"
	codesign --verify --strict --verbose "$(APP)"

.PHONY: check-bundle
check-bundle:
	$(MAKE) build APP="$(CHECK_BUNDLE)" SIGN_IDENTITY=-

setup:
	mkdir -p .build/tmp
	curl -fsSL https://blood-lang.org/install.sh -o .build/install.sh
	sh .build/install.sh --root "$(CURDIR)/.build/blood" --version $(VERSION)
	$(BLOOD) --version

.build/RAZ.icns: Tools/icon.m Resources/RAZ.png
	mkdir -p .build/tmp .build/RAZ.iconset
	xcrun clang -fobjc-arc -framework AppKit Tools/icon.m -o .build/icon
	.build/icon
	iconutil -c icns .build/RAZ.iconset -o $@

check:
	$(BLOOD) check
	$(BLOOD) lint
	xcrun clang -Wall -Wextra -Werror -fobjc-arc -fsyntax-only app/mac/*.m

test:
	$(BLOOD) test --release
	xcrun clang -std=c11 -Wall -Wextra -Werror Tools/room-clock-test.c -o .build/room-clock-test
	.build/room-clock-test
	xcrun clang -std=c11 -Wall -Werror -Iapp/mac Driver/test.c -framework CoreFoundation -o .build/driver-test
	.build/driver-test
	xcrun clang -fobjc-arc -Iapp/mac Tools/meeting-input-test.m -framework Foundation -framework CoreAudio -o .build/meeting-input-test
	.build/meeting-input-test
	xcrun clang -fobjc-arc -Wall -Wextra -Werror -Iapp/mac Tools/type-test.m app/mac/type.m -framework AppKit -framework Carbon -o .build/type-test
	.build/type-test

preview: check-bundle
	mkdir -p .build/previews
	cd .build/previews && "../../$(CHECK_BIN)" --preview

simulation: check-bundle
	mkdir -p .build/simulation
	cd .build/simulation && "../../$(CHECK_BIN)" --preview --after-test
	cd .build/simulation && "../../$(CHECK_BIN)" --preview --voice-test
	cd .build/simulation && "../../$(CHECK_BIN)" --preview --relay-test
	cd .build/simulation && "../../$(CHECK_BIN)" --preview --integration-test

animation: check-bundle
	mkdir -p .build/previews
	xcrun clang -fobjc-arc -framework AppKit -framework ImageIO Tools/animation.m -o .build/animation
	cd .build/previews && "../../$(CHECK_BIN)" --preview --frames && ../animation && ../animation --aftercall && ../animation --relay

inspect: check-bundle
	"$(CHECK_BIN)" --inspect
	"$(CHECK_BIN)" --inspect-aftercall

verify: check test preview simulation inspect

# Reopen the installed build without signing it again. Rebuild explicitly
# after source edits, or on the first run when no app is present.
$(BIN):
	$(MAKE) build

run: $(BIN)
	open "$(APP)"

.PHONY: dmg
# Build from an empty bundle. A running dist/RAZ.app must remain untouched.
dmg: .build/RAZ.icns
	@set -eu; \
	version=$$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist); \
	file="dist/RAZ-$$version-arm64.dmg"; \
	stage=$$(mktemp -d "$(CURDIR)/.build/image.XXXXXX"); \
	trap 'rm -rf "$$stage"' EXIT; \
	mkdir -p dist "$$stage/payload"; \
	$(MAKE) build APP="$$stage/payload/RAZ.app"; \
	ln -s /Applications "$$stage/payload/Applications"; \
	hdiutil create -volname "RAZ $$version" -srcfolder "$$stage/payload" -fs HFS+ -format UDZO "$$stage/RAZ.dmg"; \
	hdiutil verify "$$stage/RAZ.dmg"; \
	mv "$$stage/RAZ.dmg" "$$file"; \
	shasum -a 256 "$$file"

.PHONY: candidate
candidate: dmg
	Driver/build
	@set -eu; \
	version=$$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist); \
	stage=$$(mktemp -d "$(CURDIR)/.build/candidate.XXXXXX"); \
	trap 'rm -rf "$$stage"' EXIT; \
	zip -q -X "$$stage/RAZ-$$version-Direct-SDK.zip" SDK/README.md SDK/raz_direct.py SDK/raz_webrtc.py; \
	mv "$$stage/RAZ-$$version-Direct-SDK.zip" dist/; \
	cd dist; \
	shasum -a 256 "RAZ-$$version-arm64.dmg" RAZ-Direct-Driver.pkg "RAZ-$$version-Direct-SDK.zip" > "RAZ-$$version-SHA256SUMS"; \
	shasum -a 256 -c "RAZ-$$version-SHA256SUMS"

# Explicit tests only. They briefly publish a real public input with test speech.
.PHONY: virtual-test virtual-call
.build/virtual-reader: Tools/virtual-reader.m Tools/bench-route.h app/mac/virtual_device.h app/mac/meeting_device.h app/mac/meeting_protocol.h
	mkdir -p .build
	xcrun clang -fobjc-arc -Wall -Wextra -Werror -framework AVFoundation -framework Foundation -framework CoreAudio -Iapp/mac $< -o $@

virtual-test: check-bundle .build/virtual-reader
	python3 -B experiments/aside/virtual/test.py

virtual-call: check-bundle .build/virtual-reader
	.build/rtc/bin/python -B experiments/aside/virtual/call.py

.PHONY: latency
latency: check-bundle .build/virtual-reader
	RAZ_LOW_LATENCY=0 .build/rtc/bin/python -B experiments/aside/virtual/latency.py --runs 3 --out .build/virtual/default.json
	RAZ_LOW_LATENCY=1 .build/rtc/bin/python -B experiments/aside/virtual/latency.py --runs 3 --out .build/virtual/low-latency.json

# Read-only inventory observer alongside the late-F5 synthetic call.
.PHONY: virtual-listeners
virtual-listeners: check-bundle .build/virtual-reader
	xcrun clang -Wall -Wextra -Werror -fobjc-arc -framework AppKit -framework CoreAudio Tools/listener-test.m app/mac/audio.m -o .build/listener-test
	@.build/listener-test & observer=$$!; \
	RAZ_LOW_LATENCY=0 RAZ_TEST_LATE=1 .build/rtc/bin/python -B experiments/aside/virtual/call.py && wait "$$observer"

# Synthetic, test-local Unix socket. Never opens a physical microphone.
.PHONY: direct-test
direct-test: check-bundle .build/virtual-reader
	.build/rtc/bin/python -B experiments/aside/virtual/direct_test.py
	RAZ_DIRECT=1 RAZ_LOW_LATENCY=0 RAZ_TEST_LATE=1 .build/rtc/bin/python -B experiments/aside/virtual/call.py
	.build/rtc/bin/python -B experiments/aside/virtual/sdk_call.py

# Requires an installed, idle RAZ Direct driver. Synthetic local peers only.
.PHONY: meeting-test
meeting-test: .build/virtual-reader
	Tools/bench-build
	RAZ_TEST_BIN=.build/compare-raz RAZ_BENCH_ROUTE=meeting RAZ_TEST_LATE=1 .build/rtc/bin/python -B experiments/aside/virtual/call.py
