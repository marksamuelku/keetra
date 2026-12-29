# One-word commands for Kit config, the allow list and CI.
XCB = xcodebuild -project Keetra.xcodeproj -scheme Keetra \
	-destination 'platform=macOS,arch=arm64' -derivedDataPath .build/DerivedData -quiet
SOURCES = Keetra KeetraTests Tools scripts

# xcodebuild refuses to run from the Command Line Tools, which `xcode-select` can point at.
ifeq ($(shell xcode-select -p 2>/dev/null),/Library/Developer/CommandLineTools)
export DEVELOPER_DIR = /Applications/Xcode.app/Contents/Developer
endif

.PHONY: install build test fmt lint run bench icon

install:
	xcodegen generate --quiet

# QA=<issue> gives the Debug app its own bundle ID, and so its own user defaults. It is signed with
# this Mac's Apple Development certificate when there is one: macOS drops an ad-hoc build's
# Microphone and Screen Recording permission on a rebuild. QA=granted is the one that holds them.
build: TEAM = $(shell security find-certificate -c "Apple Development" -p 2>/dev/null | \
	openssl x509 -noout -subject -nameopt multiline 2>/dev/null | sed -n 's/ *organizationalUnitName *= //p')
build: install
	$(XCB) build $(if $(QA),QA_BUNDLE_SUFFIX=.$(QA) \
		$(if $(TEAM),CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=$(TEAM)))

# The tests run inside the app: give it an empty home, so none can reach the person's captures.
test: install
	TEST_RUNNER_CFFIXED_USER_HOME=$$(mktemp -d) $(XCB) test

fmt:
	swift format --in-place --recursive $(SOURCES)

lint:
	swift format lint --strict --recursive $(SOURCES)

run: build
	open .build/DerivedData/Build/Products/Debug/Keetra.app

# AUDIO=<file> SCRIPT=<text file> measures another recording against its script.
bench:
	Tools/SpeechBench/run.sh $(if $(AUDIO),"$(AUDIO)") $(if $(SCRIPT),"$(SCRIPT)")

# Redraws the app icon's PNGs from design/icon/. Run it after editing those SVGs and commit both.
icon:
	swift scripts/export-app-icon.swift
