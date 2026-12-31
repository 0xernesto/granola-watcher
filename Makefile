# Build, sign, and install the menu bar app.
VERSION ?= 0.1.0
APP = build/GranolaWatcher.app

.PHONY: build app install clean

build:
	mkdir -p build
	swiftc -O -swift-version 6 -strict-concurrency=complete -target arm64-apple-macosx14.0 \
		Sources/GranolaWatcher/*.swift -o build/GranolaWatcher

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp build/GranolaWatcher $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/AppIcon.icns Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png $(APP)/Contents/Resources/
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(APP)/Contents/Info.plist
	codesign --force --deep --sign - $(APP)

install: app
	rm -rf /Applications/GranolaWatcher.app
	ditto $(APP) /Applications/GranolaWatcher.app

clean:
	rm -rf .build build
