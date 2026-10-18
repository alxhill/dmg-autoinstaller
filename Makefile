NAME := DMGAutoInstaller
LABEL := com.alxhill.DMGAutoInstaller
SIGN_IDENTITY ?= -
# Set AUTO=1 to install Gatekeeper-approved apps without a confirmation prompt.
AUTO ?=

APP := build/$(NAME).app
INSTALLED_APP := $(HOME)/Applications/$(NAME).app
AGENT := $(HOME)/Library/LaunchAgents/$(LABEL).plist
LOG := $(HOME)/Library/Logs/$(NAME).log
DOMAIN := gui/$(shell id -u)
EXTRA_ARGS := $(if $(AUTO),<string>--auto</string>,)

.PHONY: build install uninstall restart logs clean

build: $(APP)

$(APP): Sources/*.swift Info.plist
	rm -rf $@
	mkdir -p $@/Contents/MacOS
	cp Info.plist $@/Contents/Info.plist
	swiftc -O -swift-version 5 -o $@/Contents/MacOS/$(NAME) Sources/*.swift
	codesign --force --sign "$(SIGN_IDENTITY)" $@

install: build
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	mkdir -p $(HOME)/Applications $(HOME)/Library/LaunchAgents
	rm -rf "$(INSTALLED_APP)"
	ditto $(APP) "$(INSTALLED_APP)"
	sed -e 's|@LABEL@|$(LABEL)|g' \
	    -e 's|@BINARY@|$(INSTALLED_APP)/Contents/MacOS/$(NAME)|' \
	    -e 's|@EXTRA_ARGS@|$(EXTRA_ARGS)|' \
	    -e 's|@LOG@|$(LOG)|g' \
	    launchagent.plist.in > "$(AGENT)"
	launchctl bootstrap $(DOMAIN) "$(AGENT)"
	@echo "Installed. Logs: $(LOG)"

uninstall:
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	rm -f "$(AGENT)"
	rm -rf "$(INSTALLED_APP)"

restart:
	launchctl kickstart -k $(DOMAIN)/$(LABEL)

logs:
	tail -f "$(LOG)"

clean:
	rm -rf build
