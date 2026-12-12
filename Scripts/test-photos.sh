#!/bin/bash
# Integration tests write to Photos. Never select a personal simulator by name.
set -euo pipefail
cd "$(dirname "$0")/.."
runtime="${SPARK_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-18-5}"
device="${SPARK_DEVICE:-com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro}"
fixture="SparkCameraTests/Fixtures.xcassets/Studio.dataset/Studio.jpg"
test -f "$fixture"
udid="$(xcrun simctl create 'Spark Camera Photo Tests' "$device" "$runtime")"
cleanup() {
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid"
}
trap cleanup EXIT
xcrun simctl bootstatus "$udid" -b
xcrun simctl addmedia "$udid" "$fixture"
xcrun simctl privacy "$udid" grant photos-add dzw.SparkCamera
xcodebuild -workspace SparkCamera.xcworkspace -scheme SparkCamera \
    -configuration Debug -destination "platform=iOS Simulator,id=$udid" \
    -parallel-testing-enabled NO \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SPARK_TEST_PHOTOS' test
