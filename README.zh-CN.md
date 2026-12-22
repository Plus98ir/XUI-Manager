<p align="center">
  <img src="assets/icon/icon.png" width="96" alt="XUI Manager icon">
</p>

<h1 align="center">XUI Manager</h1>

<p align="center"><a href="https://hits.sh/github.com/Plus98ir/XUI-Manager/"><img src="https://hits.sh/github.com/Plus98ir/XUI-Manager.svg?style=for-the-badge&label=views&color=2563eb" alt="Views"></a> <a href="https://corenetbase.com/#support"><img src="https://img.shields.io/badge/support-buy%20me%20a%20coffee-e11d2a?style=for-the-badge&logo=buymeacoffee&logoColor=white" alt="Support"></a></p>

<div align="center">

[<img src="https://flagcdn.com/w40/us.png" width="20" alt=""> &nbsp;**English**](README.md) &nbsp;&nbsp;|&nbsp;&nbsp; [<img src="https://flagcdn.com/w40/ir.png" width="20" alt=""> &nbsp;**فارسی**](README.fa.md) &nbsp;&nbsp;|&nbsp;&nbsp; [<img src="https://flagcdn.com/w40/cn.png" width="20" alt=""> &nbsp;**简体中文**](README.zh-CN.md)

</div>

<details>
<summary><b>☕ Support · 赞助支持</b> — USDT (TRC20) / TRX</summary>
<br>
<p align="center"><img src="https://raw.githubusercontent.com/Plus98ir/.github/main/tron-qr.png" width="200" alt="TRON address QR"></p>

```
TA53aFyGNfSAcrCaJi9QmA9x5W47nPJcf7
```

> [!WARNING]
> **仅限 TRON 网络 (TRC20)。** 从 ERC20 / BEP20 网络转账将导致资产丢失。

</details>

<p align="center">
  在 Android 手机上管理 <b>3X-UI</b>、<b>Alireza X-UI</b> 和 <b>Marzban</b> 面板。
</p>

<p align="center">
  <a href="https://github.com/Plus98ir/XUI-Manager/releases/latest"><b>⬇️ 下载 APK</b></a> ·
  <a href="https://plus98ir.github.io/XUI-Manager/"><b>🌐 官网</b></a>
</p>

<p align="center">
  <img src="docs/screenshots/home-aurora-fa.webp" width="30%" alt="Home, Aurora style (Farsi)">
  <img src="docs/screenshots/home-frost-en.webp" width="30%" alt="Home, Frost style (English)">
  <img src="docs/screenshots/users-en.webp" width="30%" alt="Users">
</p>

一款采用玻璃拟态设计的原生 Android 应用，直接通过面板 API 进行管理，无需在服务器上安装任何额外组件：安装应用、添加面板地址并登录即可使用。如果你更习惯面板原本的网页界面，也可以将任意面板作为内置 Web 面板打开——就像面板自己的 PWA，但所有服务器都集中在一个应用里。

### 功能特性
从 1.2 版本起，3X-UI 3.x 面板中的所有操作均已集成到应用内，并采用全新的玻璃拟态设计。

- **多面板管理：** 支持 3X-UI（经典版及 3.x，支持密码或 API 令牌）、Alireza X-UI 和 Marzban。最多支持 20 个面板，一键切换。
- **实时服务器状态：** CPU、内存、磁盘和网络流量图表、历史记录、面板日志与访问日志、备份与还原、版本与 geo 文件管理，支持重启 Xray 或面板。
- **用户与分组：** 统一表格视图，支持搜索、排序与筛选；支持批量续期、重置流量与删除；查看 IP 与设备、用量历史、导入与导出、二维码、订阅与配置链接。在 3.x 上支持单用户多入站，以及将整个分组绑定到入站。
- **入站管理：** 支持面板提供的所有协议（VLESS、VMess、Trojan、Shadowsocks、Hysteria2、TUIC、WireGuard、AmneziaWG、MTProto、Mixed、HTTP、Tunnel、TUN）以及 Reality 与 TLS。支持克隆、导入与导出、批量操作、订阅排序、Reality 目标监测与扫描、将入站迁移至其他服务器，以及查看每个入站的实时速率。
- **完整 Xray 配置：** 出站（支持从分享链接导入或 Direct/Block/WARP/SOCKS/HTTP）、带规则导入导出的路由管理、负载均衡器、DNS、WARP、NordVPN、PIA、出站订阅与路由测试工具。
- **主机与节点：** 管理订阅主机、面板节点（查看各服务器状态与负载）以及订阅负载均衡器。
- **安全设置：** 修改面板用户名和密码、带二维码的双步验证登录（应用内置验证码生成）、API 令牌管理。
- **全部面板设置：** 涵盖所有设置分组并支持搜索，包括 Telegram、邮件、Discord、微信、Happ 和 Incy，每个机器人和邮件服务器均提供测试按钮。内置原始 Xray 配置 JSON 编辑器。
- **Web 面板：** 在应用内直接打开任意面板自己的网页并自动登录，如同面板的 PWA，但一个应用即可管理所有服务器。可为每个面板单独设置默认打开视图。
- **外观与语言：** 三种玻璃风格（Glass、Aurora、Frost），均支持浅色与深色模式。支持波斯语（含 RTL）、英语和简体中文界面，并支持应用内更新。

### 应用截图
| 入站 | 入站操作 | Xray |
|---|---|---|
| <img src="docs/screenshots/inbounds-fa.webp" width="240"> | <img src="docs/screenshots/inbound-actions-en.webp" width="240"> | <img src="docs/screenshots/xray-fa.webp" width="240"> |
| **出站** | **路由** | **节点** |
| <img src="docs/screenshots/outbounds-en.webp" width="240"> | <img src="docs/screenshots/routing-fa.webp" width="240"> | <img src="docs/screenshots/nodes-en.webp" width="240"> |
| **更多** | **面板设置** | **服务器状态** |
| <img src="docs/screenshots/more-fa.webp" width="240"> | <img src="docs/screenshots/panel-settings-en.webp" width="240"> | <img src="docs/screenshots/status-fa.webp" width="240"> |
| **用户** | **外观风格** | **面板列表** |
| <img src="docs/screenshots/user-detail-fa.webp" width="240"> | <img src="docs/screenshots/styles-fa.webp" width="240"> | <img src="docs/screenshots/panels-fa.webp" width="240"> |

### 安装方法
1. 前往 [Releases](https://github.com/Plus98ir/XUI-Manager/releases/latest) 下载 APK：
   - `xui-manager-arm64-v8a-release.apk`：适用于近几年的绝大多数 Android 手机。
   - `xui-manager-universal.apk`：通用版本，适用于所有设备（文件体积稍大）。
   - `xui-manager-v1.2.2-build5.apk`：与 universal 相同，文件名中包含版本号。
2. 在手机上打开 APK 文件，并允许从此来源安装应用。
3. **为什么 Google 会提示扫描应用？** 因为本应用并非从 Google Play 安装，Google 尚未收录，因此会在安装前提示检查。所有在 Play 商店外发布的应用都会出现此提示。你可以自由选择：点击 **扫描应用** 即可由 Google 自行检查并显示结果。本应用代码在本仓库完全开源，APK 由 GitHub Actions 直接从源码构建。

新版本可直接覆盖安装，已添加的面板数据不会丢失。

### 添加面板
- **3X-UI / Alireza X-UI：** 输入包含密钥路径在内的完整面板地址（例如 `https://panel.example.com:2053/secretpath`），然后填写用户名和密码。在 3X-UI 3.x 上也可以使用 API 令牌替代。
- **Marzban：** 输入管理后台地址，然后填写管理员用户名和密码，或使用访问令牌。

### 隐私说明
面板地址与登录凭据仅保存在你自己的手机本地（Android 加密存储）。应用仅与你自行添加的面板通信，不含任何统计分析或第三方服务器。

### 从源码构建
`android/` 目录会在构建过程中自动生成，详情参见 [`.github/workflows/build.yml`](.github/workflows/build.yml)：
```bash
flutter create --platforms=android --org com.plus98 --project-name xui_manager .
python3 tool/patch_android.py
flutter pub get
dart run flutter_launcher_icons
flutter build apk --release
```
