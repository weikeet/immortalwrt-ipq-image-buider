#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

UPLOAD_DIR="./upload"
BODY_FILE="./release-body.md"

WRT_CONFIG=${WRT_CONFIG:?WRT_CONFIG is required}
WRT_INFO=${WRT_INFO:?WRT_INFO is required}
WRT_BRANCH=${WRT_BRANCH:?WRT_BRANCH is required}
WRT_DATE=${WRT_DATE:?WRT_DATE is required}
WRT_TARGET=${WRT_TARGET:?WRT_TARGET is required}
WRT_SUBTARGET=${WRT_SUBTARGET:-unknown}
WRT_WIFI=${WRT_WIFI:-none}
WRT_REPO=${WRT_REPO:-}
WRT_HASH=${WRT_HASH:-}
WRT_NAME=${WRT_NAME:-OWRT}
WRT_THEME=${WRT_THEME:-vantage}
WRT_IP=${WRT_IP:-192.168.10.1}
WRT_PW=${WRT_PW:-无}
WRT_SSID=${WRT_SSID:-OWRT}
WRT_WORD=${WRT_WORD:-12345678}
WRT_PACKAGE=${WRT_PACKAGE:-}
WRT_TEST=${WRT_TEST:-false}

BRANCH_SAFE=${WRT_BRANCH//\//-}
RELEASE_TAG="${WRT_CONFIG}-${WRT_INFO}-${BRANCH_SAFE}-${WRT_DATE}"
REPO_URL=${WRT_REPO%.git}
SHORT_HASH=${WRT_HASH:0:7}

if [ "$WRT_TEST" = "true" ]; then
	RELEASE_TITLE="[配置测试] ${WRT_CONFIG} · ${WRT_INFO}/${BRANCH_SAFE} (${WRT_DATE})"
else
	RELEASE_TITLE="[${WRT_CONFIG}] ${WRT_NAME} · ${WRT_TARGET}/${WRT_SUBTARGET} (${WRT_DATE})"
fi

calc_sha256() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

format_bytes() {
	awk -v bytes="$1" 'BEGIN {
		split("B KiB MiB GiB", units, " ");
		u = 1;
		val = bytes + 0;
		while (val >= 1024 && u < 4) {
			val /= 1024;
			u++;
		}
		if (u == 1) printf "%d %s", val, units[u];
		else printf "%.2f %s", val, units[u];
	}'
}

split_firmware_name() {
	local base=$1
	local tail
	tail=$(awk -v s="$base" -v t="$WRT_TARGET" 'BEGIN {
		idx = index(tolower(s), tolower(t));
		if (idx > 0) print substr(s, idx);
	}')
	if [ -z "$tail" ]; then
		return 1
	fi

	if [[ "$tail" =~ ^(.*)\.((tar|img|vmdk|vhdx|qcow2|vdi|bin|itb)\.(gz|xz|zst|bz2)|[^.]+)$ ]]; then
		printf '%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
	else
		printf '%s\t%s\n' "$tail" ""
	fi
}

format_inline_code_list() {
	local out=""
	local item
	for item in "$@"; do
		[ -n "$item" ] || continue
		if [ -n "$out" ]; then
			out+=" · "
		fi
		out+="\`${item}\`"
	done
	printf '%s\n' "$out"
}

rm -rf "$UPLOAD_DIR"
mkdir -p "$UPLOAD_DIR"

CONFIG_ASSET="Config-${RELEASE_TAG}.txt"
cp -f ./.config "$UPLOAD_DIR/$CONFIG_ASSET"

KVER="none"
MANIFEST_ASSET=""
CHECKSUM_ASSET=""
THEMES=()
APPS=()
APP_ROWS=()
FIRMWARE_FILES=()

if [ "$WRT_TEST" != "true" ]; then
	MANIFEST_FILES=()
	if [ -d ./bin/targets ]; then
		while IFS= read -r -d '' file; do
			MANIFEST_FILES+=("$file")
		done < <(find ./bin/targets -type f -name '*.manifest' -print0)
	fi

	if [ "${#MANIFEST_FILES[@]}" -gt 0 ]; then
		MANIFEST_ASSET="Manifest-${RELEASE_TAG}.txt"
		LC_ALL=C sort -u "${MANIFEST_FILES[@]}" > "$UPLOAD_DIR/$MANIFEST_ASSET"

		KVER=$(awk -F ' - ' '$1 == "kernel" {
			v = $2;
			sub(/[~-].*/, "", v);
			if (v != "") print v;
		}' "$UPLOAD_DIR/$MANIFEST_ASSET" | LC_ALL=C sort -u | paste -sd ', ' -)
		[ -n "$KVER" ] || KVER="unknown"

		while IFS=$'\t' read -r pkg ver; do
			[ -n "$pkg" ] || continue
			case "$pkg" in
				luci-theme-*)
					THEMES+=("$pkg")
					APP_ROWS+=("${pkg}"$'\t'"${ver}")
					;;
				luci-app-*)
					APPS+=("$pkg")
					APP_ROWS+=("${pkg}"$'\t'"${ver}")
					;;
			esac
		done < <(awk -F ' - ' '$1 ~ /^luci-(app|theme)-/ {
			if (!seen[$1]++) print $1 "\t" $2;
		}' "$UPLOAD_DIR/$MANIFEST_ASSET" | LC_ALL=C sort -t $'\t' -k1,1)
	fi

	if [ -d ./bin/targets ]; then
		find ./bin/targets -type d -name 'packages' -prune -exec rm -rf {} +
		find ./bin/targets -type f \( \
			-iname '*.buildinfo' -o \
			-iname '*.json' -o \
			-iname 'sha256sums*' -o \
			-iname '*.manifest' \
		\) -delete

		while IFS= read -r -d '' file; do
			base=$(basename "$file")
			if parsed=$(split_firmware_name "$base"); then
				name=${parsed%%$'\t'*}
				ext=${parsed#*$'\t'}
				if [ -n "$ext" ]; then
					new_file="${name}-${WRT_INFO}-${BRANCH_SAFE}-${WRT_WIFI}-${WRT_DATE}.${ext}"
				else
					new_file="${name}-${WRT_INFO}-${BRANCH_SAFE}-${WRT_WIFI}-${WRT_DATE}"
				fi
			else
				new_file="$base"
			fi
			mv -f "$file" "$UPLOAD_DIR/$new_file"
			FIRMWARE_FILES+=("$new_file")
		done < <(find ./bin/targets -type f -print0)
	fi

	if [ "${#FIRMWARE_FILES[@]}" -gt 0 ]; then
		SORTED_FILES=()
		while IFS= read -r f; do
			[ -n "$f" ] || continue
			SORTED_FILES+=("$f")
		done < <(printf '%s\n' "${FIRMWARE_FILES[@]}" | LC_ALL=C sort)
		FIRMWARE_FILES=("${SORTED_FILES[@]}")

		CHECKSUM_ASSET="SHA256SUMS-${RELEASE_TAG}.txt"
		(
			cd "$UPLOAD_DIR"
			: > "$CHECKSUM_ASSET"
			for f in "${FIRMWARE_FILES[@]}"; do
				printf '%s  %s\n' "$(calc_sha256 "$f")" "$f" >> "$CHECKSUM_ASSET"
			done
		)
	fi
else
	while IFS= read -r pkg; do
		[ -n "$pkg" ] || continue
		THEMES+=("$pkg")
	done < <(sed -nE 's/^CONFIG_PACKAGE_(luci-theme-[^=]+)=y$/\1/p' ./.config | LC_ALL=C sort -u)

	while IFS= read -r pkg; do
		[ -n "$pkg" ] || continue
		APPS+=("$pkg")
	done < <(sed -nE 's/^CONFIG_PACKAGE_(luci-app-[^=]+)=y$/\1/p' ./.config | LC_ALL=C sort -u)
fi

ALL_PLUGINS=()
if [ "${#THEMES[@]}" -gt 0 ]; then
	ALL_PLUGINS+=("${THEMES[@]}")
fi
if [ "${#APPS[@]}" -gt 0 ]; then
	ALL_PLUGINS+=("${APPS[@]}")
fi

if [ "${#ALL_PLUGINS[@]}" -eq 0 ]; then
	WRT_LIST="none"
else
	WRT_LIST=$(printf '%s ' "${ALL_PLUGINS[@]}")
	WRT_LIST=${WRT_LIST% }
fi

if [ -n "${GITHUB_ENV:-}" ]; then
	{
		printf 'WRT_RELEASE_TAG=%s\n' "$RELEASE_TAG"
		printf 'WRT_RELEASE_TITLE=%s\n' "$RELEASE_TITLE"
		printf 'WRT_KVER=%s\n' "$KVER"
		printf 'WRT_LIST=%s\n' "$WRT_LIST"
	} >> "$GITHUB_ENV"
fi

if [ -n "$REPO_URL" ]; then
	SOURCE_DISPLAY="[${WRT_SOURCE:-$REPO_URL}](${REPO_URL}) (\`${WRT_BRANCH}\`)"
	if [ -n "$WRT_HASH" ]; then
		COMMIT_DISPLAY="[\`${SHORT_HASH}\`](${REPO_URL}/commit/${WRT_HASH})"
	else
		COMMIT_DISPLAY="-"
	fi
else
	SOURCE_DISPLAY="\`${WRT_SOURCE:-unknown}\` (\`${WRT_BRANCH}\`)"
	COMMIT_DISPLAY=${SHORT_HASH:-\-}
fi

case "$WRT_WIFI" in
	WIFI-YES) WIFI_SUPPORT="已启用 (\`WIFI-YES\`)" ;;
	WIFI-NO) WIFI_SUPPORT="已禁用 (\`WIFI-NO\`)" ;;
	*) WIFI_SUPPORT="随平台默认 (\`${WRT_WIFI}\`)" ;;
esac

{
	if [ "$WRT_TEST" = "true" ]; then
		cat <<'EOF'
> [!NOTE]
> **配置测试构建（`WRT_TEST=true`）**：本次运行仅验证配置合并、自定义脚本与 `make defconfig`，未编译固件，仅发布最终 `.config` 配置快照。

EOF
	elif [ "$WRT_WIFI" = "WIFI-NO" ]; then
		cat <<'EOF'
> [!IMPORTANT]
> **无 Wi-Fi 版本（`WIFI-NO`）**：已移除无线驱动与相关固件，仅保留有线与路由功能（Qualcommax 平台已切换 `-nowifi.dtsi` 释放内存）。下载前请确认文件名中的设备型号与刷机类型，刷机前建议校验 `SHA256SUMS`。

EOF
	else
		cat <<'EOF'
> [!TIP]
> 本次发布包含当前平台配置下的固件产物。下载前请核对文件名中的设备型号与镜像类型（如 `factory` 首次刷入 / `sysupgrade` 升级固件 / `combined` 磁盘镜像），刷机前建议校验 `SHA256SUMS`。

EOF
	fi

	cat <<EOF
### 构建信息

| 项目 | 内容 |
| :--- | :--- |
| 源码仓库 | ${SOURCE_DISPLAY} |
| 源码提交 | ${COMMIT_DISPLAY} |
| 构建配置 | \`${WRT_CONFIG}\` |
| 目标平台 | \`${WRT_TARGET}/${WRT_SUBTARGET}\` |
| Wi-Fi 支持 | ${WIFI_SUPPORT} |
EOF
	if [ "$WRT_TEST" != "true" ]; then
		printf '| 内核版本 | `%s` |\n' "$KVER"
	fi
	printf '| 编译时间 | `%s` (UTC+8) |\n' "$WRT_DATE"
	if [ -n "${GITHUB_SERVER_URL:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] && [ -n "${GITHUB_RUN_ID:-}" ]; then
		printf '| 构建日志 | [Actions #%s](%s/%s/actions/runs/%s) |\n' \
			"$GITHUB_RUN_ID" "$GITHUB_SERVER_URL" "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID"
	fi

	cat <<EOF

### 默认系统预设

| 参数 | 默认值 |
| :--- | :--- |
| 主机名 | \`${WRT_NAME}\` |
| 管理地址 | \`http://${WRT_IP}\` |
| 登录密码 | \`${WRT_PW}\` |
| 默认主题 | \`${WRT_THEME}\` |
EOF
	if [ "$WRT_WIFI" = "WIFI-NO" ]; then
		printf '| Wi-Fi 默认配置 | 已禁用（无无线驱动） |\n'
	else
		printf '| Wi-Fi 名称 | `%s` |\n' "$WRT_SSID"
		printf '| Wi-Fi 密码 | `%s` |\n' "$WRT_WORD"
	fi

	if [ -n "$WRT_PACKAGE" ]; then
		printf '\n### 手动追加配置 (`WRT_PACKAGE`)\n\n````ini\n%b\n````\n' "$WRT_PACKAGE"
	fi

	if [ "$WRT_TEST" != "true" ]; then
		printf '\n### 固件清单（共 %d 个文件）\n\n' "${#FIRMWARE_FILES[@]}"
		if [ "${#FIRMWARE_FILES[@]}" -eq 0 ]; then
			printf '_未在 `./bin/targets/` 中检测到固件产物。_\n'
		else
			if [ "${#FIRMWARE_FILES[@]}" -gt 12 ]; then
				printf '<details>\n<summary>展开查看全部 %d 个固件文件、大小与 SHA256</summary>\n\n' "${#FIRMWARE_FILES[@]}"
			fi
			printf '| 文件名 | 大小 | SHA256 |\n'
			printf '| :--- | ---: | :--- |\n'
			while IFS= read -r line; do
				sha=${line%%  *}
				f=${line#*  }
				size_bytes=$(wc -c < "$UPLOAD_DIR/$f")
				size_human=$(format_bytes "$size_bytes")
				printf '| `%s` | %s | `%s` |\n' "$f" "$size_human" "$sha"
			done < "$UPLOAD_DIR/$CHECKSUM_ASSET"
			if [ "${#FIRMWARE_FILES[@]}" -gt 12 ]; then
				printf '\n</details>\n'
			fi
		fi
	fi

	if [ "$WRT_TEST" = "true" ]; then
		printf '\n### 已选插件与主题（来自 `.config`）\n\n'
	else
		printf '\n### 预装插件与主题\n\n'
	fi

	if [ "${#THEMES[@]}" -gt 0 ]; then
		printf -- '- **主题 (%d)**：%s\n' "${#THEMES[@]}" "$(format_inline_code_list "${THEMES[@]}")"
	else
		printf -- '- **主题 (0)**：无\n'
	fi

	if [ "${#APPS[@]}" -gt 0 ]; then
		printf -- '- **插件 (%d)**：%s\n' "${#APPS[@]}" "$(format_inline_code_list "${APPS[@]}")"
	else
		printf -- '- **插件 (0)**：无\n'
	fi

	if [ "${#APP_ROWS[@]}" -gt 0 ]; then
		printf '\n<details>\n<summary>查看插件与主题精确版本（%d 项）</summary>\n\n' "${#APP_ROWS[@]}"
		printf '| 软件包 | 版本 |\n'
		printf '| :--- | :--- |\n'
		for row in "${APP_ROWS[@]}"; do
			pkg=${row%%$'\t'*}
			ver=${row#*$'\t'}
			printf '| `%s` | `%s` |\n' "$pkg" "$ver"
		done
		printf '\n</details>\n'
	fi

	printf '\n### 附加文件\n\n'
	printf -- '- `%s`：最终生效的 `.config` 配置快照\n' "$CONFIG_ASSET"
	if [ -n "$MANIFEST_ASSET" ]; then
		printf -- '- `%s`：去重后的全量软件包及版本清单\n' "$MANIFEST_ASSET"
	fi
	if [ -n "$CHECKSUM_ASSET" ]; then
		printf -- '- `%s`：固件 `SHA256` 校验和文件\n' "$CHECKSUM_ASSET"
	fi
} > "$BODY_FILE"
