#!/bin/bash
# ============================================================
# ones20250/Openwrt-AX6600 定制版 Scripts/Packages.sh
# 适配机型：京东云雅典娜 AX6600 (RE-CS-02 / IPQ6010)
# 基于原仓库 main 分支修改，仅增强 PLUS 版插件，PURE 版保持纯净
# 新增：Argon 主题、解锁网易云灰色歌曲、DDNSTO、ZeroTier 等
# 注意：PPTP 已按要求移除
# ============================================================

# 安装和更新软件包
UPDATE_PACKAGE() {
  local PKG_NAME=$1
  local PKG_REPO=$2
  local PKG_BRANCH=$3
  local PKG_SPECIAL=$4
  local PKG_LIST=("$PKG_NAME" $5)
  local REPO_NAME=${PKG_REPO#*/}
  echo " "
  # 删除本地可能存在的不同名称的软件包
  for NAME in "${PKG_LIST[@]}"; do
    echo "Search directory: $NAME"
    local FOUND_DIRS
    FOUND_DIRS=$(find ../feeds/luci/ ../feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)
    if [ -n "$FOUND_DIRS" ]; then
      while read -r DIR; do
        rm -rf "$DIR"
        echo "Delete directory: $DIR"
      done <<< "$FOUND_DIRS"
    else
      echo "Not found directory: $NAME"
    fi
  done
  # 克隆 GitHub 仓库
  git clone --depth=1 --single-branch --branch "$PKG_BRANCH" "https://github.com/$PKG_REPO.git"
  local PKG_COMMIT
  PKG_COMMIT=$(git -C "$REPO_NAME" rev-parse --short HEAD 2>/dev/null || echo unknown)
  if [ -n "$GITHUB_WORKSPACE" ]; then
    echo "$PKG_NAME $PKG_REPO $PKG_BRANCH $PKG_COMMIT" >> "$GITHUB_WORKSPACE/package-versions.txt"
  fi
  # 处理克隆的仓库
  if [[ "$PKG_SPECIAL" == "pkg" ]]; then
    find "./$REPO_NAME"/*/ -maxdepth 3 -type d -iname "*$PKG_NAME*" -prune -exec cp -rf {} ./ \;
    rm -rf "./$REPO_NAME/"
  elif [[ "$PKG_SPECIAL" == "name" ]]; then
    mv -f "$REPO_NAME" "$PKG_NAME"
  fi
}

# ------------------------------------------------------------
# 原仓库 PLUS 版自带插件（保持不动）
# ------------------------------------------------------------
if [[ "${WRT_PROFILE^^}" == "PLUS" ]]; then
  # LuCI 入口随 "pkg" 通配一并提取，依赖包由 passwall_packages feed 提供
  UPDATE_PACKAGE "openclash" "vernesong/OpenClash" "master" "pkg"
  UPDATE_PACKAGE "passwall2" "Openwrt-Passwall/openwrt-passwall2" "main" "pkg"
  UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
  UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus luci-app-wolultra"

  # ----------------------------------------------------------
  # ↓↓↓ 本次新增插件（仅限 PLUS 版，PURE 版不受影响）↓↓↓
  # ----------------------------------------------------------

  # 1. Argon 主题（sbwml 维护版，适配 25.12 / 新 LuCI，仓库原注释项）
  UPDATE_PACKAGE "argon" "sbwml/luci-theme-argon" "openwrt-25.12"

  # 2. 解锁网易云灰色歌曲（golang 核心，避免 node 依赖；name 模式保留全部子包）
  UPDATE_PACKAGE "luci-app-unblockmusic" "maxlicheng/luci-app-unblockmusic" "master" "name"

  # 3. DDNSTO 内网穿透（pkg 模式同时提取 ddnsto 与 luci-app-ddnsto 两个目录）
  UPDATE_PACKAGE "ddnsto" "linkease/ddnsto-openwrt" "main" "pkg"

  # 4. ZeroTier —— 走官方源，无需克隆源码，只需在 .config 里勾选（见配置文件）

  # 5. 以下为上一轮清单中来自官方 feeds / 其他维护者的插件
  #    DNS 增强
  UPDATE_PACKAGE "mosdns" "sbwml/luci-app-mosdns" "v5" "" "v2dat"
  #    代理类（与 PassWall2/OpenClash 运行时互斥，只装不冲突，启用时只开一个）
  UPDATE_PACKAGE "homeproxy" "ones20250/homeproxy" "master"
  UPDATE_PACKAGE "nikki" "nikkinikki-org/OpenWrt-nikki" "main"
  #    下载 / 存储 / 文件管理
  UPDATE_PACKAGE "diskman" "lisaac/luci-app-diskman" "master"
  UPDATE_PACKAGE "openlist2" "sbwml/luci-app-openlist2" "main"
  UPDATE_PACKAGE "qbittorrent" "sbwml/luci-app-qbittorrent" "master" "" "qt6base qt6tools rblibtorrent"
  #    测速（含 homebox / speedtest 依赖）
  UPDATE_PACKAGE "netspeedtest" "sirpdboy/netspeedtest" "main" "" "homebox speedtest"

  # ----------------------------------------------------------
  # ↑↑↑ 新增插件结束 ↑↑↑
  # ----------------------------------------------------------
fi

# 更新软件包版本
UPDATE_VERSION() {
  local PKG_NAME=$1
  local PKG_MARK=${2:-false}
  local PKG_FILES=$(find ./ ../feeds/packages/ -maxdepth 3 -type f -wholename "*/$PKG_NAME/Makefile")
  if [ -z "$PKG_FILES" ]; then
    echo "$PKG_NAME not found!"
    return
  fi
  echo -e "\n$PKG_NAME version update has started!"
  for PKG_FILE in $PKG_FILES; do
    local PKG_REPO=$(grep -Po "PKG_SOURCE_URL:=https://.*github.com/\K[^/]+/[^/]+(?=.*)" $PKG_FILE)
    local PKG_TAG=$(curl -sL "https://api.github.com/repos/$PKG_REPO/releases" | jq -r "map(select(.prerelease == $PKG_MARK)) | first | .tag_name")
    local OLD_VER=$(grep -Po "PKG_VERSION:=\K.*" "$PKG_FILE")
    local OLD_URL=$(grep -Po "PKG_SOURCE_URL:=\K.*" "$PKG_FILE")
    local OLD_FILE=$(grep -Po "PKG_SOURCE:=\K.*" "$PKG_FILE")
    local OLD_HASH=$(grep -Po "PKG_HASH:=\K.*" "$PKG_FILE")
    local PKG_URL=$([[ "$OLD_URL" == *"releases"* ]] && echo "${OLD_URL%/}/$OLD_FILE" || echo "${OLD_URL%/}")
    local NEW_VER=$(echo $PKG_TAG | sed -E 's/[^0-9]+/\./g; s/^\.|\.$//g')
    local NEW_URL=$(echo $PKG_URL | sed "s/\$(PKG_VERSION)/$NEW_VER/g; s/\$(PKG_NAME)/$PKG_NAME/g")
    local NEW_HASH=$(curl -sL "$NEW_URL" | sha256sum | cut -d ' ' -f 1)
    echo "old version: $OLD_VER $OLD_HASH"
    if [[ "$NEW_VER" =~ ^[0-9].* ]] && dpkg --compare-versions "$OLD_VER" lt "$NEW_VER"; then
      sed -i "s/PKG_VERSION:=.*/PKG_VERSION:=$NEW_VER/g" "$PKG_FILE"
      sed -i "s/PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/g" "$PKG_FILE"
      echo "$PKG_FILE version has been updated!"
    else
      echo "$PKG_FILE version is already the latest!"
    fi
  done
}

#UPDATE_VERSION "软件包名" "测试版，true，可选，默认为否"
#UPDATE_VERSION "sing-box"
