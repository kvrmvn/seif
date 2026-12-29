#!/bin/bash
# Генератор проекта Xcode: готовый файл вместо долгой установки через brew
set -euo pipefail
VERSION=2.43.0
curl -fsSL --retry 3 -o /tmp/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
shasum -a 256 /tmp/xcodegen.zip
unzip -q -o /tmp/xcodegen.zip -d /tmp
/tmp/xcodegen/bin/xcodegen generate
