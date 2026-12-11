#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"

# ==========================================================
# 复核编译结果并补抓错误日志
# 本步骤带 always()，编译挂了也会执行。
# 不能用「bin/targets 下有没有 .bin」来判定成败 —— 失败时 kernel/uboot 之类的
# 中间 .bin 照样存在，会误判成成功直接跳过。
# 改成无条件跑一次 make -j1 V=s：成功时全部 up-to-date，秒级返回 0；
# 失败时从断点继续，几分钟内复现真实报错，再写文件推回仓库。
# ==========================================================
echo "=== 复核编译结果（成功时空操作）==="
set +e
make -j1 V=s > /tmp/err-retry.log 2>&1
RETRY_RC=$?
set -e
echo "=== retry make rc=$RETRY_RC ==="
if [ "$RETRY_RC" -ne 0 ]; then
	{
		echo "### retry make rc=$RETRY_RC"
		echo ""
		echo "### grep Error"
		grep -nE "Error [0-9]|error:|No rule to make target|undefined reference|cannot find -l|fatal error:|recipe for target" /tmp/err-retry.log | tail -n 200
		echo ""
		echo "### tail 900"
		tail -n 900 /tmp/err-retry.log
	} > "$GITHUB_WORKSPACE/ci-errors-error.log" 2>&1 || true
	echo "=== 错误日志已生成: $(wc -l < "$GITHUB_WORKSPACE/ci-errors-error.log" 2>/dev/null || echo 0) 行 ==="

	set +e
	(
		cd "$GITHUB_WORKSPACE"
		git config user.name "ci-bot"
		git config user.email "ci-bot@users.noreply.github.com"
		git add -f ci-errors-error.log
		git commit -m "ci: build error [skip ci]"
		git push origin HEAD:main
	) || echo "::warning::错误日志推送失败"
	set -e
fi

git rev-parse HEAD > "$REPORT_DIR/source-commit.txt"
if [ -f .config ]; then
	cp .config "$REPORT_DIR/config.txt"
fi
./scripts/feeds list -fs > "$REPORT_DIR/feeds.buildinfo"

REPORT_PATHS=$(make --no-print-directory -s -f - TOPDIR="$PWD" ci-report-paths <<'MAKE'
include $(TOPDIR)/rules.mk
.PHONY: ci-report-paths
ci-report-paths:
	@printf '%s\n' '$(STAGING_DIR)/host/bin' '$(if $(call qstrip,$(CONFIG_CCACHE_DIR)),$(call qstrip,$(CONFIG_CCACHE_DIR)),$(TOPDIR)/.ccache)'
MAKE
)
RUST_BIN=${REPORT_PATHS%%$'\n'*}
CCACHE_DIR=${REPORT_PATHS#*$'\n'}
export CCACHE_DIR

for TIME_LOG in "$REPORT_DIR"/*.tsv; do
	[ -f "$TIME_LOG" ] || continue
	if [ -f ./scripts/build-time-report.pl ]; then
		./scripts/build-time-report.pl -n 30 "$TIME_LOG" > "${TIME_LOG%.tsv}-report.txt" ||
			echo "Build time report unavailable for $TIME_LOG; raw events retained"
	fi
done

if [ -x ./staging_dir/host/bin/ccache ]; then
	./staging_dir/host/bin/ccache -s > "$REPORT_DIR/ccache.txt"
fi

if [ -x "$RUST_BIN/rustc" ]; then
	{
		readlink -f "$RUST_BIN/rustc"
		"$RUST_BIN/rustc" -vV
		"$RUST_BIN/cargo" --version
	} > "$REPORT_DIR/rust-after-build.txt"
fi

for GO_BIN in ./staging_dir/hostpkg/bin/go1.*; do
	[ -x "$GO_BIN" ] || continue
	readlink -f "$GO_BIN"
	"$GO_BIN" version
done > "$REPORT_DIR/go-after-build.txt"

if [ -x ./staging_dir/hostpkg/bin/python3 ]; then
	./staging_dir/hostpkg/bin/python3 -c \
		'import sys, sysconfig; print(sys.executable); print(sys.version); print(sysconfig.get_config_var("CONFIG_ARGS"))' \
		> "$REPORT_DIR/python-after-build.txt"
fi