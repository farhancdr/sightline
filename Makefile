# Sightline. Needs the `blood` tool (https://github.com/anomalyco/blood).
# macOS make looks commands up in the PATH it was started with, so name the tool in full.
BLOOD   := $(or $(shell command -v blood),$(HOME)/.blood/bin/blood)
NAME    := Sightline Blood
APP     := build/$(NAME).app
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
BUILD   := 1
PLIST   := $(APP)/Contents/Info.plist
DMG     := build/Sightline-Blood-$(VERSION).dmg
# Laid out under a neutral path: Finder's window layout stores a bookmark to the image it was made in.
DMG_TMP := /tmp/sightline-blood-dmg

.PHONY: run test smoke app dmg install pictures clean

run:      ## Build and open a folder: make run ROOT=~/work
	mkdir -p build
	cd src && $(BLOOD) build -o ../build/sightline
	build/sightline "$(or $(ROOT),.)"

test:
	cd src && $(BLOOD) check && $(BLOOD) test

smoke:    ## Opens the built program and checks how long loading takes
	scripts/smoke.sh

app:      ## build/Sightline Blood.app
	mkdir -p build
	cd src && $(BLOOD) build --release -o ../build/sightline
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp build/sightline "$(APP)/Contents/MacOS/Sightline"
	cp Resources/AppIcon.icns Resources/Vendor/mermaid.min.js Resources/Vendor/MERMAID-LICENSE "$(APP)/Contents/Resources/"
	cp Resources/Info.plist "$(PLIST)"
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" "$(PLIST)"
	plutil -replace CFBundleVersion -string "$(BUILD)" "$(PLIST)"
	codesign --force --sign - "$(APP)"
	@echo "Built $(APP)"

dmg: app  ## build/Sightline-Blood-<version>.dmg with a drag-to-Applications window
	rm -rf $(DMG_TMP) "$(DMG)"
	mkdir -p $(DMG_TMP)/stage/.background
	cp -R "$(APP)" $(DMG_TMP)/stage/
	ln -s /Applications $(DMG_TMP)/stage/Applications
	cp Resources/dmg-background.tiff $(DMG_TMP)/stage/.background/background.tiff
	hdiutil create -volname "$(NAME)" -srcfolder $(DMG_TMP)/stage -fs HFS+ -format UDRW -ov $(DMG_TMP)/layout.dmg
	scripts/layout-dmg.sh $(DMG_TMP)/layout.dmg "$(NAME)" "$(NAME)" Resources/VolumeIcon.icns
	hdiutil convert $(DMG_TMP)/layout.dmg -format UDZO -imagekey zlib-level=9 -ov -o "$(DMG)"
	rm -rf $(DMG_TMP)
	@echo "Built $(DMG)"

install: app
	rm -rf "/Applications/$(NAME).app"
	cp -R "$(APP)" /Applications/

pictures: ## Retakes the README's pictures (after `make app`)
	scripts/pictures.sh

clean:
	rm -rf build src/.blood
