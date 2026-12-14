NAME := DMGAutoInstaller
LABEL := com.alxhill.DMGAutoInstaller
# Put SIGN_IDENTITY := <identity> in local.mk (gitignored) to sign with a real certificate.
-include local.mk
SIGN_IDENTITY ?= -

APP := build/$(NAME).app
ZIP := build/$(NAME).zip
INSTALLED_APP := /Applications/$(NAME).app
LOG := $(HOME)/Library/Logs/$(NAME).log

.PHONY: build dist install uninstall logs clean

build: $(APP)

$(APP): Sources/*.swift Info.plist
	rm -rf $@
	mkdir -p $@/Contents/MacOS
	cp Info.plist $@/Contents/Info.plist
	swiftc -O -swift-version 5 -o $@/Contents/MacOS/$(NAME) Sources/*.swift
	codesign --force --options runtime --sign "$(SIGN_IDENTITY)" $@

dist: build
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "Built $(ZIP)"

# Restarts an already-installed agent on the new build; otherwise opening the app sets it up.
install: build
	rm -rf "$(INSTALLED_APP)"
	ditto $(APP) "$(INSTALLED_APP)"
	launchctl kickstart -k gui/$$(id -u)/$(LABEL) 2>/dev/null || open "$(INSTALLED_APP)"

uninstall:
	-"$(INSTALLED_APP)/Contents/MacOS/$(NAME)" --uninstall
	rm -rf "$(INSTALLED_APP)"

logs:
	tail -f "$(LOG)"

clean:
	rm -rf build
