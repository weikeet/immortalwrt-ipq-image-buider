#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

#移除feeds中tailscale自带的init/config，避免与luci-app-tailscale在apk打包时产生文件冲突
TAILSCALE_FILE="$FEEDS_PATH/packages/net/tailscale/Makefile"
[ -d "$PACKAGE_PATH/luci-app-tailscale" ] && \
	FIX "tailscale" "$TAILSCALE_FILE" sed -i '/\/etc\/init\.d\/tailscale/d; /\/etc\/config\/tailscale/d' "$TAILSCALE_FILE"

#修改argon主题字体和颜色
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" "$ARGON_FILE"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#修改mini-diskmanager菜单位置
DISKMANAGER_FILE="$PACKAGE_PATH/luci-app-mini-diskmanager/luci-app-mini-diskmanager/root/usr/share/luci/menu.d/luci-app-mini-diskmanager.json"
FIX "mini-diskmanager" "$DISKMANAGER_FILE" sed -i "s/services/system/g" "$DISKMANAGER_FILE"

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

#补全honk核心与Doona面板的staging构建元数据（避免默认staging路径404）
FIX_HONK_STAGE() {
	local HONK_DIR="$1"
	local AUTH_ARGS=()
	[ -n "${GITHUB_TOKEN:-}" ] && AUTH_ARGS=(-H "Authorization: Bearer $GITHUB_TOKEN")

	local STAGE_TAG
	STAGE_TAG=$(curl -fsSL "${AUTH_ARGS[@]}" "https://api.github.com/repos/szwjp/luci-app-honk/releases?per_page=20" \
		| jq -r 'map(select(.tag_name | startswith("source-"))) | first | .tag_name // empty')
	[ -n "$STAGE_TAG" ] || STAGE_TAG="source-46227565264"

	local BASE_URL="https://github.com/szwjp/luci-app-honk/releases/download/$STAGE_TAG"
	curl -fsSL "$BASE_URL/generated-stage.mk" -o "$HONK_DIR/generated-stage.mk"
	curl -fsSL "$BASE_URL/generated-doona-stage.mk" -o "$HONK_DIR/generated-doona-stage.mk"
	grep -q '^PKG_SOURCE_URL:=' "$HONK_DIR/generated-stage.mk"
	grep -q '^DOONA_ARCHIVE:=' "$HONK_DIR/generated-doona-stage.mk"
	# OpenWrt download.pl 会自动在 URL 后拼接 /$(FILE)，移除 Makefile 中重复的 $(DOONA_ARCHIVE)
	sed -i 's|URL:=\$(DOONA_SOURCE_URL)/\$(DOONA_ARCHIVE)|URL:=$(DOONA_SOURCE_URL)/|' "$HONK_DIR/Makefile"
	# IPQ60XX 内核分区上限 6144k，改用外置 vmlinux-btf 替代内核内嵌 BTF，并兼容脚本检测
	sed -i 's|+@KERNEL_DEBUG_INFO_BTF|+vmlinux-btf|g' "$HONK_DIR/Makefile"
	for f in "$HONK_DIR/files/control.sh" "$HONK_DIR/files/update.sh"; do
		[ -f "$f" ] && sed -i 's#\[ -r /sys/kernel/btf/vmlinux \]#& || [ -r /usr/lib/debug/boot/vmlinux ]#g' "$f"
	done
}
HONK_DIR="$PACKAGE_PATH/luci-app-honk/honk"
FIX "honk-stage" "$HONK_DIR/Makefile" FIX_HONK_STAGE "$HONK_DIR"
