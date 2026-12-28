SHELL := /bin/sh
APP := dist/RAZ.app
BIN := $(APP)/Contents/MacOS/RAZ
BLOOD := Tools/blood
VERSION := 0.0.25
export TMPDIR := $(CURDIR)/.build/tmp
export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/clang-cache

.PHONY: build setup check test preview inspect run verify

build: .build/RAZ.icns
	$(BLOOD) build -o "$(CURDIR)/.build/RAZ"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp .build/RAZ "$(BIN)"
	cp .build/RAZ.icns "$(APP)/Contents/Resources/"
	cp Resources/Info.plist "$(APP)/Contents/"
	plutil -lint "$(APP)/Contents/Info.plist"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict --verbose "$(APP)"

setup:
	mkdir -p .build/tmp
	curl -fsSL https://blood-lang.org/install.sh -o .build/install.sh
	sh .build/install.sh --root "$(CURDIR)/.build/blood" --version $(VERSION)
	$(BLOOD) --version

.build/RAZ.icns: Tools/icon.m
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

preview: build
	mkdir -p .build/previews
	cd .build/previews && "../../$(BIN)" --preview

inspect: build
	"$(BIN)" --inspect

verify: check test preview inspect

run: build
	open "$(APP)"
