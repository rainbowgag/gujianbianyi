#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
REPOS="$BASE/repos"
QROOT="$BASE/builds/q30pro"
O="$QROOT/openwrt"
KWRT_BRANCH="${KWRT_BRANCH:-25.12}"
OPENWRT_BRANCH="${OPENWRT_BRANCH:-openwrt-25.12}"
JOBS="${JOBS:-4}"
VER="${VER:-$(date +%d.%m.%Y)}"
BASE_URL="${FW_BASE_URL:-http://3.flysub.org:25532}"
TS="$(date +%Y%m%d-%H%M%S)"
LOG="$BASE/logs/build-q30-$TS.log"
mkdir -p "$(dirname "$LOG")" "$BASE/artifacts/q30pro/$VER"
exec > >(tee -a "$LOG") 2>&1

echo "===== Q30 build start $TS ver=$VER ====="

mkdir -p "$QROOT"
if [ ! -d "$QROOT/.git" ]; then
  git clone --depth 1 https://github.com/rainbowgag/q30pro.git "$QROOT"
else
  git -C "$QROOT" fetch --depth 1 origin || true
  git -C "$QROOT" reset --hard FETCH_HEAD || true
fi

# q30pro 自身 .git 会让 Kwrt 编排层移动时冲突，移除后再让 build-kwrt.sh 落盘 Kwrt。
rm -rf "$QROOT/.git"

cd "$QROOT"
BUILD_ROOT="$QROOT" \
KWRT_BRANCH="$KWRT_BRANCH" \
OPENWRT_BRANCH="$OPENWRT_BRANCH" \
TARGET="mediatek_filogic" \
PREPARE_ONLY=1 \
bash "$QROOT/scripts/build-kwrt.sh"

cd "$O"

# 移除 OpenClash 与 openclash-editor
sed -i '/^CONFIG_PACKAGE_luci-app-openclash/d' .config
sed -i '/^CONFIG_PACKAGE_ruby-psych/d' .config
sed -i 's/^CONFIG_RUBY_ENABLE_YJIT=.*/CONFIG_RUBY_ENABLE_YJIT=n/' .config

cat >> .config <<EOF
CONFIG_TARGET_ALL_PROFILES=n
CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_jcg_q30-pro=y
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-app-argon-config=y
CONFIG_PACKAGE_luci-app-passwall=y
CONFIG_PACKAGE_luci-app-gpsysupgrade=y
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_uci-alwaysonline=y
CONFIG_PACKAGE_qosify=n
CONFIG_RUBY_ENABLE_YJIT=n
CONFIG_KERNEL_DEBUG_INFO_BTF=n
CONFIG_KERNEL_DEBUG_INFO_BTF_MODULES=n
CONFIG_KERNEL_MODULE_ALLOW_BTF_MISMATCH=n
EOF

# 设备显示为 Redmi AX6000
sed -i 's/model = "JCG Q30 PRO"/model = "Redmi AX6000"/' \
  target/linux/mediatek/dts/mt7981b-jcg-q30-pro.dts

# files 覆盖：清理 openclash-editor，加入 passwall-editor 与 gpsysupgrade 覆盖
mkdir -p files
rm -rf files/etc/openclash \
       files/usr/share/openclash-editor \
       files/usr/lib/lua/luci/controller/openclash_editor.lua \
       files/usr/lib/lua/luci/view/openclash_editor \
       files/www/luci-static/resources/openclash-editor \
       files/etc/uci-defaults/zz-openclash-editor \
       files/etc/init.d/openclash-editor-portal \
       files/etc/hotplug.d/iface/99-openclash-editor-portal 2>/dev/null || true

PWC="$REPOS/passwall-editor/passwall-device-control"
cp -a "$PWC/root/." files/
cp -p files/etc/config/passwall_device files/usr/share/passwall-device/default-config 2>/dev/null || true
chmod 755 files/etc/init.d/passwall-device files/usr/share/passwall-device/*.sh files/usr/share/passwall-device/app.lua 2>/dev/null || true
chmod 644 files/usr/lib/lua/luci/controller/passwall_device.lua files/usr/share/rpcd/acl.d/luci-app-passwall-device.json files/usr/share/passwall-device/VERSION 2>/dev/null || true

# 复用 AX6 的 gpsysupgrade 覆盖文件
mkdir -p files/usr/lib/lua/luci/model/cbi/gpsysupgrade files/usr/lib/lua/luci/view/gpsysupgrade
cp -rf "$REPOS/ax6/files/usr/lib/lua/luci/model/cbi/gpsysupgrade/." files/usr/lib/lua/luci/model/cbi/gpsysupgrade/
cp -rf "$REPOS/ax6/files/usr/lib/lua/luci/view/gpsysupgrade/." files/usr/lib/lua/luci/view/gpsysupgrade/

GP_DIR="$(find feeds/kiddin9 -maxdepth 1 -type d -name '*gpsysupgrade*' | head -1 || true)"
if [ -n "$GP_DIR" ]; then
  grep -rl 'https://dl.openwrt.ai/firmware' "$GP_DIR" 2>/dev/null | while read -r f; do
    sed -i "s#https://dl.openwrt.ai/firmware#$BASE_URL/firmware#g" "$f"
  done
fi
bash "$BASE/scripts/06-patch-update-urls.sh" files "$GP_DIR" || true

# 版本号
sed -i "s/^REVISION:=.*/REVISION:=${VER}/" include/version.mk
grep '^REVISION:' include/version.mk

make defconfig
grep -E '^CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_jcg_q30-pro=' .config
grep -E '^CONFIG_PACKAGE_(luci-app-passwall|luci-app-gpsysupgrade|luci-app-ttyd|luci-app-openclash)=' .config || true

export FORCE_UNSAFE_CONFIGURE=1
if ! nice -n 10 ionice -c2 -n7 make -j"$JOBS" GO_DEFAULT_VERSION=1.27; then
  echo "parallel make failed, fallback -j1 V=s"
  make -j1 V=s GO_DEFAULT_VERSION=1.27
fi

BIN_DIR="$O/bin/targets/mediatek/filogic"
OUT="$BASE/artifacts/q30pro/$VER"
cp -f "$BIN_DIR"/*jcg_q30-pro*squashfs-sysupgrade.bin "$OUT/" 2>/dev/null || true
cp -f "$BIN_DIR"/*jcg_q30-pro*factory.bin "$OUT/" 2>/dev/null || true
cp -f "$BIN_DIR/sha256sums" "$OUT/" 2>/dev/null || true

echo "===== Q30 build done ====="
ls -la "$OUT"
