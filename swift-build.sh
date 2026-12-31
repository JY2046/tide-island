#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk=$(xcrun --show-sdk-path)
fallback="$(dirname "$sdk")/MacOSX26.5.sdk"
if [[ -d "$fallback" ]]; then sdk="$fallback"; fi
exec xcrun swiftc -sdk "$sdk" -target "$(uname -m)-apple-macos14.0" "$@"
