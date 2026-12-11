#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"

# ==========================================================
# 编译失败时就地补抓错误日志
# 本步骤带 always()，编译挂了也会执行；此时 bin/targets 下没有固件产出。
# 重跑一次 make -j1 V=s 从断点继续（只重编失败的那个包，通常几分钟），
# 把真实报错写到仓库根目录并推回 main，这样不需要登录 Actions 也能读到。
# ==========================================================
if ! find ./bin/targets -type f -name "*.bin" 2>/dev/null | grep -q .; then
	echo "=== 未产出固件，重跑 make 抓取真实错误 ==="
	set +e
	make -j1 V=s > /tmp/err-retry.log 2>&1
	RETRY_RC=$?
	set -e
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