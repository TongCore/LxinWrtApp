# LxinWrtApp

iOS 手机 App，连接自己的 OpenWrt / ImmortalWrt 路由器看状态：系统信息、CPU、内存、实时流量、在线终端、WiFi。浅色/深色跟随系统。

## 出处

本项目是 [52Lxcloud/luci-theme-lxinwrt](https://github.com/52Lxcloud/luci-theme-lxinwrt)（Apache-2.0）的手机版移植：仪表盘版式、配色与卡片结构照原主题的移动端实现用 SwiftUI 重写，数据走 LuCI ubus JSON-RPC 接口。本仓库不是原作者官方项目。

## 用法

1. 填路由器地址（如 `192.168.1.1` 或 `http://192.168.1.1`）、LuCI 账号密码，点连接。密码只存 iOS 钥匙串。
2. 连不上会显示具体原因；也可以打开「演示数据」先看版式。
3. 路由器需装有 LuCI（ubus 接口 `/ubus`），一般 OpenWrt / ImmortalWrt 默认都有。

## 构建

GitHub Actions 自动出未签名 IPA（Artifacts 里下载），需自签后安装。

## 许可

Apache-2.0，见 LICENSE。原项目版权归其作者所有。
