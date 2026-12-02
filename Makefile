APP_NAME   := Finbar
BIN_NAME   := finbar
BUILD_DIR  := build
APP_DIR    := $(BUILD_DIR)/$(APP_NAME).app
APP_BIN    := $(APP_DIR)/Contents/MacOS/$(BIN_NAME)
VERSION    := $(shell sed -n 's/.*version = "\(.*\)".*/\1/p' Sources/FinbarCore/FinbarInfo.swift)
MIN_MACOS  := 13.0
SWIFT      ?= swift
INSTALL_DIR ?= $(HOME)/Applications

.PHONY: all app universal bundle run demo test install uninstall zip clean \
        default-pack install-packs hooks-install hooks-uninstall help

all: app

help:
	@echo "make              build $(APP_DIR) for this Mac's architecture"
	@echo "make universal    build a universal (arm64 + x86_64) app"
	@echo "make run          build and run in the foreground (Ctrl-C to quit)"
	@echo "make demo         build and cycle through every state (hardware test)"
	@echo "make test         run the XCTest suite (skipped without Xcode)"
	@echo "make install      copy the app to $(INSTALL_DIR)"
	@echo "make install-packs copy every pack in my-packs/ to your packs folder"
	@echo "make hooks-install / hooks-uninstall   manage Claude Code hooks"
	@echo "make default-pack regenerate the built-in pixel-art pack (python3)"
	@echo "make zip          build a universal app and zip it for release"

app:
	$(SWIFT) build -c release
	@$(MAKE) --no-print-directory bundle BIN_PATH="$$($(SWIFT) build -c release --show-bin-path)/$(BIN_NAME)"

universal:
	$(SWIFT) build -c release --triple arm64-apple-macosx$(MIN_MACOS) --scratch-path .build/arm64
	$(SWIFT) build -c release --triple x86_64-apple-macosx$(MIN_MACOS) --scratch-path .build/x86_64
	@mkdir -p $(BUILD_DIR)
	lipo -create -output $(BUILD_DIR)/$(BIN_NAME)-universal \
		"$$($(SWIFT) build -c release --triple arm64-apple-macosx$(MIN_MACOS) --scratch-path .build/arm64 --show-bin-path)/$(BIN_NAME)" \
		"$$($(SWIFT) build -c release --triple x86_64-apple-macosx$(MIN_MACOS) --scratch-path .build/x86_64 --show-bin-path)/$(BIN_NAME)"
	@$(MAKE) --no-print-directory bundle BIN_PATH=$(BUILD_DIR)/$(BIN_NAME)-universal
	@lipo -info $(APP_BIN)

bundle:
	@test -n "$(BIN_PATH)" || (echo "BIN_PATH not set" && exit 1)
	rm -rf $(APP_DIR)
	mkdir -p $(APP_DIR)/Contents/MacOS $(APP_DIR)/Contents/Resources
	cp "$(BIN_PATH)" $(APP_BIN)
	cp Resources/Info.plist $(APP_DIR)/Contents/Info.plist
	rsync -a --exclude 'README.md' --exclude '.*' Packs/ $(APP_DIR)/Contents/Resources/Packs/
	codesign --force --sign - --timestamp=none $(APP_DIR)
	@echo "Built $(APP_DIR)"

run: app
	$(APP_BIN) --verbose

demo: app
	$(APP_BIN) --demo

test:
	@if sh scripts/has-xctest.sh; then \
		$(SWIFT) test; \
	else \
		echo "XCTest not found (Command Line Tools only?). Skipping tests."; \
	fi

install: app
	@mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	cp -R $(APP_DIR) "$(INSTALL_DIR)/"
	@echo "Installed to $(INSTALL_DIR)/$(APP_NAME).app"
	@echo "CLI: $(INSTALL_DIR)/$(APP_NAME).app/Contents/MacOS/$(BIN_NAME)"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"

install-packs: app
	@found=0; for dir in my-packs/*/; do \
		[ -f "$$dir/pack.json" ] || continue; found=1; \
		$(APP_BIN) pack install "$$dir" --force || exit 1; \
	done; [ $$found = 1 ] || echo "No packs in my-packs/ (each pack is a folder with pack.json + GIFs)."

hooks-install: app
	$(APP_BIN) hooks install

hooks-uninstall: app
	$(APP_BIN) hooks uninstall

default-pack:
	python3 tools/gen-default-pack.py Packs/barbatana

zip: universal
	cd $(BUILD_DIR) && rm -f $(APP_NAME)-$(VERSION).zip && \
		ditto -c -k --keepParent $(APP_NAME).app $(APP_NAME)-$(VERSION).zip
	@echo "Created $(BUILD_DIR)/$(APP_NAME)-$(VERSION).zip"

clean:
	rm -rf .build $(BUILD_DIR)
