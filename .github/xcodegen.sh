#!/bin/bash
# Генератор проекта Xcode: готовый файл вместо долгой установки через brew
set -euo pipefail
VERSION=2.43.0
curl -fsSL --retry 3 -o /tmp/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "a4847ed77d3341a4d24049bc4424a3babca4c94ff1dcaaee923eaca2b32c678f  /tmp/xcodegen.zip" | shasum -a 256 -c
unzip -q -o /tmp/xcodegen.zip -d /tmp
/tmp/xcodegen/bin/xcodegen generate
