#!/bin/sh
# install.sh — replace OpenClash's core with concord. Run ON the router.
#   usage: ssh root@<router> 'sh -s' < router/install.sh
# Requires: /tmp/concord.xz (uploaded concord-aarch64.xz)
# Note: /etc/init.d/openclash itself is NOT modified.
set -e

XZ="${CONCORD_XZ:-/tmp/concord.xz}"
OC=/etc/openclash

[ -f "$XZ" ] || { echo "error: $XZ not found (upload concord-aarch64.xz to /tmp/concord.xz first)"; exit 1; }
[ -d "$OC" ] || { echo "error: $OC not found - is OpenClash installed?"; exit 1; }

echo "== stop OpenClash =="
/etc/init.d/openclash stop >/dev/null 2>&1 || true

echo "== core archive =="
cp "$XZ" "$OC/concord.xz"
rm -f "$OC/clash_meta.xz" /tmp/clash_meta

echo "== /etc/init.d/clashcore =="
cat > /etc/init.d/clashcore <<'INIT'
#!/bin/sh /etc/rc.common
START=20
STOP=90
dec() {
    [ -f "$1" ] || return 0
    if [ ! -s "$2" ] || [ "$1" -nt "$2" ]; then
        xz -dc "$1" > "$2.tmp" && chmod 0755 "$2.tmp" && mv -f "$2.tmp" "$2"
    fi
}
start() {
    dec /etc/openclash/concord.xz /tmp/clash
    dec /etc/openclash/GeoSite.dat.xz /tmp/GeoSite.dat
    ln -sf /tmp/GeoSite.dat /etc/openclash/GeoSite.dat
    # dashboard (MetaCubeXD) inside home for concord's /ui/
    mkdir -p /tmp/ocui /etc/openclash/ui
    if [ -f /etc/openclash/ui-metacubexd.tgz ]; then
        tar -xzf /etc/openclash/ui-metacubexd.tgz -C /tmp/ocui 2>/dev/null
        mount --bind /tmp/ocui /etc/openclash/ui 2>/dev/null
    elif [ -d /usr/share/openclash/ui/metacubexd ]; then
        mount --bind /usr/share/openclash/ui/metacubexd /etc/openclash/ui 2>/dev/null
    fi
}
stop() {
    rm -f /tmp/clash /tmp/GeoSite.dat
}
INIT
chmod 0755 /etc/init.d/clashcore

echo "== wrapper =="
rm -f "$OC/core/clash_meta"
cat > "$OC/core/clash_meta" <<'WRAP'
#!/bin/sh
DIR=/etc/openclash
CFG=""
MODE=run
while [ $# -gt 0 ]; do
  case "$1" in
    -d|--directory) DIR="$2"; shift 2;;
    -f|-c|--config) CFG="$2"; shift 2;;
    -t|--test) MODE=test; shift;;
    -v|--version) exec /tmp/clash --version;;
    *) shift;;
  esac
done
if [ "$MODE" = test ]; then
  [ -n "$CFG" ] || exit 1
  exec /tmp/clash -t -c "$CFG"
fi
if [ -n "$CFG" ]; then
  exec /tmp/clash run -d "$DIR" -c "$CFG"
else
  exec /tmp/clash run -d "$DIR"
fi
WRAP
chmod 0755 "$OC/core/clash_meta"
ln -sfn "$OC/core/clash_meta" "$OC/clash"

echo "== dashboard bind mount (concord needs external-ui inside home) =="
mkdir -p "$OC/ui"
mount | grep -q " $OC/ui " || mount --bind /usr/share/openclash/ui "$OC/ui"

echo "== custom overwrite =="
F="$OC/custom/openclash_custom_overwrite.sh"
if [ -f "$F" ] && ! grep -q "external-controller-cors" "$F"; then
  cp "$F" "$F.bak.$(date +%s)"
  cat > /tmp/oc_block.$$ <<'BLK'
# ---- Rust core adjustments ------------------------------------------
ruby_edit "$CONFIG_FILE" "['external-controller-cors']" "{'allow-origins'=>['*'], 'allow-private-network'=>true}"
ruby_edit "$CONFIG_FILE" "['external-ui']" "'/etc/openclash/ui'"
# --------------------------------------------------------------------
BLK
  awk -v ins="/tmp/oc_block.$$" '/^exit 0$/ && !done { while ((getline line < ins) > 0) print line; close(ins); done=1 } { print }' "$F" > "$F.new" && mv "$F.new" "$F"
  rm -f /tmp/oc_block.$$
else
  echo "(overwrite already patched, or file missing)"
fi

echo "== start =="
/etc/init.d/clashcore start
uci set openclash.config.enable=1 2>/dev/null || true
uci commit openclash 2>/dev/null || true
/etc/init.d/openclash start

echo
echo "done. Check:"
echo "  pidof clash"
echo "  tail -f /tmp/openclash.log"
