#!/bin/bash
# Opens the built program on this repo and fails when its first screen takes over 3 seconds: loading must
# never depend on the 30-second refresh.   usage: scripts/smoke.sh [program]
set -euo pipefail
cd "$(dirname "$0")/.."
ms=$("${1:-build/sightline}" . --ready | sed -n 's/^ready_ms //p')
echo "loaded in $ms ms"
test "$ms" -lt 3000
