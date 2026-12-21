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

#修改OpenClash内置内核为dev分支smart内核并内置LightGBM模型
patch_openclash_smart_core() {
	local MK_FILE=$1
	local TMP_FILE="${MK_FILE}.tmp"
	local RECIPE_FILE="${MK_FILE}.recipe.tmp"
	local INCLUDE_LINE='ifeq ($(CONFIG_LUCI_APP_OPENCLASH_INCLUDE_CORE),y)'
	local ANCHOR_LINE=$'\trm -f $(PKG_BUILD_DIR)/clash_meta.tar.gz $(PKG_BUILD_DIR)/clash'

	if ! grep -Fq 'core/master/meta/clash-' "$MK_FILE" && ! grep -Fq 'core/dev/smart/clash-' "$MK_FILE"; then
		echo "openclash core URL not found in $MK_FILE"
		return 1
	fi

	awk '{ gsub(/core\/master\/meta\/clash-/, "core/dev/smart/clash-"); print }' "$MK_FILE" > "$TMP_FILE" &&
		mv "$TMP_FILE" "$MK_FILE" || { rm -f "$TMP_FILE"; return 1; }

	if ! grep -Fq '$$$$CORE_ARCH' "$MK_FILE"; then
		awk '{ gsub(/\$\$CORE_ARCH/, "$$$$CORE_ARCH"); print }' "$MK_FILE" > "$TMP_FILE" &&
			mv "$TMP_FILE" "$MK_FILE" || { rm -f "$TMP_FILE"; return 1; }
	fi

	if ! grep -Fqx 'RSTRIP:=:' "$MK_FILE"; then
		grep -Fqx "$INCLUDE_LINE" "$MK_FILE" || { echo "include anchor not found in $MK_FILE"; return 1; }
		awk -v anchor="$INCLUDE_LINE" '{ print; if ($0 == anchor) print "RSTRIP:=:" }' "$MK_FILE" > "$TMP_FILE" &&
			mv "$TMP_FILE" "$MK_FILE" || { rm -f "$TMP_FILE"; return 1; }
	fi

	if ! grep -Fq 'LightGBM-Model/Model.bin' "$MK_FILE"; then
		grep -Fqx "$ANCHOR_LINE" "$MK_FILE" || { echo "compile anchor not found in $MK_FILE"; return 1; }
		cat <<'EOF' > "$RECIPE_FILE"
	curl -fSL --connect-timeout 30 --retry 3 \
		-o $(PKG_BUILD_DIR)/Model.bin \
		"https://github.com/vernesong/mihomo/releases/download/LightGBM-Model/Model.bin"
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/Model.bin $(PKG_BUILD_DIR)/root/etc/openclash/Model.bin
	rm -f $(PKG_BUILD_DIR)/Model.bin
	sed -i \
		-e "s/option release_branch '.*'/option release_branch 'dev'/" \
		-e "s/option smart_enable '.*'/option smart_enable '1'/" \
		$(PKG_BUILD_DIR)/root/etc/config/openclash
	if grep -q "option smart_enable_lgbm" $(PKG_BUILD_DIR)/root/etc/config/openclash; then \
		sed -i "s/option smart_enable_lgbm '.*'/option smart_enable_lgbm '1'/" $(PKG_BUILD_DIR)/root/etc/config/openclash; \
	else \
		awk '{ print } /option smart_enable '\''1'\''/ { print "\toption smart_enable_lgbm '\''1'\''" }' \
			$(PKG_BUILD_DIR)/root/etc/config/openclash > $(PKG_BUILD_DIR)/root/etc/config/openclash.tmp && \
		mv $(PKG_BUILD_DIR)/root/etc/config/openclash.tmp $(PKG_BUILD_DIR)/root/etc/config/openclash; \
	fi
EOF
		awk -v anchor="$ANCHOR_LINE" -v rfile="$RECIPE_FILE" '
			{
				print
				if ($0 == anchor) {
					while ((getline line < rfile) > 0) print line
					close(rfile)
				}
			}
		' "$MK_FILE" > "$TMP_FILE" &&
			mv "$TMP_FILE" "$MK_FILE" || { rm -f "$TMP_FILE" "$RECIPE_FILE"; return 1; }
		rm -f "$RECIPE_FILE"
	fi

	grep -Fq 'if [ -z "$$$$CORE_ARCH" ]' "$MK_FILE" &&
		grep -Fq 'core/dev/smart/clash-$$$$CORE_ARCH.tar.gz' "$MK_FILE" &&
		grep -Fqx 'RSTRIP:=:' "$MK_FILE" &&
		grep -Fq 'LightGBM-Model/Model.bin' "$MK_FILE"
}

OPENCLASH_MAKEFILE="$PACKAGE_PATH/luci-app-openclash/Makefile"
FIX "openclash-smart-core" "$OPENCLASH_MAKEFILE" patch_openclash_smart_core "$OPENCLASH_MAKEFILE"
