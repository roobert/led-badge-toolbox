#!/bin/sh
# Regenerate projects and opaque iOS app icons from the shared artwork.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
xcrun --sdk macosx clang -fobjc-arc -framework Cocoa tools/icons.m -o build/ios-icons
build/ios-icons --ios
for app in live studio; do
    (cd "../badge-$app/ios" && xcodegen generate)
done
