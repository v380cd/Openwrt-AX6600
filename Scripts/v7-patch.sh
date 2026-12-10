#!/bin/bash
# ==========================================================
# V7 固件修正补丁
# 由 Packages.sh 在 feeds 就绪后调用，工作目录必须是 wrt/ 源码根
# 只做三件事：修 ttyd 的 ABI / 初始化 openssh / 把新服务的默认状态摆正
# ==========================================================
set -u

[ -f "./Makefile" ] || { echo "FATAL: v7-patch.sh 必须在源码根目录执行"; exit 1; }

echo "== V7-1. libwebsockets 回退 4.3.5（修 ttyd）=="
# ttyd 上游最新 tag 就是 1.7.7（2023 年），对 libwebsockets 5.x 的运行时行为不兼容：
# 进程能起、端口能监听，但 3 秒内 lws_context_destroy 自行退出，procd 记 running:false。
# immortalwrt packages 里的 libwebsockets 已到 5.1.0 且整个包目录只有一个 Makefile、不带任何 patch，
# 所以唯一确定可行的修法是把 lws 降回最后一个兼容版本 4.3.5。
# ttyd 是 libwebsockets-full 的唯一强依赖方，PURE 配置不含 mosquitto，降级没有连带影响。
LWS_MK="./feeds/packages/libs/libwebsockets/Makefile"
if [ -f "$LWS_MK" ]; then
	sed -i 's/^PKG_VERSION:=.*/PKG_VERSION:=4.3.5/' "$LWS_MK"
	sed -i 's/^PKG_HASH:=.*/PKG_HASH:=87f99ad32803ed325fceac5327aae1f5c1b417d54ee61ad36cffc8df5f5ab276/' "$LWS_MK"
	sed -i 's/ABI_VERSION:=23/ABI_VERSION:=20/' "$LWS_MK"
	# 4.3.5 没有 QUIC / HTTP3 角色，删掉这两个 5.x 才有的 cmake 开关
	sed -i '/LWS_ROLE_QUIC/d; /LWS_WITH_HTTP3/d' "$LWS_MK"
	# 4.3.5 是 2022 年的 C 代码，现在的 GCC 默认 C23，
	# implicit-function-declaration / int-conversion 这类老代码常见问题已经升级成 error，
	# 必须显式降级回 warning，否则整个包编不过。
	# 注意 sed 里不能直接写 "+="，+ 是正则量词；这里用 ".*" 兜住整行再整体替换。
	sed -i 's|^TARGET_CFLAGS.*-Wno-error=discarded-qualifiers.*$|TARGET_CFLAGS += -Wno-error=discarded-qualifiers -Wno-error=implicit-function-declaration -Wno-error=int-conversion -Wno-error=incompatible-pointer-types -Wno-error=return-mismatch|' "$LWS_MK"
	if grep -q '^PKG_VERSION:=4.3.5' "$LWS_MK"; then
		echo "   libwebsockets -> 4.3.5 OK"
	else
		echo "FATAL: libwebsockets 降级失败"; exit 1
	fi
else
	echo "FATAL: 找不到 $LWS_MK"; exit 1
fi

UCI_DEF="./package/base-files/files/etc/uci-defaults"
mkdir -p "$UCI_DEF"

echo "== V7-2. openssh 首启初始化 =="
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

echo "== V7-3. 默认主题 carbon =="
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

echo "== V7-4. homeproxy 默认禁用 =="
# homeproxy(sing-box) 和 Nikki(mihomo) 抢同一套 nftables tproxy 与 dnsmasq 上游，
# 同时启用必然互相覆盖规则。装好但保持关闭，要用自己去界面开，开之前先关 Nikki。
# 本版 sing-box 未编入，此脚本作为后续版本的前置保护保留。
cat << 'EOF_HPOFF' > "$UCI_DEF/94-default-homeproxy-off"
#!/bin/sh
[ -n "$IPKG_INSTROOT" ] && exit 1
if [ -x /etc/init.d/homeproxy ]; then
	/etc/init.d/homeproxy stop 2>/dev/null
	/etc/init.d/homeproxy disable 2>/dev/null
fi
rm -f /etc/rc.d/*homeproxy 2>/dev/null
exit 0
EOF_HPOFF
chmod +x "$UCI_DEF/94-default-homeproxy-off"

echo "== V7-5. athena-led 默认不点亮 =="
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

echo "== V7 patch 完成 =="
ls -1 "$UCI_DEF"/9*-default-* 2>/dev/null
exit 0