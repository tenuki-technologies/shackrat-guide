#!/usr/bin/env sh
# Formats the Guide's Dart code. With --check, changes nothing and fails if
# anything would change, as CI does.
#
# Dart is formatted in each package's own language version, which `dart
# format` reads from the package's .dart_tool/package_config.json. Without
# it -- a fresh clone, a package never opened -- it silently uses the
# newest style and disagrees with everyone else about the same files. So a
# package is resolved first if it hasn't been.
set -eu
cd "$(dirname "$0")/.."
for package in packages/*/; do
  if [ ! -f "$package.dart_tool/package_config.json" ]; then
    (cd "$package" && dart pub get >/dev/null)
  fi
done
if [ "${1:-}" = "--check" ]; then
  dart format --output=none --set-exit-if-changed packages
else
  dart format packages
fi
