#!/bin/bash
# Copyright (c) Meta Platforms, Inc. and affiliates.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Origami Studio - one-step build.
#
#   ./build.sh            fetch pinned deps -> build deps -> codegen -> generate Origami.xcodeproj
#   ./build.sh --build    ... then build the app with xcodebuild
#   ./build.sh --test     ... then build and run all XCTest bundles
#   ./build.sh --open     ... then open the project in Xcode
#
#   ./build.sh --viewer           the Origami Viewer (iOS) instead: deps for the iOS Simulator,
#                                 "Origami Viewer.xcodeproj" (Studio's project is left as it is)
#   ./build.sh --viewer --build   ... then build "Origami Viewer.app" for the iOS Simulator
#   ./build.sh --viewer --test    ... then run the Viewer tests on an iOS Simulator
#   ./build.sh --viewer --device  ... deps for devices too; --build then builds for an iPhone or iPad,
#                                 signed with your team from scripts/Local.xcconfig
#
# Options: --config Debug|Release (default Debug), --jobs N (default 8),
#          --skip-deps (reuse .deps as is), --targets A,B (generate a subset project),
#          --strict-checks (or ORIGAMI_STRICT_CHECKS=1): Debug builds with libc++ debug hardening,
#          which aborts on undefined behavior such as std::clamp with inverted bounds or a
#          comparator that is not a strict weak ordering. Off by default.
#          The setting is written into the generated project; re-run without it to turn it off.
# Only Xcode (and its command line tools) is required. Pinned CMake/Ninja/XcodeGen
# binaries are downloaded into .tools/, third-party sources into .deps/.
# Everything is idempotent and incremental; re-run after pulling.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
SRC_ROOT="${ORIGAMI_SRC_ROOT:-$REPO}"
OUT="${ORIGAMI_OUT:-$REPO}"
CONFIG=Debug
JOBS=8
DO_BUILD=0; DO_TEST=0; DO_OPEN=0; SKIP_DEPS=0; TARGETS=""; VIEWER=0; DEVICE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --build) DO_BUILD=1 ;;
    --test) DO_TEST=1 ;;
    --open) DO_OPEN=1 ;;
    --config) CONFIG="$2"; shift ;;
    --jobs) JOBS="$2"; shift ;;
    --skip-deps) SKIP_DEPS=1 ;;
    --targets) TARGETS="$2"; shift ;;
    --viewer) VIEWER=1 ;;
    --device) DEVICE=1 ;;
    --strict-checks) export ORIGAMI_STRICT_CHECKS=1 ;;
    -h|--help) awk '/^# Origami Studio - one-step build/{p=1} p && /^set -euo/{exit} p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
export JOBS

step() { echo; echo "==> $*"; }
PY=/usr/bin/python3

step "Checking Xcode"
xcodebuild -version || { echo "Xcode is required (xcode-select --install / install Xcode)" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || { echo "macOS only" >&2; exit 1; }

if [ $VIEWER -eq 1 ]; then
  SDKS=(iphonesimulator)
  [ $DEVICE -eq 1 ] && SDKS+=(iphoneos)
fi

if [ $SKIP_DEPS -eq 0 ]; then
  step "Fetching pinned dependencies"
  $PY "$REPO/scripts/fetch_deps.py"
  if [ $VIEWER -eq 1 ]; then
    for sdk in "${SDKS[@]}"; do
      step "Building dependencies for $sdk"
      ORIGAMI_DEPS_PLATFORM=$sdk "$REPO/scripts/build_deps.sh"
    done
  else
    step "Building dependencies"
    "$REPO/scripts/build_deps.sh"
  fi
fi

step "Code generation"
$PY "$REPO/scripts/codegen.py" --root "$SRC_ROOT" --gen "$OUT/Generated"

GEN_ARGS=(--root "$SRC_ROOT" --out "$OUT")
[ -n "$TARGETS" ] && GEN_ARGS+=(--targets "$TARGETS")
if [ $VIEWER -eq 1 ]; then
  step "Generating Origami Viewer.xcodeproj"
  $PY "$REPO/scripts/gen_project.py" "${GEN_ARGS[@]}" --platform ios --name "Origami Viewer"
  XCB=(xcodebuild -project "$OUT/Origami Viewer.xcodeproj" -scheme "Origami Viewer" -configuration "$CONFIG"
       -jobs "$JOBS" -derivedDataPath "$OUT/build/ViewerDerivedData")
  if [ $DO_BUILD -eq 1 ]; then
    if [ $DEVICE -eq 1 ]; then
      step "Building Origami Viewer for iOS devices ($CONFIG)"
      "${XCB[@]}" -destination "generic/platform=iOS" -allowProvisioningUpdates build
      echo "App: $OUT/build/ViewerDerivedData/Build/Products/$CONFIG-iphoneos/Origami Viewer.app"
    else
      step "Building Origami Viewer for the iOS Simulator ($CONFIG)"
      "${XCB[@]}" -destination "generic/platform=iOS Simulator" build
      echo "App: $OUT/build/ViewerDerivedData/Build/Products/$CONFIG-iphonesimulator/Origami Viewer.app"
    fi
  fi
  if [ $DO_TEST -eq 1 ]; then
    SIM="$($PY "$REPO/scripts/simulator.py" udid)"
    step "Running Viewer tests on simulator $SIM"
    "${XCB[@]}" -destination "id=$SIM" test
  fi
  if [ $DO_OPEN -eq 1 ]; then
    open "$OUT/Origami Viewer.xcodeproj"
  fi
  step "Done"
  exit 0
fi

step "Generating Xcode project"
$PY "$REPO/scripts/gen_project.py" "${GEN_ARGS[@]}"

XCB=(xcodebuild -project "$OUT/Origami.xcodeproj" -configuration "$CONFIG" -jobs "$JOBS"
     -derivedDataPath "$OUT/build/DerivedData" -destination "platform=macOS")
if [ $DO_BUILD -eq 1 ]; then
  step "Building Origami Studio ($CONFIG)"
  "${XCB[@]}" -scheme "Origami Studio" build
  echo "App: $OUT/build/DerivedData/Build/Products/$CONFIG/Origami Studio.app"
fi
if [ $DO_TEST -eq 1 ]; then
  step "Running tests"
  "${XCB[@]}" -scheme AllTests test
fi
if [ $DO_OPEN -eq 1 ]; then
  open "$OUT/Origami.xcodeproj"
fi
step "Done"
