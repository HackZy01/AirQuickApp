#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./scripts/prepare-nearby-app.sh --auto
cd iosApp
xcodegen generate
mkdir -p AirQuickApp.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
cp ../AirQuickCore/vendor/google-nearby/Package.resolved AirQuickApp.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
