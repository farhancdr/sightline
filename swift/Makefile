# The SwiftUI version. Icons, the DMG layout and Mermaid are shared with the main app (../Resources, ../scripts).
APP_NAME := Sightline
APP      := build/$(APP_NAME).app
# The other build system needs the separately downloaded Metal toolchain for SwiftTerm; this one does not.
SWIFT_FLAGS := --build-system native
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
RELEASE  := .build/arm64-apple-macosx/release
ARM_BIN  := .build/arm64-apple-macosx/release
X86_BIN  := .build/x86_64-apple-macosx/release
VERSION  := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
DMG      := build/$(APP_NAME)-$(VERSION).dmg
# The DMG is staged and laid out under a neutral temp path: Finder's window layout (.DS_Store)
# stores a bookmark to the image it was made in, which would otherwise embed this checkout's path.
DMG_TMP  := /tmp/sightline-dmg
DMG_DIR  := $(DMG_TMP)/stage
DMG_RW   := $(DMG_TMP)/layout.dmg
# Release builds don't embed this machine's absolute source paths (#file literals, debug info).
RELEASE_FLAGS := -Xswiftc -file-prefix-map -Xswiftc $(CURDIR)=. -Xswiftc -debug-prefix-map -Xswiftc $(CURDIR)=. -Xcc -ffile-prefix-map=$(CURDIR)=.
# Files copied into Sightline.app/Contents/Resources (icon + welcome illustration).
APP_RES  := ../Resources/AppIcon.icns Resources/welcome-light.svg Resources/welcome-dark.svg ../Resources/Vendor/mermaid.min.js

.PHONY: run build test app universal dmg install open bench bench-load clean

run:            ## Build + launch the debug binary (fast iteration)
	swift run $(SWIFT_FLAGS) $(APP_NAME)

build:
	swift build $(SWIFT_FLAGS)

test:
	swift test $(SWIFT_FLAGS)

app:            ## Release build (this Mac's arch) wrapped in a signed .app at build/Sightline.app
	swift build $(SWIFT_FLAGS) -c release $(RELEASE_FLAGS)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(RELEASE)/$(APP_NAME) $(APP)/Contents/MacOS/
	strip -S -x $(APP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP)/Contents/
	cp -R $(RELEASE)/SwiftTerm_SwiftTerm.bundle $(APP)/Contents/Resources/ 2>/dev/null || true
	cp $(APP_RES) $(APP)/Contents/Resources/
	codesign --force --deep --sign - $(APP)
	@echo "Built $(APP)"

# The combined `--arch arm64 --arch x86_64` build fails under SwiftPM's xcbuild path,
# so each arch is built separately and merged with lipo.
universal:      ## Universal (Apple Silicon + Intel) .app at build/Sightline.app
	swift build $(SWIFT_FLAGS) -c release --arch arm64 $(RELEASE_FLAGS)
	swift build $(SWIFT_FLAGS) -c release --arch x86_64 $(RELEASE_FLAGS)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	lipo -create -output $(APP)/Contents/MacOS/$(APP_NAME) $(ARM_BIN)/$(APP_NAME) $(X86_BIN)/$(APP_NAME)
	strip -S -x $(APP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP)/Contents/
	cp -R $(ARM_BIN)/SwiftTerm_SwiftTerm.bundle $(APP)/Contents/Resources/
	cp $(APP_RES) $(APP)/Contents/Resources/
	codesign --force --deep --sign - $(APP)
	@lipo -info $(APP)/Contents/MacOS/$(APP_NAME)

dmg: universal  ## Shareable disk image: build/Sightline-<version>.dmg (ad-hoc signed, not notarized)
	rm -rf $(DMG_TMP) $(DMG)
	mkdir -p $(DMG_DIR)/.background
	cp -R $(APP) $(DMG_DIR)/
	ln -s /Applications $(DMG_DIR)/Applications
	cp ../Resources/dmg-background.tiff $(DMG_DIR)/.background/background.tiff
	hdiutil create -volname "$(APP_NAME)" -srcfolder $(DMG_DIR) -fs HFS+ -format UDRW -ov $(DMG_RW)
	../scripts/layout-dmg.sh $(DMG_RW) "$(APP_NAME)" $(APP_NAME) ../Resources/VolumeIcon.icns
	hdiutil convert $(DMG_RW) -format UDZO -imagekey zlib-level=9 -ov -o $(DMG)
	rm -rf $(DMG_TMP)
	@echo "Built $(DMG)"

install: app    ## Copy the .app into /Applications
	rm -rf "/Applications/$(APP_NAME) SwiftUI.app"
	cp -R $(APP) "/Applications/$(APP_NAME) SwiftUI.app"
	@echo "Installed /Applications/$(APP_NAME) SwiftUI.app"

open: app
	open $(APP)

bench:          ## This version against the Blood one, on the same inputs (see BENCHMARK.md)
	bench/run.sh

bench-load: app ## Both whole apps on a big project and a Mermaid document (after `make app` in the main folder)
	bench/load.sh

clean:
	rm -rf .build build
