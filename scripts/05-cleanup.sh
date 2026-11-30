#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
WEBROOT="${FW_WEBROOT:-/var/www/openwrt-firmware}"
KEEP="${FW_KEEP:-3}"

clean_model() {
  local dir="$1"
  [ -d "$dir" ] || return 0
  local keep_files
  keep_files="$(find "$dir" -maxdepth 1 -type f -name 'kwrt-*.bin' -o -name 'kwrt-*.ubi' \
    | sort -V | tail -n "$KEEP" || true)"
  if [ -n "$keep_files" ]; then
    find "$dir" -maxdepth 1 -type f \( -name 'kwrt-*.bin' -o -name 'kwrt-*.ubi' \) \
      | while read -r f; do
          echo "$keep_files" | grep -qxF "$f" || rm -f "$f"
        done
  fi
}

clean_model "$WEBROOT/firmware/qualcommax-ipq807x/redmi_ax6"
clean_model "$WEBROOT/firmware/mediatek-filogic/jcg_q30-pro"

find "$BASE/logs" -type f -name '*.log' -mtime +14 -delete 2>/dev/null || true

if [ "${AGGRESSIVE:-0}" = "1" ]; then
  echo "aggressive build cache cleanup"
  rm -rf "$BASE/builds/ax6/openwrt-2512/build_dir" \
         "$BASE/builds/ax6/openwrt-2512/staging_dir" \
         "$BASE/builds/ax6/openwrt-2512/tmp" 2>/dev/null || true
  rm -rf "$BASE/repos/q30pro/openwrt/build_dir" \
         "$BASE/repos/q30pro/openwrt/staging_dir" \
         "$BASE/repos/q30pro/openwrt/tmp" 2>/dev/null || true
fi

echo "cleanup done"
