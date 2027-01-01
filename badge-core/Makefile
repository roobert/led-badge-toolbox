WARNINGS = -Wall -Wextra -Wshadow -Wunreachable-code -Wno-unused-parameter
.PHONY: test
test:
	mkdir -p build
	clang $(WARNINGS) -fobjc-arc -framework Cocoa -framework CoreBluetooth -framework ImageIO tests.m src/*.m src/draw.c -o build/tests
	build/tests

.PHONY: icons
icons:
	mkdir -p build
	clang $(WARNINGS) -fobjc-arc -framework Cocoa tools/icons.m -o build/icons
	build/icons
