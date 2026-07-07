# Build and install the menu bar app.

.PHONY: app install clean

# Build a release binary and wrap it in a .app bundle.
app:
	swift build -c release --product SleeplessApp
	rm -rf build/Sleepless.app
	mkdir -p build/Sleepless.app/Contents/MacOS
	cp .build/release/SleeplessApp build/Sleepless.app/Contents/MacOS/SleeplessApp
	printf '%s\n' \
	'<?xml version="1.0" encoding="UTF-8"?>' \
	'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
	'<plist version="1.0">' \
	'<dict>' \
	'	<key>CFBundleIdentifier</key>' \
	'	<string>com.bbrizly.sleepless</string>' \
	'	<key>CFBundleName</key>' \
	'	<string>Sleepless</string>' \
	'	<key>CFBundleExecutable</key>' \
	'	<string>SleeplessApp</string>' \
	'	<key>CFBundlePackageType</key>' \
	'	<string>APPL</string>' \
	'	<key>CFBundleShortVersionString</key>' \
	'	<string>0.1.0</string>' \
	'	<key>LSMinimumSystemVersion</key>' \
	'	<string>13.0</string>' \
	'	<key>LSUIElement</key>' \
	'	<true/>' \
	'</dict>' \
	'</plist>' \
	> build/Sleepless.app/Contents/Info.plist
	codesign --force -s - build/Sleepless.app

# Copy the app into Applications.
install:
	rm -rf /Applications/Sleepless.app
	cp -R build/Sleepless.app /Applications/
	@echo "installed. open Sleepless from Applications to start it."

clean:
	rm -rf build
	swift package clean
