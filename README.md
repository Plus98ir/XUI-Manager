<p align="center">
  <img src="assets/icon/icon.png" width="96" alt="XUI Manager icon">
</p>

<h1 align="center">XUI Manager</h1>

<p align="center"><a href="https://hits.sh/github.com/Plus98ir/XUI-Manager/"><img src="https://hits.sh/github.com/Plus98ir/XUI-Manager.svg?style=for-the-badge&label=views&color=2563eb" alt="Views"></a> <a href="https://corenetbase.com/#support"><img src="https://img.shields.io/badge/support-buy%20me%20a%20coffee-e11d2a?style=for-the-badge&logo=buymeacoffee&logoColor=white" alt="Support"></a></p>

<div align="center">

[<img src="https://flagcdn.com/w40/us.png" width="20" alt=""> &nbsp;**English**](README.md) &nbsp;&nbsp;|&nbsp;&nbsp; [<img src="https://flagcdn.com/w40/ir.png" width="20" alt=""> &nbsp;**فارسی**](README.fa.md) &nbsp;&nbsp;|&nbsp;&nbsp; [<img src="https://flagcdn.com/w40/cn.png" width="20" alt=""> &nbsp;**简体中文**](README.zh-CN.md)

</div>

<details>
<summary><b>☕ Support · حمایت</b> — USDT (TRC20) / TRX</summary>
<br>
<p align="center"><img src="https://raw.githubusercontent.com/Plus98ir/.github/main/tron-qr.png" width="200" alt="TRON address QR"></p>

```
TA53aFyGNfSAcrCaJi9QmA9x5W47nPJcf7
```

> [!WARNING]
> **TRON network only.** Sending from ERC20 / BEP20 will lose the funds.<br>
> **فقط شبکه‌ی TRON.** ارسال از ERC20 یا BEP20 پول را از بین می‌برد.

</details>

<p align="center">
  Manage <b>3X-UI</b>, <b>Alireza X-UI</b> and <b>Marzban</b> panels from your Android phone.<br>
  مدیریت پنل‌های <b>3X-UI</b>، <b>علیرضا X-UI</b> و <b>مرزبان</b> از روی گوشی اندروید.
</p>

<p align="center">
  <a href="https://github.com/Plus98ir/XUI-Manager/releases/latest"><b>⬇️ Download APK / دانلود</b></a> ·
  <a href="https://plus98ir.github.io/XUI-Manager/"><b>🌐 Website / سایت</b></a>
</p>

<p align="center">
  <img src="docs/screenshots/home-aurora-fa.webp" width="30%" alt="Home, Aurora style (Farsi)">
  <img src="docs/screenshots/home-frost-en.webp" width="30%" alt="Home, Frost style (English)">
  <img src="docs/screenshots/home-aurora-zh.webp" width="30%" alt="Home, Aurora style (Simplified Chinese)">
</p>

A native Android app with a glass design that talks to your panel's API. Nothing to install on the server: install the app, add your panel's address and log in. Want the panel's own page instead? Each panel can also open as a built-in web panel, like the panel's PWA, but with all your servers in one app.

### Features
Since 1.2, everything you can do in a 3X-UI 3.x panel is in the app too, in a new glass design.

- **Panels:** 3X-UI (classic and 3.x, password or API token), Alireza X-UI and Marzban. Up to 20 panels, with a one-tap switcher.
- **Live server status:** CPU, RAM, disk and network charts, history, panel and access logs, backup and restore, versions and geo files. Restart Xray or the panel.
- **Users and groups:** one table with search, sort and filters; bulk extend, reset and delete; IPs and devices, usage history, import and export, QR codes, subscription and config links. On 3.x one user can sit on several inbounds, and a whole group can be attached to an inbound.
- **Inbounds:** every protocol the panel offers (VLESS, VMess, Trojan, Shadowsocks, Hysteria2, TUIC, WireGuard, AmneziaWG, MTProto, Mixed, HTTP, Tunnel, TUN) with Reality and TLS. Clone, import and export, bulk actions, subscription order, Reality target watch and scanner, move an inbound to another server. Live speed per inbound.
- **All of Xray:** outbounds (from a share link or Direct/Block/WARP/SOCKS/HTTP), routing with rule import and export, balancers, DNS, WARP, NordVPN, PIA, outbound subscriptions and a route tester.
- **Hosts and nodes:** subscription hosts, the panel's nodes with each server's state and load, and subscription balancers.
- **Security:** change the panel's username and password, two-factor sign-in with a QR code (the app makes the codes itself), API tokens.
- **Every panel setting:** every group, searchable, including Telegram, email, Discord, WeChat, Happ and Incy, with a test button for each bot and the mail server. Raw Xray config editor.
- **Web panel:** open any panel's own web page inside the app, signed in automatically. Like the panel's PWA, but one app holds all your servers. Choose per panel which view a tap opens.
- **Look:** three glass styles (Glass, Aurora and Frost), each light and dark. Full Farsi, English and Simplified Chinese (简体中文) UI with RTL support, and in-app updates.

### Screenshots
| Inbounds | Inbound actions | Xray |
|---|---|---|
| <img src="docs/screenshots/inbounds-fa.webp" width="240"> | <img src="docs/screenshots/inbound-actions-en.webp" width="240"> | <img src="docs/screenshots/xray-fa.webp" width="240"> |
| **Outbounds** | **Routing** | **Nodes** |
| <img src="docs/screenshots/outbounds-en.webp" width="240"> | <img src="docs/screenshots/routing-fa.webp" width="240"> | <img src="docs/screenshots/nodes-en.webp" width="240"> |
| **More** | **Panel settings** | **Server status** |
| <img src="docs/screenshots/more-fa.webp" width="240"> | <img src="docs/screenshots/panel-settings-en.webp" width="240"> | <img src="docs/screenshots/status-fa.webp" width="240"> |
| **User** | **Styles** | **Panels** |
| <img src="docs/screenshots/user-detail-fa.webp" width="240"> | <img src="docs/screenshots/styles-fa.webp" width="240"> | <img src="docs/screenshots/panels-fa.webp" width="240"> |

### Install
1. Open [Releases](https://github.com/Plus98ir/XUI-Manager/releases/latest) and download an APK:
   - `xui-manager-arm64-v8a-release.apk`: most phones from the last few years.
   - `xui-manager-universal.apk`: works everywhere (bigger file).
   - `xui-manager-v1.2.2-build5.apk`: the same universal file, with the version in its name.
2. Open the file on your phone and allow installing from this source.
3. **Why does Google offer to scan the app?** This app isn't installed from Google Play, so Google doesn't know it yet and offers to check it before install. This happens with every app published outside Play. It's your choice: if you tap **Scan app**, Google checks the file itself and shows you the result. The app's code is open in this repository for anyone to read, and GitHub Actions builds it from here.

Updates install over the previous version and keep your panels.

### Adding a panel
- **3X-UI / Alireza X-UI:** the full panel address including the secret path (for example `https://panel.example.com:2053/secretpath`), then username and password. On 3X-UI 3.x you can use an API token instead.
- **Marzban:** the dashboard address, then admin username and password, or a token.

### Privacy
Panel addresses and credentials are stored only on your phone, in Android's encrypted storage. The app talks only to the panels you add; there are no analytics or third-party servers.

### Build from source
The `android/` folder is generated during the build. See [`.github/workflows/build.yml`](.github/workflows/build.yml):
```bash
flutter create --platforms=android --org com.plus98 --project-name xui_manager .
python3 tool/patch_android.py
flutter pub get
dart run flutter_launcher_icons
flutter build apk --release
```
