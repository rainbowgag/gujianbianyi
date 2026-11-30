#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get install -y \
  build-essential git curl wget jq file python3 python3-pip python3-paramiko \
  unzip gawk gettext libncurses-dev libncurses5-dev zlib1g-dev libssl-dev \
  rsync gcc-multilib bison flex patch gzip bzip2 tar xz-utils libelf-dev \
  nginx

# 本项目会禁用 qosify 与 Ruby YJIT，因此 llvm/clang 不是必需，但安装以兼容部分 feed。
apt-get install -y clang llvm || true

echo "deps done"
