# Included by the app Makefiles after setting IOS_SCHEME.
IOS_DERIVED = build/ios
IOS_PRODUCTS = $(IOS_DERIVED)/Build/Products
IOS_XCODE = xcodebuild -project ios/$(IOS_SCHEME).xcodeproj -scheme $(IOS_SCHEME) \
	-configuration Debug -derivedDataPath "$(IOS_DERIVED)" -quiet
IOS_SELECT = python3 ../ios_destination.py

.PHONY: ios-build ios-test ios-run ios-deploy
ios-build:
	$(IOS_XCODE) -destination 'generic/platform=iOS Simulator' build

ios-test:
	@set -e; id=$$($(IOS_SELECT) simulator "$(SIMULATOR)"); \
	$(IOS_XCODE) -destination "platform=iOS Simulator,id=$$id" -parallel-testing-enabled NO test

ios-run: ios-build
	@set -e; id=$$($(IOS_SELECT) simulator "$(SIMULATOR)"); \
	app="$(IOS_PRODUCTS)/Debug-iphonesimulator/$(IOS_SCHEME).app"; \
	bundle=$$(plutil -extract CFBundleIdentifier raw "$$app/Info.plist"); \
	xcrun simctl bootstatus "$$id" -b; \
	open -a Simulator; \
	xcrun simctl install "$$id" "$$app"; \
	xcrun simctl launch --terminate-running-process "$$id" "$$bundle"

ios-deploy:
	@set -e; id=$$($(IOS_SELECT) device "$(DEVICE)"); \
	$(IOS_XCODE) -destination "platform=iOS,id=$$id" -allowProvisioningUpdates build; \
	app="$(IOS_PRODUCTS)/Debug-iphoneos/$(IOS_SCHEME).app"; \
	bundle=$$(plutil -extract CFBundleIdentifier raw "$$app/Info.plist"); \
	xcrun devicectl device install app --device "$$id" "$$app"; \
	xcrun devicectl device process launch --device "$$id" --terminate-existing "$$bundle"
