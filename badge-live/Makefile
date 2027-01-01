BUNDLE = build/Badge Live.app
APP = $(BUNDLE)/Contents
FLAGS = -Wall -Wextra -Wshadow -Wunreachable-code -Wno-unused-parameter -fobjc-arc -framework Cocoa -framework CoreBluetooth -framework CoreWLAN -framework CoreLocation -framework MapKit
SRC = Radio.m Nearby.m StreetLookup.m Sources.m $(CORE_SRC)
.PHONY: app run test
app:
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	cp Info.plist "$(APP)"
	cp Icon.icns "$(APP)/Resources/"
	clang $(FLAGS) App.m $(SRC) -o "$(APP)/MacOS/BadgeLive"
	codesign --force --sign - "$(BUNDLE)"
run: app
	open "$(BUNDLE)"
test: app
	clang $(FLAGS) tests.m $(SRC) -o build/tests
	build/tests
include Core.mk

IOS_SCHEME = BadgeLive
include ../ios.mk
