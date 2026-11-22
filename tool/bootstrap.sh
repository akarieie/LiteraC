#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d android ]; then
  scaffold_dir=$(mktemp -d)
  trap 'rm -rf "$scaffold_dir"' EXIT
  flutter create --empty --platforms=android --project-name reading_practice --org edu.readingcircle "$scaffold_dir/app"
  cp -R "$scaffold_dir/app/android" ./android
  python3 tool/configure_android.py
fi
flutter pub get
