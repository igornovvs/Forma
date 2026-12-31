#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Build/Preview
xcrun swiftc -target arm64-apple-macosx14.0 -swift-version 5 -parse-as-library Shared/{Design,Library}.swift Tests/ModelTests.swift -o Build/LogicChecks
Build/LogicChecks
xcrun swiftc -target arm64-apple-macosx14.0 -swift-version 5 -parse-as-library -D FORMA_RENDER_TESTS Shared/{Design,Library,Artwork}.swift Tests/RenderTests.swift -o Build/RenderChecks
Build/RenderChecks "$PWD/Resources/Amalfi.png" "$PWD/Build/Preview"
if [[ -z "${CI:-}" ]]; then open Build/Preview; fi
