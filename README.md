# LuCI · iPhone / iPad 路由器面板

<img src="LxinWrtApp/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="100" alt="LuCI">

此应用为独立开发的路由器面板。1.2.0 起应用标识符为 `com.tongcore.luci`，与旧版分开安装，需重新登录。

[下载最新版 LuCI.ipa](https://github.com/TongCore/LxinWrtApp/releases/latest/download/LuCI.ipa) · iOS / iPadOS 17 或更高版本

## 安装

发布包未经 Apple 签名，直接点开文件无法安装。

1. 在 Mac 或 Windows 上下载 IPA，安装 [Sideloadly](https://sideloadly.io/)。
2. 用数据线连接并解锁 iPhone，信任自己的电脑。选择设备，拖入 IPA，使用自己的 Apple ID 按工具提示签名安装。
3. 按系统提示在「设置 → 通用 → VPN 与设备管理」信任自己的开发者身份，在「设置 → 隐私与安全性」开启开发者模式并按提示重启。免费个人签名通常每 7 天需要续签。
4. 也可在 Mac 上安装 XcodeGen，执行 `xcodegen generate`，在 Xcode 打开工程，选择自己的 Team 和唯一 Bundle ID 后运行到手机。

## 原厂路由器登录（1.3.0 起）

1. 连接自己的 Wi-Fi，在首页点「原厂路由器登录」，允许访问本地网络。App 自动读取 Wi-Fi 的私有 IPv4 网关。桥接或多路由环境下网关可能指向光猫，请核对设备地址。
2. 电信 TP-LINK WTA302 可选 192.168.2.1 或 router.ctc。也可填写其他私有 IPv4 地址，支持 HTTP、HTTPS 和端口。请只在可信网络登录，HTTP 不加密。
3. 点「打开管理面板」，在内置网页使用当前管理密码登录。网页使用临时会话，与 SSH 和 ubus 的凭据分开。
4. 点右上角滑杆图标选择设备管理与改名、设备限速、拉黑与解除限制、修改 Wi-Fi 名称或密码、修改管理密码。App 会寻找并标出当前页面的相关入口。若未找到，请先展开原厂菜单再试。修改和保存操作均在原厂页面完成。
5. 设置限速前核对速率单位，拉黑前确认目标设备不是当前手机。修改无线名称或密码后需重新连接。

原厂模式不需要 OpenWrt，不能增加固件未提供的设置或获取额外权限。自动识别仅使用系统返回的网关，不扫描局域网。应用仅允许在选定主机上浏览，WTA302 的两个预设地址可相互跳转。

## 连接 OpenWrt 路由器

连接路由器 Wi-Fi，允许 App 访问本地网络。输入 OpenWrt / ImmortalWrt 的管理地址和 LuCI 账号密码，点「连接」。请优先使用证书受信任的 HTTPS 地址。只填 IP（如 192.168.1.1）会默认使用明文 HTTP，仅适合可信内网。登录成功后密码保存在 iOS 钥匙串。也可以先开启「演示数据」体验面板。

ubus 模式下路由器需开放内网 /ubus JSON-RPC 并允许当前账号访问。无需安装指定主题。面板默认只读，展示系统、内存、无线网络和 DHCP 租约。租约可能包含已离线设备。CPU 数字由一分钟平均负载估算。流量取累计字节数最高的非回环、非 br- 接口，可能与 WAN 口不同。

## SSH 直连（无需 LuCI）

在登录页选择「SSH 密码」或「SSH 私钥」。填写 IP 或主机名、端口（默认 22）和用户名。跨网络访问建议先连回家庭 VPN，避免将 SSH 或管理页面直接开放到公网。设备需已开启 SSH，支持现代主机密钥（推荐 Ed25519）并允许执行本机 ubus 命令。

- 密码模式使用路由器 SSH 账号密码。私钥模式从“文件”选择 OpenSSH Ed25519 私钥，密钥加密时填写口令。对应公钥需要预先授权给路由器账号。SSH 凭据仅在内存中处理。
- 首次连接时，使用可信渠道取得路由器主机指纹，例如在已验证的电脑上用 `ssh-keygen -lf ~/.ssh/known_hosts` 查看已记录的 SHA256 指纹。逐字核对后点击「已核对指纹，信任并重连」。主机密钥变化时会再次拦截，不明原因的变化应停止连接。
- 状态面板要求本地 ubus 提供 system 和 network.device。DHCP 由 /tmp/dhcp.leases 读取，Wi-Fi 依赖 iwinfo 的 ubus 接口，固件缺少对应服务时可能为空。
- 断开后可切换登录方式。演示模式不会建立连接。

## 远程安装 LuCI

SSH 登录后进入右上角设置，选择「安装 LuCI（HTTPS）」并确认。仅在有管理权限的 OpenWrt 设备上操作。先备份配置并检查剩余空间、软件源和防火墙。安装期间保持 App 在前台及网络畅通。

App 以 root 更新 apk 或 opkg 软件索引、安装 luci-ssl 及依赖并启用和重启 uHTTPd，已有网页会话可能中断。此操作不会配置公网端口转发，也不会自动切换登录模式。若连接中断，请先检查路由器实际状态再决定是否重试。默认自签 HTTPS 证书可能需要另外配置信任。

## 源码和构建

原版 [52Lxcloud/luci-theme-lxinwrt](https://github.com/52Lxcloud/luci-theme-lxinwrt) 的代码和历史保存在 [upstream/luci-theme-lxinwrt](upstream/luci-theme-lxinwrt)，原作者保留版权。手机版在 LxinWrtApp 目录使用 SwiftUI 移植仪表盘布局和卡片，独立维护。两者均采用 Apache-2.0 许可。

推送 main 后 GitHub Actions 自动构建未签名 IPA，手动运行 build 工作流会额外发布 GitHub Release。

### 从电脑通过 SSH 安装路由器端 LuCI

下载 [install-luci.sh](scripts/install-luci.sh) 并检查内容，用 SFTP 或 SCP 上传到路由器的 /tmp 目录。通过 SSH 以 root 运行 `sh /tmp/install-luci.sh`，核对提示后输入 YES。脚本需要路由器能访问自身固件配置的软件源，不包含离线软件包。使用 App 内的安装按钮和脚本任选其一即可。
