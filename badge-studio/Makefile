BUNDLE = build/Badge Studio.app
APP = $(BUNDLE)/Contents
FLAGS = -fobjc-arc -Wall -Wextra -Wshadow -Wunreachable-code -Wno-unused-parameter -framework Cocoa -framework UniformTypeIdentifiers -framework CoreBluetooth -framework IOKit -framework ImageIO
CORE = Media.m Editor.m Stock.m scenes/*.c $(CORE_SRC)
.PHONY: app run gui test
app:
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	cp Info.plist "$(APP)"
	cp Icon.icns "$(APP)/Resources/"
	cp Gallery.json "$(APP)/Resources/"
	clang $(FLAGS) App.m Bluetooth.m $(CORE) -o "$(APP)/MacOS/BadgeStudio"
	codesign --force --sign - "$(BUNDLE)"
run gui: app
	open "$(BUNDLE)"
test: app
	clang $(FLAGS) test_devices.m Bluetooth.m $(CORE) -o build/test-devices
	build/test-devices
	clang $(FLAGS) tests/parity.m $(CORE) -o build/parity
	build/parity
	clang $(FLAGS) tests/frames.m Editor.m Media.m scenes/*.c $(CORE_SRC) -o build/frames
	build/frames

include Core.mk

IOS_SCHEME = BadgeStudio
include ../ios.mk
