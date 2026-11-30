#!/bin/bash
set -euo pipefail

BASE="${FW_BUILDER:-/root/fw-builder}"
REPOS="$BASE/repos"
mkdir -p "$REPOS"

clone_or_update() {
  local name="$1" url="$2" branch="${3:-}"
  local dir="$REPOS/$name"
  if [ ! -d "$dir/.git" ]; then
    git clone --depth 1 ${branch:+-b "$branch"} "$url" "$dir"
  else
    git -C "$dir" fetch --depth 1 origin ${branch:+$branch} >/dev/null 2>&1 || true
    git -C "$dir" reset --hard FETCH_HEAD >/dev/null 2>&1 || true
  fi
}

clone_or_update ax6 https://github.com/rainbowgag/ax6.git
clone_or_update q30pro https://github.com/rainbowgag/q30pro.git
clone_or_update passwall-editor https://github.com/rainbowgag/passwall-editor.git

echo "sources updated"
