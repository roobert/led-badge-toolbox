OUT = build
BUNDLE = $(OUT)/Badge Link Test.app
APP = $(BUNDLE)/Contents
SWIFT = swiftc -warnings-as-errors -module-cache-path "$(abspath $(OUT))/swift-cache"
.PHONY: app test run
app:
	mkdir -p "$(APP)/MacOS" "$(APP)/Resources"
	cp Icon.icns "$(APP)/Resources/"
	cp Info.plist "$(APP)/"
	$(SWIFT) -O main.swift EventLog.swift Radio.swift Suite.swift -o "$(APP)/MacOS/BadgeLinkTest"
	codesign --force --sign - "$(BUNDLE)"
	codesign --verify --strict "$(BUNDLE)"
test:
	mkdir -p "$(OUT)"
	$(SWIFT) Suite.swift EventLog.swift Tests.swift -o "$(OUT)/test-suite"
	"$(OUT)/test-suite"
run: app
	open "$(BUNDLE)"
