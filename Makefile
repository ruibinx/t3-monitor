APP := .build/T3 Monitor.app
SDK := $(shell xcrun --sdk macosx --show-sdk-path)

.PHONY: build run
build:
	mkdir -p "$(APP)/Contents/MacOS"
	MACOSX_DEPLOYMENT_TARGET=14.0 swiftc -sdk "$(SDK)" -O Sources/*.swift -o "$(APP)/Contents/MacOS/T3Monitor"
	cp Info.plist "$(APP)/Contents/Info.plist"
	codesign --force --sign - "$(APP)"

run: build
	open "$(APP)"

.PHONY: test
test:
	mkdir -p .build
	MACOSX_DEPLOYMENT_TARGET=14.0 swiftc -sdk "$(SDK)" $(filter-out Sources/T3Monitor.swift,$(wildcard Sources/*.swift)) Tests/ApprovalTests.swift -o .build/ApprovalTests
	.build/ApprovalTests

VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
ARCHIVE := T3-Monitor-$(VERSION)-macOS-universal.zip
RELEASE_APP := .build/release/T3 Monitor.app

.PHONY: release
release:
	mkdir -p "$(RELEASE_APP)/Contents/MacOS"
	swiftc -target arm64-apple-macosx14.0 -sdk "$(SDK)" -O Sources/*.swift -o .build/T3Monitor-arm64
	swiftc -target x86_64-apple-macosx14.0 -sdk "$(SDK)" -O Sources/*.swift -o .build/T3Monitor-x86_64
	lipo -create .build/T3Monitor-arm64 .build/T3Monitor-x86_64 -output "$(RELEASE_APP)/Contents/MacOS/T3Monitor"
	cp Info.plist "$(RELEASE_APP)/Contents/Info.plist"
	codesign --force --sign - "$(RELEASE_APP)"
	codesign --verify --strict --all-architectures "$(RELEASE_APP)"
	cd .build/release && ditto -c -k --norsrc --keepParent "T3 Monitor.app" "$(ARCHIVE)" && shasum -a 256 "$(ARCHIVE)" > "$(ARCHIVE).sha256"
