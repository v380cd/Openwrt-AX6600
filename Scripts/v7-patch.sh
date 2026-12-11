#!/bin/bash
# ==========================================================
# V8 固件首启初始化
# 由 Packages.sh 在 feeds 就绪后调用，工作目录必须是 wrt/ 源码根
# 全部组件保持上游最新版，不做任何版本回退
# 触发标记: capture-build-error-v2
# ==========================================================
set -u

[ -f "./Makefile" ] || { echo "FATAL: v7-patch.sh 必须在源码根目录执行"; exit 1; }

UCI_DEF="./package/base-files/files/etc/uci-defaults"
mkdir -p "$UCI_DEF"

echo "== V8-0. 修 jdcloud_re-cs-02 的镜像依赖 =="
# 上游 ipq60xx.mk 的 DEVICE_PACKAGES 里写死了 luci-i18n-athena-led-zh-cn，
# 但 luci-app-athena-led 的 po/ 下只有英文，没有 zh_Hans 的 .po，
# 这个语言包永远不会被生成，apk 组装镜像时必然报 "no such package"，
# 最终挂在 include/image.mk:385 的 target-dir 规则上。直接摘掉即可，
# 界面本身仍是英文的 luci-app-athena-led，功能不受影响。
IMG_MK="./target/linux/qualcommax/image/ipq60xx.mk"
if [ -f "$IMG_MK" ]; then
	if grep -q "luci-i18n-athena-led-zh-cn" "$IMG_MK"; then
		sed -i 's/[[:space:]]*luci-i18n-athena-led-zh-cn//g' "$IMG_MK"
		echo "已从 DEVICE_PACKAGES 移除 luci-i18n-athena-led-zh-cn"
	else
		echo "ipq60xx.mk 中已无该依赖，跳过"
	fi
else
	echo "FATAL: 找不到 $IMG_MK"
	exit 1
fi

echo "== V8-1. openssh 首启初始化 =="
# 出厂 sshd_config 是 22 端口 + PasswordAuthentication no（只认密钥），
# 22 已被 dropbear 占用，openssh 必须让开，否则两个服务抢端口谁都进不去。
# 2222 走 openssh（保活好），22 留 dropbear 作兜底。
cat << 'EOF_SSHD' > "$UCI_DEF/96-default-sshd"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
CFG=/etc/ssh/sshd_config
[ -s "$CFG" ] || exit 0
if grep -qE '^#?[[:space:]]*Port[[:space:]]+[0-9]+' "$CFG"; then
	sed -i -E 's/^#?[[:space:]]*Port[[:space:]]+[0-9]+/Port 2222/' "$CFG"
else
	echo 'Port 2222' >> "$CFG"
fi
sed -i 's/^PasswordAuthentication no/PasswordAuthentication yes/' "$CFG"
grep -q '^ClientAliveInterval' "$CFG" || echo 'ClientAliveInterval 30' >> "$CFG"
grep -q '^ClientAliveCountMax' "$CFG" || echo 'ClientAliveCountMax 3' >> "$CFG"
grep -q '^TCPKeepAlive' "$CFG" || echo 'TCPKeepAlive yes' >> "$CFG"
/etc/init.d/sshd enable 2>/dev/null
/etc/init.d/sshd restart 2>/dev/null
exit 0
EOF_SSHD
chmod +x "$UCI_DEF/96-default-sshd"

echo "== V8-2. 默认主题 carbon =="
# 仅在仍停留在 bootstrap 时改；保留配置升级不覆盖用户自己选过的主题
cat << 'EOF_THEME' > "$UCI_DEF/95-default-theme"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
[ -f /etc/config/luci ] || exit 0
CUR=$(uci -q get luci.main.mediaurlbase)
case "$CUR" in
	""|*/bootstrap)
		uci -q set luci.main.mediaurlbase='/luci-static/carbon'
		uci -q commit luci
		;;
esac
exit 0
EOF_THEME
chmod +x "$UCI_DEF/95-default-theme"

echo "== V8-3. athena-led 默认不点亮 =="
# 上游 athena_led.config 出厂就是 enabled '0'，init 的 start_service 读到 0 直接 return 1。
# 这里再兜一层：万一配置文件被 apk/opkg 升级逻辑换掉，首启也强制压回关闭。
cat << 'EOF_LEDOFF' > "$UCI_DEF/93-default-athena-led-off"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
if [ -f /etc/config/athena_led ]; then
	uci -q set athena_led.general.enabled='0'
	uci -q commit athena_led
fi
[ -x /etc/init.d/athena_led ] && /etc/init.d/athena_led stop 2>/dev/null
exit 0
EOF_LEDOFF
chmod +x "$UCI_DEF/93-default-athena-led-off"

echo "== V8 完成 =="
ls -1 "$UCI_DEF"/9*-default-* 2>/dev/null
exit 0