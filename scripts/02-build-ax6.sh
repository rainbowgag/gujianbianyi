#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
REPOS="$BASE/repos"
BUILD_ROOT="$BASE/builds/ax6"
O="$BUILD_ROOT/openwrt"
KWRT_BRANCH="${KWRT_BRANCH:-25.12}"
OPENWRT_BRANCH="${OPENWRT_BRANCH:-openwrt-25.12}"
JOBS="${JOBS:-4}"
VER="${VER:-$(date +%d.%m.%Y)}"
BASE_URL="${FW_BASE_URL:-http://3.flysub.org:25532}"
TS="$(date +%Y%m%d-%H%M%S)"
LOG="$BASE/logs/build-ax6-$TS.log"
mkdir -p "$BUILD_ROOT" "$(dirname "$LOG")" "$BASE/artifacts/ax6/$VER"
exec > >(tee -a "$LOG") 2>&1

echo "===== AX6 build start $TS ver=$VER ====="

cd "$BUILD_ROOT"

# 1) Kwrt 编排层（devices/ 等）
if [ ! -d devices ]; then
  tmp="$(mktemp -d)"
  git clone --depth 1 -b "$KWRT_BRANCH" https://github.com/kiddin9/Kwrt.git "$tmp"
  shopt -s dotglob nullglob
  for item in "$tmp"/*; do
    base="$(basename "$item")"
    [ "$base" = ".git" ] && continue
    mv "$item" .
  done
  shopt -u dotglob nullglob
  rm -rf "$tmp"
fi

# 2) 上游 OpenWrt 源码
if [ ! -d openwrt/.git ]; then
  git clone --depth 1 -b "$OPENWRT_BRANCH" https://github.com/openwrt/openwrt.git openwrt
else
  git -C openwrt fetch --depth 1 origin "$OPENWRT_BRANCH" || true
  git -C openwrt reset --hard FETCH_HEAD || true
fi

# 3) 复制定制层
cp -rf devices/common/. openwrt/
cp -rf devices/qualcommax_ipq807x/. openwrt/
cp -rf devices openwrt/
cd openwrt

git_clone_path() {
  trap 'rm -rf "$tmpdir"' EXIT
  branch="$1" rurl="$2" mv="$3"
  [[ "$mv" != "mv" ]] && shift 2 || shift 3
  rootdir="$PWD"
  tmpdir="$(mktemp -d)" || exit 1
  if [ "${#branch}" -lt 10 ]; then
    git clone -b "$branch" --depth 1 --filter=blob:none --sparse "$rurl" "$tmpdir"
    cd "$tmpdir"
  else
    git clone --filter=blob:none --sparse "$rurl" "$tmpdir"
    cd "$tmpdir"
    git checkout "$branch"
  fi
  git sparse-checkout init --cone
  git sparse-checkout set "$@"
  [[ "$mv" != "mv" ]] && cp -rn ./* "$rootdir/" || mv -n "$@"/* "$rootdir/$@/"
  cd "$rootdir"
}
export -f git_clone_path

# 4) 通用定制（feeds 等）
chmod +x devices/common/diy.sh
REPO_TOKEN="${REPO_TOKEN:-}" /bin/bash devices/common/diy.sh

# 5) 合并 .config
cp -f devices/common/.config .config
if [ -f devices/qualcommax_ipq807x/.config ]; then
  echo >> .config
  cat devices/qualcommax_ipq807x/.config >> .config
fi

# 6) 目标级定制 + 自有 diy
if [ -f devices/qualcommax_ipq807x/diy.sh ]; then
  chmod +x devices/qualcommax_ipq807x/diy.sh
  /bin/bash devices/qualcommax_ipq807x/diy.sh || true
fi
cp -Rf ./diy/* ./ 2>/dev/null || true

# 7) 补丁
cp -rn devices/common/patches devices/qualcommax_ipq807x/ || true
find devices/qualcommax_ipq807x/patches -maxdepth 1 -type f -name '*.revert.patch' -print0 2>/dev/null \
  | sort -z | xargs -0 -r -n 1 sh -c "patch -d './' -R --no-backup-if-mismatch -p1 -F 1 -i \"\$0\""
find devices/qualcommax_ipq807x/patches -maxdepth 1 -type f -name '*.patch' ! -name '*.revert.patch' ! -name '*.bin.patch' -print0 2>/dev/null \
  | sort -z | xargs -0 -r -n 1 sh -c "patch -d './' --no-backup-if-mismatch -p1 -F 1 -i \"\$0\"" || true

# 8) AX6 项目定制
mkdir -p files
cp -rf "$REPOS/ax6/files/." files/

PWC="$REPOS/passwall-editor/passwall-device-control"
rm -rf files/usr/share/passwall-device \
       files/usr/lib/lua/luci/controller/passwall_device.lua \
       files/usr/lib/lua/luci/view/passwall_device \
       files/usr/share/rpcd/acl.d/luci-app-passwall-device.json \
       files/etc/config/passwall_device \
       files/etc/init.d/passwall-device 2>/dev/null || true
cp -a "$PWC/root/." files/
cp -p files/etc/config/passwall_device files/usr/share/passwall-device/default-config 2>/dev/null || true
chmod 755 files/etc/init.d/passwall-device files/usr/share/passwall-device/*.sh files/usr/share/passwall-device/app.lua 2>/dev/null || true
chmod 644 files/usr/lib/lua/luci/controller/passwall_device.lua files/usr/share/rpcd/acl.d/luci-app-passwall-device.json files/usr/share/passwall-device/VERSION 2>/dev/null || true

echo >> .config
cat "$REPOS/ax6/config/custom.config" >> .config

# 设备显示为 Redmi AX9000
sed -i 's/model = "Redmi AX6"/model = "Redmi AX9000"/' \
  target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq8071-ax6.dts

# gpsysupgrade feed 指向自有更新源
GP_DIR="$(find feeds/kiddin9 -maxdepth 1 -type d -name '*gpsysupgrade*' | head -1 || true)"
if [ -n "$GP_DIR" ]; then
  grep -rl 'https://dl.openwrt.ai/firmware' "$GP_DIR" 2>/dev/null | while read -r f; do
    sed -i "s#https://dl.openwrt.ai/firmware#$BASE_URL/firmware#g" "$f"
  done
fi
bash "$BASE/scripts/06-patch-update-urls.sh" files "$GP_DIR" || true

# 无线驱动瘦身
sed -n '/# Wireless Drivers/,/# end of Wireless Drivers/p' .config | sed -e 's/=m/=n/' >> .config
sed -i "s/\(kmod-qca.*\)=m/\1=n/" .config

# 版本号
sed -i "s/^REVISION:=.*/REVISION:=${VER}/" include/version.mk
grep '^REVISION:' include/version.mk

make defconfig
grep -E '^CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6=' .config
grep -E '^CONFIG_PACKAGE_(luci-app-passwall|luci-app-gpsysupgrade|luci-app-ttyd|sing-box|xray-core)=' .config

export FORCE_UNSAFE_CONFIGURE=1
if ! nice -n 10 ionice -c2 -n7 make -j"$JOBS" GO_DEFAULT_VERSION=1.27; then
  echo "parallel make failed, fallback -j1 V=s"
  make -j1 V=s GO_DEFAULT_VERSION=1.27
fi

BIN_DIR="$O/bin/targets/qualcommax/ipq807x"
OUT="$BASE/artifacts/ax6/$VER"
cp -f "$BIN_DIR"/*-squashfs-sysupgrade.bin "$OUT/" 2>/dev/null || true
cp -f "$BIN_DIR"/*-squashfs-factory.ubi "$OUT/" 2>/dev/null || true
cp -f "$BIN_DIR/sha256sums" "$OUT/" 2>/dev/null || true

echo "===== AX6 build done ====="
ls -la "$OUT"
