#!/bin/bash
set -euo pipefail

BASE_URL="${FW_BASE_URL:-http://3.flysub.org:25532}"

patch_files() {
  local target="$1"
  [ -e "$target" ] || return 0
  grep -rlE 'https?://(m\.yaml\.uk|1\.ylove\.cc|dl\.openwrt\.ai)' "$target" 2>/dev/null \
    | while read -r f; do
        sed -i \
          -e "s#https://dl.openwrt.ai/firmware#$BASE_URL/firmware#g" \
          -e "s#http://m.yaml.uk:25532#$BASE_URL#g" \
          -e "s#http://1.ylove.cc:25532#$BASE_URL#g" \
          -e "s#https://m.yaml.uk:25532#$BASE_URL#g" \
          -e "s#https://1.ylove.cc:25532#$BASE_URL#g" \
          "$f"
      done
}

for t in "$@"; do
  patch_files "$t"
done

echo "update urls patched to $BASE_URL"
