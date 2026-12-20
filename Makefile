# One-word commands for Kit config, the allow list and CI.
XCB = xcodebuild -project Keetra.xcodeproj -scheme Keetra \
	-destination 'platform=macOS,arch=arm64' -derivedDataPath .build/DerivedData -quiet
SOURCES = Keetra KeetraTests

.PHONY: install build test fmt lint run

install:
	xcodegen generate --quiet

# QA=<issue> gives the Debug app its own bundle ID, and so its own user defaults.
build: install
	$(XCB) build $(if $(QA),QA_BUNDLE_SUFFIX=.$(QA))

# The tests run inside the app, which reads its captures at launch: give it an empty home.
test: install
	TEST_RUNNER_CFFIXED_USER_HOME=$$(mktemp -d) $(XCB) test

fmt:
	swift format --in-place --recursive $(SOURCES)

lint:
	swift format lint --strict --recursive $(SOURCES)

run: build
	open .build/DerivedData/Build/Products/Debug/Keetra.app
