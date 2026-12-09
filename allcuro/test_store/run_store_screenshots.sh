#!/bin/bash
# Regenerates the customer-app Play Store screenshots, reproducibly.
#   cd allcuro && test_store/run_store_screenshots.sh
# Pins flutter_tester's wall clock to 9 Dec 2026, 11:59 IST (see pin_clock.c),
# renders raw/ + plain/ with Flutter, then frames them with frame_all.py.
set -euo pipefail
cd "$(dirname "$0")/.."
LIB="${TMPDIR:-/tmp}/allcuro_pin_clock.dylib"
clang -dynamiclib -arch x86_64 -arch arm64 -O2 -o "$LIB" test_store/pin_clock.c
export TZ=Asia/Kolkata
export PIN_EPOCH=1796797740   # 2026-12-09T11:59:00+05:30
# Call the Flutter tool's Dart directly: the `flutter` wrapper is a bash
# script and macOS strips DYLD_* variables when it starts /bin/bash.
FLUTTER_ROOT="${FLUTTER_ROOT:-$(cd "$(dirname "$(command -v flutter)")/.." && pwd -P)}"
export FLUTTER_ROOT
DYLD_INSERT_LIBRARIES="$LIB" "$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" \
  --packages="$FLUTTER_ROOT/packages/flutter_tools/.dart_tool/package_config.json" \
  "$FLUTTER_ROOT/bin/cache/flutter_tools.snapshot" test test_store/store_screenshots_test.dart \
  --dart-define=SUPABASE_URL=https://demo.allcuro.test "$@"
python3 test_store/frame_all.py
