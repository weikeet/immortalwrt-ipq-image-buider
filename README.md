# ImmortalWrt / OpenWrt 云编译工作流

基于 GitHub Actions 的 ImmortalWrt / OpenWrt 多平台固件自动化构建仓库。通过配置片段与定制脚本解耦硬件平台、内核模块、第三方插件与系统预设，实现开箱即用的云端编译与 Release 自动发布。

> 仓库本身不包含 OpenWrt 源码树；源码将在 CI 运行时动态克隆并应用定制补丁。开发者与 AI 助手协作约定请参阅 [AGENTS.md](./AGENTS.md)。

---

## 核心特性

- **多平台与 Wi-Fi 变体支持**：覆盖 Qualcomm IPQ（`qualcommax` / `qualcommbe`）、MediaTek Filogic、Airoha、Rockchip 与 x86_64 平台，针对部分平台提供有 Wi-Fi（`WIFI-YES`）与无 Wi-Fi（`WIFI-NO`，如高通自动替换 `-nowifi.dtsi`）独立构建变体。
- **可复用流水线与增量缓存**：所有构建入口统一调用 [`WRT-CORE.yml`](./.github/workflows/WRT-CORE.yml)，基于源码仓库、分支、目标架构与上游 Commit 哈希自动恢复并轮替 `ccache` 与 `staging_dir` 缓存。
- **CI 工具链编译加速**：自动复用 GitHub Actions runner 预装的 Go、Rust 与 LLVM BPF 工具链，关闭 host Python PGO，并按需裁剪 `i2c-tools` 的 Python SMBus 依赖，大幅缩短单次构建耗时。
- **可审计的构建报告**：每次构建（含失败场景）自动收集 `.config`、feeds 清单、编译耗时分析（`parallel-report.txt` / `serial-report.txt`）及工具链版本并上传为 `build-reports` artifact。
- **灵活的私有扩展**：支持通过 `Config/PRIVATE.txt`、`Scripts/PRIVATE.sh` 以及触发工作流时的 `PACKAGE` 参数按需追加或覆盖软件包配置。

---

## 支持平台与工作流

| 工作流 | 配置文件（`Config/*.txt`） | 目标平台（Target / Subtarget） | 说明 |
| :--- | :--- | :--- | :--- |
| [`QCA-ALL.yml`](./.github/workflows/QCA-ALL.yml) | `IPQ60XX-WIFI-YES`<br>`IPQ60XX-WIFI-NO` | `qualcommax/ipq60xx` | IPQ60XX 设备（含无 Wi-Fi 版，默认主机名/SSID：`MeekuWrt`） |
| [`QCB-ALL.yml`](./.github/workflows/QCB-ALL.yml) | `IPQ53XX`<br>`IPQ95XX` | `qualcommbe/ipq53xx`<br>`qualcommbe/ipq95xx` | 高通 Wi-Fi 7 平台设备 |
| [`AIROHA-ALL.yml`](./.github/workflows/AIROHA-ALL.yml) | `AIROHA-AN7581`<br>`AIROHA-AN7583` | `airoha/an7581`<br>`airoha/an7583` | 全设备 Profile（`CONFIG_TARGET_ALL_PROFILES=y`） |
| [`MTK-ALL.yml`](./.github/workflows/MTK-ALL.yml) | `MEDIATEK-WIFI-YES`<br>`MEDIATEK-WIFI-NO` | `mediatek/filogic` | 联发科 Filogic 设备（含无 Wi-Fi 版） |
| [`OWRT-ALL.yml`](./.github/workflows/OWRT-ALL.yml) | `ROCKCHIP`<br>`X86` | `rockchip/armv8`<br>`x86/64` | 瑞芯微 ARMv8 与 x86_64（含 GRUB / VMDK 镜像） |
| [`WRT-TEST.yml`](./.github/workflows/WRT-TEST.yml) | 上述全部 + `IPQ807X-WIFI-YES`<br>`IPQ807X-WIFI-NO`、`TEST` | 含 `qualcommax/ipq807x`、`qualcommax/ipq50xx` | 单配置测试/调试入口，默认仅生成并输出 `.config` |

### 维护工作流

- [`Auto-Clean.yml`](./.github/workflows/Auto-Clean.yml)：清理历史 Releases、Tags 与旧的 Workflow 运行记录（当前默认注释了 `schedule`，仅支持手动触发）。
- [`Cache-Clean.yml`](./.github/workflows/Cache-Clean.yml)：每周一北京时间 04:00（`cron: 0 20 * * 0`）自动清理全部 GitHub Actions 缓存，亦支持手动触发。

---

## 默认固件参数

| 参数 | 默认值 | 说明 |
| :--- | :--- | :--- |
| 管理地址（`WRT_IP`） | `192.168.10.1` | 路由器后台访问地址 |
| 登录密码（`WRT_PW`） | 无 | 首次登录无需密码（仅作为 Release 提示字段） |
| 主机名 / Wi-Fi 名称 | `MeekuWrt`（`QCA-ALL`）/ `OWRT`（其他） | 可在对应工作流 `with` 块中独立调整 `WRT_NAME` 与 `WRT_SSID` |
| Wi-Fi 密码（`WRT_WORD`） | `12345678` | 默认无线加密密钥 |
| 默认主题（`WRT_THEME`） | `vantage` | LuCI 界面默认使用简体中文 |
| 默认源码 | `VIKINGYFY/immortalwrt`（`owrt` 分支） | `WRT-TEST` 亦可选官方 `immortalwrt/immortalwrt` |

> 编译完成后，固件会重命名为 `<设备镜像名>-<源码标识>-<分支>-<WIFI状态>-<编译时间>.<后缀>` 并随对应 `.config` 快照一同发布至 GitHub Releases。

---

## 快速开始

### 1. 准备仓库权限

Fork 或基于本仓库创建仓库后，进入 GitHub 仓库的 **Settings → Actions → General → Workflow permissions**，确认启用 **Read and write permissions**（工作流已声明 `permissions: write-all`），以便自动创建 Release 与管理缓存。

### 2. 配置校验（推荐先执行）

在修改设备列表、插件或脚本后，建议先在 GitHub **Actions** 页面手动运行 **`WRT-TEST`**：

- 选择目标 `CONFIG`（如 `IPQ60XX-WIFI-YES`）
- 保持 `TEST` 为 `true`（仅运行配置合并、`Scripts/` 定制与 `make defconfig`，数分钟内完成）
- 构建完成后可在生成的 Release 中下载 `Config-*.txt` 检查最终生效的 `.config`。

### 3. 触发固件编译

- **手动单平台矩阵编译**：在 **Actions** 页面选择 `QCA-ALL`、`QCB-ALL`、`MTK-ALL`、`AIROHA-ALL` 或 `OWRT-ALL`，点击 **Run workflow**。
- **临时增删插件**：触发任意构建工作流时，可在 `PACKAGE` 输入框填入 Kconfig 行（例如 `CONFIG_PACKAGE_luci-app-xxx=y` 或 `=n`），多个条目请用 `\n` 分隔。
- **启用定时自动编译**（可选）：按需取消 [`Auto-Clean.yml`](./.github/workflows/Auto-Clean.yml) 中的 `schedule` 注释，以及目标工作流（如 `MTK-ALL.yml`、`OWRT-ALL.yml`）中的 `workflow_run` 注释。

---

## 目录结构

```text
.
├── .github/
│   ├── scripts/                 # CI 宿主机环境、Rust/Go/LLVM 工具链加速与构建报告脚本
│   └── workflows/               # GitHub Actions 工作流（WRT-CORE 核心编排及各平台矩阵）
├── Config/                      # OpenWrt Kconfig 配置片段
│   ├── GENERAL.txt              # 通用插件、内核模块、ccache 与多设备固件配置
│   ├── TEST.txt                 # 独立测试配置（不拼接 GENERAL.txt）
│   └── <PLATFORM>.txt           # 各平台设备列表与专属驱动配置
├── Scripts/                     # 在 ./wrt 内执行的 OpenWrt 源码定制脚本
│   ├── Packages.sh              # 拉取第三方主题/插件并清理 feeds 同名包冲突
│   ├── Handles.sh               # 带路径守卫（FIX）的源码与菜单修补
│   └── Settings.sh              # 注入系统信息、网络/Wi-Fi 预设及高通无 Wi-Fi DTS 替换
├── AGENTS.md                    # 架构说明与修改约定
└── LICENSE                      # MIT 许可证
```

---

## 自定义指南

- **增删设备或通用插件**：
  - 平台专属设备与无线驱动修改对应 `Config/<PLATFORM>.txt`（需保留头部的 `CONFIG_TARGET_<target>=y` 与 `CONFIG_TARGET_<target>_<subtarget>=y`）。
  - 跨平台通用软件包与内核模块修改 [`Config/GENERAL.txt`](./Config/GENERAL.txt)。
- **引入或替换第三方软件包**：
  - 在 [`Scripts/Packages.sh`](./Scripts/Packages.sh) 中调用 `UPDATE_PACKAGE "<包名>" "<owner/repo>" "<分支>" "[pkg]" "[冲突目录关键字]"`。
  - 若上游 `feeds/` 已存在同名包，务必通过第 5 个参数声明需要预先清理的包名关键字，避免编译冲突。
- **修补源码或调整默认设置**：
  - 插件源码/菜单微调请写入 [`Scripts/Handles.sh`](./Scripts/Handles.sh)，使用 `FIX` 守卫函数避免因包路径变化中断流程。
  - 系统默认 IP、主题、版本号标识等调整见 [`Scripts/Settings.sh`](./Scripts/Settings.sh)。
- **私有定制（不建议提交至公开仓库）**：
  - 私有脚本可放置于 `Scripts/PRIVATE.sh`（由 `Packages.sh` 自动 `source`）。
  - 私有 Kconfig 片段可放置于 `Config/PRIVATE.txt`（由 `Settings.sh` 自动追加到 `.config`）。

---

## 上游项目

- [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt)
- [VIKINGYFY/immortalwrt](https://github.com/VIKINGYFY/immortalwrt)
- [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI)
- [VIKINGYFY/packages](https://github.com/VIKINGYFY/packages)

## 许可证

本项目基于 [MIT License](./LICENSE) 开源。
