#!/bin/bash

#安装和更新软件包
UPDATE_PACKAGE() {
	local PKG_NAME=$1
	local PKG_REPO=$2
	local PKG_BRANCH=$3
	local PKG_SPECIAL=$4
	local PKG_LIST=("$PKG_NAME" $5)  # 第5个参数为自定义名称列表
	local REPO_NAME=${PKG_REPO#*/}

	echo " "

	# 删除本地可能存在的不同名称的软件包
	for NAME in "${PKG_LIST[@]}"; do
		# 查找匹配的目录
		echo "Search directory: $NAME"
		local FOUND_DIRS
		FOUND_DIRS=$(find ../feeds/luci/ ../feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)

		# 删除找到的目录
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

# 调用示例
# UPDATE_PACKAGE "OpenAppFilter" "destan19/OpenAppFilter" "master" "" "custom_name1 custom_name2"
# UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf" 这样会把原有的open-app-filter，luci-app-appfilter，oaf相关组件删除，不会出现coremark错误。

# UPDATE_PACKAGE "包名" "项目地址" "项目分支" "pkg/name，可选，pkg为从大杂烩中单独提取包名插件；name为重命名为包名"
#UPDATE_PACKAGE "argon" "sbwml/luci-theme-argon" "openwrt-25.12"
#UPDATE_PACKAGE "aurora" "ones20250/luci-theme-aurora" "master"
#UPDATE_PACKAGE "aurora-config" "ones20250/luci-app-aurora-config" "master"
#UPDATE_PACKAGE "kucat" "sirpdboy/luci-theme-kucat" "master"
#UPDATE_PACKAGE "kucat-config" "sirpdboy/luci-app-kucat-config" "master"

#UPDATE_PACKAGE "homeproxy" "ones20250/homeproxy" "master"
#UPDATE_PACKAGE "momo" "nikkinikki-org/OpenWrt-momo" "main"

# Nikki 代理：PURE/PLUS 均内置（替代 OpenClash / PassWall2）
UPDATE_PACKAGE "nikki" "nikkinikki-org/OpenWrt-nikki" "main"

# 主题：feed 里的版本落后（argon 只有 3.0.0），全部改成源码拉最新
# 目录名必须保持 luci-theme-xxx，luci.mk 用目录名推导包名，改名会编不出来
UPDATE_PACKAGE "luci-theme-carbon" "mrjoechen/luci-theme-carbon" "main" ""
UPDATE_PACKAGE "luci-theme-argon" "jerrykuku/luci-theme-argon" "master" ""

# homeproxy（sing-box 内核）：仓库根目录就是包本体 luci-app-homeproxy，
# clone 下来目录名是 homeproxy，必须重命名，否则包名会变成 homeproxy 而不是 luci-app-homeproxy
UPDATE_PACKAGE "luci-app-homeproxy" "ones20250/homeproxy" "master" "name"

# 雅典娜 LED 点阵屏（27x5）：源码编不出，官方 feed 也没有，只能用上游预编译的 aarch64 二进制。
# 仓库里 athena-led/（核心）与 luci-app-athena-led/（JS 界面）是两个包，pkg 模式会一并提取。
# 必须用 zcracker 这个源：unraveloop 仓库的 v2.5.0 从没发布过 asset，走那边直接 404。
UPDATE_PACKAGE "athena-led" "zcracker/JDC-AX6600-Athena-LED-Controller" "v2.5.0" "pkg"

# Nikki 地理数据放进构建覆盖层 files/，随固件打包，避免首启在线拉取失败
mkdir -p ../files/etc/nikki/run
for f in geosite.dat geoip.dat; do
	if ! curl -fsSL --retry 3 --connect-timeout 20 -o "../files/etc/nikki/run/$f" \
		"https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/$f"; then
		rm -f "../files/etc/nikki/run/$f"
		echo "WARN: $f 下载失败，固件将不含该地理数据"
	fi
done

if [[ "${WRT_PROFILE^^}" == "PLUS" ]]; then
	# LuCI 入口随 "pkg" 通配一并提取，依赖包（xray、sing-box、geodata 等）
	# 由 passwall_packages feed 提供，避免同名包双重定义。
	UPDATE_PACKAGE "openclash" "vernesong/OpenClash" "master" "pkg"
	#一代 PassWall 已由 PassWall2 取代，fork 者如需可取消注释，并同步启用 Config/GENERAL_AX6600_PLUS.txt 中对应配置段
	#UPDATE_PACKAGE "passwall" "Openwrt-Passwall/openwrt-passwall" "main" "pkg"
	UPDATE_PACKAGE "passwall2" "Openwrt-Passwall/openwrt-passwall2" "main" "pkg"
	# 分区扩容与网络唤醒：源码仅 PLUS 版拉取，PURE 纯净版不集成
	UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
	UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus luci-app-wolultra"
fi

#UPDATE_PACKAGE "mosdns" "sbwml/luci-app-mosdns" "v5" "" "v2dat"

#UPDATE_PACKAGE "luci-app-tailscale" "asvow/luci-app-tailscale" "main"

#UPDATE_PACKAGE "ddns-go" "sirpdboy/luci-app-ddns-go" "main"
#UPDATE_PACKAGE "diskman" "lisaac/luci-app-diskman" "master"
#UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
#UPDATE_PACKAGE "gecoosac" "laipeng668/luci-app-gecoosac" "main"
#UPDATE_PACKAGE "netspeedtest" "sirpdboy/netspeedtest" "main" "" "homebox speedtest"
#UPDATE_PACKAGE "openlist2" "sbwml/luci-app-openlist2" "main"
#UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
#UPDATE_PACKAGE "qbittorrent" "sbwml/luci-app-qbittorrent" "master" "" "qt6base qt6tools rblibtorrent"
#UPDATE_PACKAGE "qmodem" "FUjr/QModem" "main"
#UPDATE_PACKAGE "quickfile" "sbwml/luci-app-quickfile" "main"
#局域网唤醒
#UPDATE_PACKAGE "viking" "ones20250/packages" "main" "" "luci-app-timewol luci-app-wolplus luci-app-wolultra"
#UPDATE_PACKAGE "vnt" "lmq8267/luci-app-vnt" "main"
#雅典娜的led屏
#UPDATE_PACKAGE "athena-led" "unraveloop/JDC-AX6600-Athena-LED-Controller" "main"

#更新软件包版本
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
		echo "new version: $NEW_VER $NEW_HASH"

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

# ==========================================================
# V7 固件修正补丁（必须在 feeds 就绪之后、make defconfig 之前执行）
# 本文件的工作目录是 wrt/package/，补丁要求待在 wrt/ 源码根，所以先 cd ..
# ==========================================================
if [ -f "$GITHUB_WORKSPACE/Scripts/v7-patch.sh" ]; then
	( cd .. && bash "$GITHUB_WORKSPACE/Scripts/v7-patch.sh" ) || {
		echo "FATAL: v7-patch.sh 执行失败，终止编译"
		exit 1
	}
else
	echo "FATAL: 找不到 Scripts/v7-patch.sh"
	exit 1
fi
