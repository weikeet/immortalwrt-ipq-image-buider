# AGENTS.md

本文档为 AI 编程助手与维护者提供本仓库的架构概览、工作流逻辑、目录约定及修改规范。

## 1. 项目概览

本项目是一个基于 GitHub Actions 的 **ImmortalWrt / OpenWrt 云编译配置与自动化编排仓库**（仓库本身不包含 OpenWrt 源码树；源码在 CI 运行时动态克隆至 `./wrt`）。

- **目标源码**：支持 `VIKINGYFY/immortalwrt`（默认 `owrt` 分支）及官方 `immortalwrt/immortalwrt`。
- **支持平台**：Qualcomm IPQ（`qualcommax/ipq60xx`、`qualcommax/ipq807x`、`qualcommbe/ipq53xx`、`qualcommbe/ipq95xx`）、MediaTek（`mediatek/filogic`）、Airoha（`airoha/an7581`、`airoha/an7583`）、Rockchip（`rockchip/armv8`）、x86（`x86/64`）。
- **分支定制说明**：当前分支（`meeku`）在通用配置与平台矩阵上做了定制化调整（例如 `QCA-ALL.yml` 默认主机名与 SSID 为 `MeekuWrt`、`Auto-Clean.yml` 定时任务默认注释、`MTK-ALL.yml` 与 `OWRT-ALL.yml` 关闭了 `workflow_run` 自动跟随触发）。
- **许可证**：MIT（见 `LICENSE`）。

---

## 2. 目录结构与职责

```text
.
├── .gitattributes                  # 强制 *.txt 和 *.sh 使用 LF 行尾
├── .github/
│   ├── scripts/                    # CI 宿主环境、工具链优化与发布脚本（在 ./wrt 内执行）
│   │   ├── collect-build-reports.sh
│   │   ├── prepare-build-host.sh
│   │   ├── prepare-i2c-tools.sh
│   │   ├── prepare-release.sh
│   │   ├── prepare-rust.sh
│   │   └── rust-prebuilt.mk
│   └── workflows/                  # GitHub Actions 工作流编排
│       ├── WRT-CORE.yml            # 核心可复用编译流水线（workflow_call）
│       ├── WRT-TEST.yml            # 单配置手动测试/构建入口（支持仅输出 .config）
│       ├── QCA-ALL.yml             # IPQ60XX (WIFI-YES / WIFI-NO) 矩阵工作流
│       ├── QCB-ALL.yml             # IPQ53XX / IPQ95XX 矩阵工作流
│       ├── AIROHA-ALL.yml          # AIROHA AN7581 / AN7583 矩阵工作流
│       ├── MTK-ALL.yml             # MEDIATEK (WIFI-YES / WIFI-NO) 矩阵工作流
│       ├── OWRT-ALL.yml            # ROCKCHIP / X86 矩阵工作流
│       ├── Auto-Clean.yml          # 清理历史 Releases、Tags 与 Workflows
│       └── Cache-Clean.yml         # 清理全部 GitHub Actions 缓存
├── Config/                         # OpenWrt Kconfig 片段（*.txt）
│   ├── GENERAL.txt                 # 通用插件、内核模块、ccache/multi-profile 等基础配置
│   ├── TEST.txt                    # 独立测试配置（包含完整内联配置，不拼接 GENERAL.txt）
│   └── <PLATFORM>.txt              # 各硬件平台与设备配置
└── Scripts/                        # OpenWrt 源码定制脚本（在 ./wrt 内执行）
    ├── Packages.sh                 # 拉取/更新第三方插件与主题，替换 feeds 同名包
    ├── Handles.sh                  # 对 feeds 与插件执行带路径守卫的源码修补
    └── Settings.sh                 # 注入固件元数据、网络/Wi-Fi 默认值、DTS 无 Wi-Fi 调整
```

---

## 3. 核心架构与 CI 流水线 (`WRT-CORE.yml`)

所有固件构建工作流最终都通过 `uses: ./.github/workflows/WRT-CORE.yml` 调用统一核心流水线（运行环境 `ubuntu-latest`），关键阶段如下：

1. **环境初始化（Initialization Environment）**
   - 清理预装无关包并安装 OpenWrt 编译依赖；设置时区为 `Asia/Shanghai`。
   - 创建 `/mnt/build_wrt` 并软链接为 `$GITHUB_WORKSPACE/wrt`，用于放置源码与构建产物。
2. **参数解析（Initialization Values）**
   - 从 `./Config/$WRT_CONFIG.txt` 中通过正则提取：
     - `WRT_TARGET`：匹配 `^CONFIG_TARGET_\K[^=_]+(?=\=y)`
     - `WRT_SUBTARGET`：匹配 `^CONFIG_TARGET_${WRT_TARGET}_\K[^=_]+(?=\=y)`
   - 从 `WRT_CONFIG` 末尾提取 `WRT_WIFI`（`WIFI-YES`、`WIFI-NO` 或 `none`）。
   - 计算缓存前缀 `WRT_CACHE_PREFIX=wrt-<source>-<branch>-<target>-<subtarget>` 与北京时间 `WRT_DATE`。
3. **源码拉取与镜像过滤（Clone Code & Check Scripts）**
   - 浅克隆 `$WRT_REPO`（`$WRT_BRANCH`）到 `./wrt/`，记录 `WRT_HASH` 与 `WRT_CACHE_KEY`。
   - 若存在 `./scripts/projectsmirrors.json`，使用 `jq` 移除 `.cn/`、`tencent`、`aliyun` 国内镜像地址。
   - 对仓库内深度 `<= 3` 的 `*.txt` 与 `*.sh` 执行 `dos2unix` 和 `chmod +x`。
4. **缓存恢复（Restore & Prepare Build Cache）**（`WRT_TEST == false`）
   - 恢复 `./wrt/.ccache`、`./wrt/staging_dir/host*`、`./wrt/staging_dir/tool*`。
   - 若命中缓存，自动 `touch` 非 `target` 目录下的 `stamp` 文件并写入 `./wrt/tmp/.build`。
5. **Feeds 与包定制（Update Feeds & Custom Packages）**
   - 在 `./wrt/` 中执行 `./scripts/feeds update -a && ./scripts/feeds install -a`。
   - 依次执行：
     1. `$GITHUB_WORKSPACE/Scripts/Packages.sh`
     2. `$GITHUB_WORKSPACE/Scripts/Handles.sh`
     3. `$GITHUB_WORKSPACE/.github/scripts/prepare-i2c-tools.sh`
6. **配置生成与宿主工具链优化（Custom Settings）**
   - 拼接配置到 `./wrt/.config`：
     - 若 `WRT_CONFIG`（小写）包含 `test`，仅使用 `Config/$WRT_CONFIG.txt`。
     - 否则拼接 `Config/$WRT_CONFIG.txt` + `Config/GENERAL.txt`。
   - 执行 `$GITHUB_WORKSPACE/Scripts/Settings.sh`（同时处理可选 `PRIVATE.txt`、手动 `WRT_PACKAGE` 及高通 `WIFI-NO` DTS 替换）。
   - 执行 `$GITHUB_WORKSPACE/.github/scripts/prepare-build-host.sh`：
     - 使用 runner 系统 `go` 作为外部 bootstrap（禁用 `CONFIG_GOLANG_BUILD_BOOTSTRAP`）。
     - 禁用 host Python 编译的 `--enable-optimizations`（PGO），保持目标端 Python 参数不变。
     - 验证 runner LLVM BPF 工具链后启用 `CONFIG_BPF_TOOLCHAIN_HOST=y`。
   - 执行 `make defconfig -j$(nproc) && make clean -j$(nproc)`。
7. **Rust 预编译替换、下载与编译**（`WRT_TEST == false`）
   - 执行 `.github/scripts/prepare-rust.sh`：查询 feed 的 `RUSTC_TARGET_ARCH`，确保 `rustup` 安装对应 target，并通过 `ci-prebuilt.mk` 注入 `feeds/packages/lang/rust/Makefile`，复用 runner 预装 Rust 工具链替代源码 bootstrap。
   - 执行 `make download -j$(nproc)` 后运行 `make -j$(nproc)`（记录 `BUILD_TIME_LOG`；失败时回退 `make -j1 V=s`）。
8. **构建报告、缓存轮替与发布**
   - `always()` 执行 `collect-build-reports.sh` 并上传 `build-reports` artifact（保留 7 天）。
   - 非精确命中且构建成功时保存 `WRT_CACHE_KEY` 缓存；随后 `cache-rollover` job 删除同 `WRT_CACHE_PREFIX` 下的旧版本缓存。
   - 执行 `.github/scripts/prepare-release.sh`：导出 `Config-*.txt`、去重合并 `Manifest-*.txt`、按 `<NAME>-<WRT_INFO>-<WRT_BRANCH>-<WRT_WIFI>-<WRT_DATE>.<EXT>` 重命名固件、生成 `SHA256SUMS-*.txt` 并构建结构化 `release-body.md`，最终由 `softprops/action-gh-release@master` 发布 GitHub Release。

---

## 4. 模块细节与关键约束

### 4.1 `Config/*.txt` 配置规范

- **必须包含平台声明头**：除 `GENERAL.txt` 外，每个平台配置文件必须包含如下两行（不能缺少或改写格式），否则 `WRT-CORE.yml` 的 `grep -oP` 会提取失败：
  ```ini
  CONFIG_TARGET_<target>=y
  CONFIG_TARGET_<target>_<subtarget>=y
  ```
- **Wi-Fi 变体命名约定**：
  - `Settings.sh` 通过 `WRT_TARGET`（含 `QUALCOMMAX`）和 `WRT_WIFI == "WIFI-NO"` 触发 `ipq(6018|8074).dtsi` -> `ipq\1-nowifi.dtsi` 替换。
  - 因此高通无 Wi-Fi 配置名必须以 `-WIFI-NO` 结尾，且需同步禁用对应的 `ath11k` / `ath10k` 内核模块与固件包；联发科无 Wi-Fi 配置则通过 `CONFIG_TARGET_DEVICE_PACKAGES_...="-kmod-mt76 ..."` 移除无线包。
- **`GENERAL.txt` 与 `TEST.txt` 的差异**：
  - 所有非 `*test*` 配置都会在末尾追加 `GENERAL.txt`，随后由 `Settings.sh` 追加 `CONFIG_PACKAGE_luci=y`、`CONFIG_LUCI_LANG_zh_Hans=y`、主题配置及 `WRT_PACKAGE`。
  - 通用插件/内核模块调整优先修改 `Config/GENERAL.txt`；特定平台驱动/分区大小（如 `ROCKCHIP.txt`、`X86.txt` 的 `CONFIG_TARGET_KERNEL_PARTSIZE=128` 与 `CONFIG_TARGET_ROOTFS_PARTSIZE=1024`）写在对应平台文件中。
- **同步工作流选项**：新增、重命名或删除 `Config/*.txt`（非 `GENERAL`/`PRIVATE`/`TEST`）时，需同步更新：
  - `.github/workflows/WRT-TEST.yml` 中的 `inputs.CONFIG.options`。
  - 对应平台工作流（`QCA-ALL.yml`、`QCB-ALL.yml`、`AIROHA-ALL.yml`、`MTK-ALL.yml`、`OWRT-ALL.yml`）的 `strategy.matrix.CONFIG`。

### 4.2 `Scripts/` 脚本规范

- **执行上下文**：`Scripts/*.sh` 与 `.github/scripts/*.sh` 在 CI 中均以 `./wrt`（OpenWrt 源码根目录）为当前工作目录运行；引用本仓库自身文件必须使用 `$GITHUB_WORKSPACE/...`。
- **`Scripts/Packages.sh`**：
  - 使用 `UPDATE_PACKAGE "<包名>" "<owner/repo>" "<分支>" "[pkg]"` 添加或替换插件。
  - 当 feeds 中存在同名包或子依赖包会导致编译冲突（如 `sing-box`、`mosdns`/`v2dat`、`qbittorrent`/`qt6*` 等）时，**必须通过第 5 个参数**传入需从 `./feeds/luci/` 与 `./feeds/packages/` 中预删除的目录匹配关键字（空格分隔）。
  - 若目标仓库是多包集合，第 4 个参数传入 `"pkg"` 以提取匹配目录到 `./package`。
  - 支持在末尾自动加载可选私有脚本 `$GITHUB_WORKSPACE/Scripts/PRIVATE.sh`（不要将含私人配置的文件提交到公开仓库）。
- **`Scripts/Handles.sh`**：
  - 所有源码/Makefile/菜单修补**必须通过 `FIX <名称> <守卫文件或目录> <命令...>` 执行**，确保目标包不存在时直接跳过，避免因某款插件被移除而中断 CI。
- **`Scripts/Settings.sh`**：
  - 依赖工作流注入的环境变量：`WRT_THEME`、`WRT_NAME`、`WRT_SSID`、`WRT_WORD`、`WRT_IP`、`WRT_MARK`、`WRT_DATE`、`WRT_TARGET`、`WRT_WIFI`、`WRT_PACKAGE`。
  - 修改主题、默认 IP、Wi-Fi 默认参数或界面版本标识时，需确保替换正则兼容目标上游分支的文件路径与内容结构，并对非必选文件（如 `ROUTER_TOOL`、`WIFI_UC`）保留存在性判断。
  - 支持加载可选的 `$GITHUB_WORKSPACE/Config/PRIVATE.txt`。

### 4.3 `.github/scripts/` 工具链补丁说明

- 这些脚本直接对 `./wrt/feeds/packages/...` 下的上游 Makefile 打补丁并带有 `set -euo pipefail` 与断言校验（`grep -Fxq` / `test -x`）。
- 若上游 `feeds/packages` 更新了 `i2c-tools`、`python3` 或 `rust` 的 Makefile 结构，可能导致 `sed` 或校验失败；排查相关 CI 报错时应优先检查 `.github/scripts/` 中的匹配规则与上游 Makefile 是否一致。

---

## 5. 开发与验证指南

1. **格式规范**：
   - 所有 `.txt` 与 `.sh` 文件保持 LF（`\n`）行尾（受 `.gitattributes` 约束）与 UTF-8 编码。
   - 保持现有文件顶部的 `# SPDX-License-Identifier: MIT` 与版权注释。
2. **本地检查**（本仓库无本地 `./wrt` 源码树，无法直接执行 `make`）：
   - 对修改后的脚本执行 Bash 语法检查：
     ```bash
     bash -n Scripts/*.sh .github/scripts/*.sh
     ```
   - 若修改了 `Config/*.txt`，检查是否仍满足 `WRT-CORE.yml` 的 `WRT_TARGET` / `WRT_SUBTARGET` 提取规则，并核对工作流中的 `CONFIG` 列表。
3. **CI 验证流程**：
   - 修改配置、脚本或工作流后，优先在 GitHub Actions 手动运行 **`WRT-TEST`**，将 `TEST` 设为 `true` 快速验证 `Packages.sh`、`Handles.sh`、`Settings.sh`、`prepare-build-host.sh` 及 `make defconfig` 生成的 `.config`。
   - 确认 `.config` 符合预期后，再将 `TEST` 设为 `false` 或触发对应平台矩阵工作流执行完整固件编译。
   - 编译失败时，优先下载该次运行的 `build-reports-*` artifact，查看 `config.txt`、`host-toolchains.txt`、`rust-toolchain.txt`、`parallel-report.txt` 与 `serial-report.txt` 定位瓶颈或报错包。
