# Build, sign, and install the menu bar app.
APP = build/GranolaWatcher.app

# SwiftPM 6.4 cannot initialize Swift Build with standalone Command Line Tools (swiftpm#10561).
ifeq ($(shell xcode-select -p),/Library/Developer/CommandLineTools)
BUILD_FLAGS = --build-system native
endif

.PHONY: build app install clean

build:
	swift build -c release $(BUILD_FLAGS)

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/GranolaWatcher $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	codesign --force --deep --sign - $(APP)

install: app
	rm -rf /Applications/GranolaWatcher.app
	ditto $(APP) /Applications/GranolaWatcher.app

clean:
	rm -rf .build build
