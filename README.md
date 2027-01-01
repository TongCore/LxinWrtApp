# LxinWrtApp · iPhone / iPad 路由器面板

[下载最新版 LxinWrtApp.ipa](https://github.com/TongCore/LxinWrtApp/releases/latest/download/LxinWrtApp.ipa) · iOS / iPadOS 17 或更高版本

## 安装

发布包未经 Apple 签名，直接点开文件无法安装。

1. 在 Mac 或 Windows 上下载 IPA，安装 [Sideloadly](https://sideloadly.io/)。
2. 用数据线连接并解锁 iPhone，信任自己的电脑。选择设备，拖入 IPA，使用自己的 Apple ID 按工具提示签名安装。
3. 按系统提示在「设置 → 通用 → VPN 与设备管理」信任自己的开发者身份，在「设置 → 隐私与安全性」开启开发者模式并按提示重启。免费个人签名通常每 7 天需要续签。
4. 也可在 Mac 上安装 XcodeGen，执行 `python3 scripts/make-icon.py && xcodegen generate`，在 Xcode 打开工程，选择自己的 Team 和唯一 Bundle ID 后运行到手机。

## 连接路由器

连接路由器 Wi-Fi，允许 App 访问本地网络。输入 OpenWrt / ImmortalWrt 的管理地址和 LuCI 账号密码，点「连接」。请优先使用证书受信任的 HTTPS 地址。只填 IP（如 192.168.1.1）会默认使用明文 HTTP，仅适合可信内网。登录成功后密码保存在 iOS 钥匙串。也可以先开启「演示数据」体验面板。

路由器需开放内网 /ubus JSON-RPC 并允许当前账号访问。无需安装指定主题。面板只读，展示系统、内存、无线网络和 DHCP 租约。租约可能包含已离线设备。CPU 数字由一分钟平均负载估算。流量取累计字节数最高的非回环、非 br- 接口，可能与 WAN 口不同。

## 源码和构建

原版 [52Lxcloud/luci-theme-lxinwrt](https://github.com/52Lxcloud/luci-theme-lxinwrt) 的代码和历史保存在 [upstream/luci-theme-lxinwrt](upstream/luci-theme-lxinwrt)，原作者保留版权。手机版在 LxinWrtApp 目录使用 SwiftUI 移植仪表盘布局和卡片，独立维护。两者均采用 Apache-2.0 许可。

推送 main 后 GitHub Actions 自动构建未签名 IPA，手动运行 build 工作流会额外发布 GitHub Release。
