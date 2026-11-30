#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
PWC="$BASE/repos/passwall-editor/passwall-device-control"

cd "$PWC"
sh build-openwrt.sh

echo "pwc ipk built"
ls -la dist/
