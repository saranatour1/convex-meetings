#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

developer="$(xcode-select -p)"
if [[ "$developer" == *CommandLineTools* ]]; then
  frameworks="$developer/Library/Developer/Frameworks"
  libraries="$developer/Library/Developer/usr/lib"
  exec swift test \
    -Xswiftc -F -Xswiftc "$frameworks" \
    -Xlinker -F -Xlinker "$frameworks" \
    -Xlinker -rpath -Xlinker "$frameworks" \
    -Xlinker -rpath -Xlinker "$libraries" \
    "$@"
fi

exec swift test "$@"
