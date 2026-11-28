#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d "${TMPDIR:-/tmp}/airquick-logs.XXXXXX")"
trap 'rm -rf "$output"' EXIT
swiftc iosApp/AirQuickApp/AirQuickLogs.swift iosApp/LogsTests/main.swift -o "$output/tests"
"$output/tests"
