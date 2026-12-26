#!/usr/bin/env bash
# update-dashboard.sh — install the latest MetaCubeXD dashboard on the router.
# The build is kept as a small tgz on flash and extracted into RAM at boot.
# Usage: ROUTER=root@192.168.1.1 ./scripts/update-dashboard.sh [version]
set -euo pipefail
ROUTER=${ROUTER:-root@192.168.1.1}
VERSION=${1:-latest}

if [ "$VERSION" = latest ]; then
  URL=$(curl -fsSL https://api.github.com/repos/MetaCubeX/metacubexd/releases/latest \
    | sed -n 's/.*"browser_download_url": "\([^"]*compressed-dist\.tgz\)".*/\1/p' | head -1)
else
  URL="https://github.com/MetaCubeX/metacubexd/releases/download/${VERSION}/compressed-dist.tgz"
fi
[ -n "$URL" ] || { echo "cannot resolve the download URL"; exit 1; }
echo "downloading $URL"
TMP=$(mktemp)
curl -fsSL -o "$TMP" "$URL"
scp "$TMP" "$ROUTER:/etc/openclash/ui-metacubexd.tgz.new"
rm -f "$TMP"

ssh "$ROUTER" 'sh -s' <<'EOF'
set -e
[ -s /etc/openclash/ui-metacubexd.tgz.new ] || { echo "upload failed"; exit 1; }
mv /etc/openclash/ui-metacubexd.tgz.new /etc/openclash/ui-metacubexd.tgz
umount /etc/openclash/ui 2>/dev/null || true
mkdir -p /tmp/ocui /etc/openclash/ui
rm -rf /tmp/ocui/*
tar -xzf /etc/openclash/ui-metacubexd.tgz -C /tmp/ocui
mount --bind /tmp/ocui /etc/openclash/ui
echo "dashboard updated"
EOF
echo "Done. Hard-refresh the panel (Ctrl+Shift+R) to drop the old service worker."
