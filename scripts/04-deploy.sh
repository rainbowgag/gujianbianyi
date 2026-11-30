#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
WEBROOT="${FW_WEBROOT:-/var/www/openwrt-firmware}"
BASE_URL="${FW_BASE_URL:-http://3.flysub.org:25532}"

mkdir -p "$WEBROOT/firmware"

deploy_model() {
  local model="$1" target="$2" board="$3"
  local VER="${VER:-$(ls -1 "$BASE/artifacts/$model" 2>/dev/null | sort -V | tail -1 || true)}"
  [ -n "$VER" ] || { echo "no artifact for $model"; return 1; }
  local SRC="$BASE/artifacts/$model/$VER"
  local DEST="$WEBROOT/firmware/$target/$board"
  mkdir -p "$DEST"

  local sys
  sys="$(find "$SRC" -maxdepth 1 -type f -name '*squashfs-sysupgrade.bin' | head -1)"
  [ -n "$sys" ] || { echo "no sysupgrade for $model/$VER"; return 1; }

  cp -f "$sys" "$DEST/kwrt-$VER-$target-$board-squashfs-sysupgrade.bin"
  find "$SRC" -maxdepth 1 -type f \( -name '*squashfs-factory.ubi' -o -name '*factory.bin' \) -print0 \
    | while IFS= read -r -d '' f; do cp -f "$f" "$DEST/" 2>/dev/null || true; done

  echo "$VER" > "$DEST/version.txt"
  (cd "$DEST" && sha256sum "kwrt-$VER-$target-$board-squashfs-sysupgrade.bin" > sha256sums)
  printf '%s %s %s 更新至 %s\n' "$(date '+%F %T')" "$model" "$board" "$VER" \
    >> "$WEBROOT/firmware/updatelogs.txt"
  printf '%s %s 更新至 %s\n' "$(date '+%F %T')" "$board" "$VER" >> "$DEST/updatelogs.txt"

  echo "deployed $model $VER -> $DEST"
}

deploy_model ax6 qualcommax-ipq807x redmi_ax6
deploy_model q30pro mediatek-filogic jcg_q30-pro

# passwall-editor 插件镜像
bash "$BASE/scripts/07-build-pwc-ipk.sh"
PWC="$BASE/repos/passwall-editor/passwall-device-control"
PWC_VER="$(tr -d '\r\n' < "$PWC/VERSION")"
IPK="$WEBROOT/luci-app-passwall-device_${PWC_VER}_all.ipk"
cp -f "$PWC/dist/luci-app-passwall-device_${PWC_VER}_all.ipk" "$IPK"
cp -f "$PWC/onekey.sh" "$WEBROOT/onekey.sh"

SHA="$(sha256sum "$IPK" | awk '{print $1}')"
cat > "$WEBROOT/update-vps.json" <<EOF
{
  "version": "$PWC_VER",
  "ipk_url": "$BASE_URL/luci-app-passwall-device_${PWC_VER}_all.ipk",
  "sha256": "$SHA",
  "published_at": "$(date -u +%F)",
  "notes": "passwall-editor mirror",
  "history": []
}
EOF

echo "deploy done"
find "$WEBROOT" -maxdepth 3 -type f | sort
