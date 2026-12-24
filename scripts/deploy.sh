#!/usr/bin/env bash
# deploy.sh — upload concord-aarch64.xz and run router/install.sh over SSH.
# Usage: ROUTER=root@192.168.1.1 ./scripts/deploy.sh [path/to/concord-aarch64.xz]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROUTER=${ROUTER:-root@192.168.1.1}
XZ=${1:-$HERE/../out/concord-aarch64.xz}
[ -f "$XZ" ] || { echo "missing $XZ (run build-concord.sh first)"; exit 1; }
scp "$XZ" "$ROUTER:/tmp/concord.xz"
ssh "$ROUTER" 'sh -s' < "$HERE/../router/install.sh"
