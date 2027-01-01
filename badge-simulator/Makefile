FIRMWARE_DIR ?= ../badgemagic-firmware
SIM = $(FIRMWARE_DIR)/simulator
BUNDLE = build/Badge Simulator.app
APP = $(BUNDLE)/Contents
FLAGS = -fobjc-arc -Wall -Wextra -Wshadow -Wunreachable-code -Wno-unused-parameter -framework Cocoa -framework UniformTypeIdentifiers -framework ImageIO
.PHONY: app run gui test
app: worker
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	cp Info.plist "$(APP)"
	cp Icon.icns "$(APP)/Resources/"
	cp "$(SIM)/build/sim" "$(APP)/Resources/sim.new"
	mv -f "$(APP)/Resources/sim.new" "$(APP)/Resources/sim"
	clang $(FLAGS) App.m Import.m SimulatorReply.m $(CORE_SRC) -o "$(APP)/MacOS/BadgeSimulator"
	codesign --force --sign - "$(BUNDLE)"
run gui: app
	open "$(BUNDLE)"
.PHONY: worker
worker:
	@test "$$(git -C "$(FIRMWARE_DIR)" rev-parse HEAD)" = "$$(cat firmware.rev)" || test "$(DEV)" = 1 || { echo "Check firmware.rev or set DEV=1"; exit 1; }
	$(MAKE) -C "$(SIM)" build/sim
test: app
	$(MAKE) -C "$(SIM)" test test-live
	clang $(FLAGS) test_import.m Import.m SimulatorReply.m $(CORE_SRC) -o build/test-import
	build/test-import

include Core.mk
