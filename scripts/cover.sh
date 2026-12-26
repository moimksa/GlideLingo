#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build docs/images
xcrun swiftc -swift-version 5 -target arm64-apple-macosx15.2 Tools/{Mark,Cover}.swift -o .build/Cover
.build/Cover
