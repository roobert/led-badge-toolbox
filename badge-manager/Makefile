.DEFAULT_GOAL := app
BUNDLE = build/Badge Manager.app
APP = $(BUNDLE)/Contents
FLAGS = -fobjc-arc -Wall -Wextra -Wshadow -Wunreachable-code -Wno-unused-parameter -framework Cocoa -framework CoreBluetooth -framework UniformTypeIdentifiers
USB_SRC = USB.m UpdateLog.m Firmware.m Programmer.m
BLE_SRC = Devices.m NameSession.m
APP_SRC = App.m $(BLE_SRC) $(USB_SRC) $(CORE_SRC)
.PHONY: app run gui test check
check: FLAGS += -Werror
check: test
	xcrun clang-format --dry-run --Werror *.h *.m
	clang --analyze -fobjc-arc -Xanalyzer -analyzer-output=text $(APP_SRC)
	codesign --verify --strict "$(BUNDLE)"

app:
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	cp Info.plist "$(APP)"
	cp Icon.icns "$(APP)/Resources/"
	clang $(FLAGS) $(APP_SRC) -o "$(APP)/MacOS/BadgeManager"
	codesign --force --sign - "$(BUNDLE)"
run gui: app
	open "$(BUNDLE)"
test: app
	clang $(FLAGS) test_updater.m $(USB_SRC) core/BadgeWindow.m -o build/test-updater
	build/test-updater
	clang $(FLAGS) test_names.m $(BLE_SRC) core/BadgeBluetooth.m -o build/test-names
	build/test-names

include Core.mk
