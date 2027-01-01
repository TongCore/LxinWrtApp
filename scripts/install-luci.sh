#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] || { echo '需要 root 权限' >&2; exit 1; }
[ -f /etc/openwrt_release ] || { echo '未检测到 OpenWrt' >&2; exit 1; }
if command -v apk >/dev/null; then
    manager=apk
elif command -v opkg >/dev/null; then
    manager=opkg
else
    echo '未找到 apk 或 opkg' >&2
    exit 1
fi
echo "将使用 $manager 更新软件索引，安装 luci-ssl 和依赖，启用并重启 uHTTPd。"
echo '请先确认已备份配置、空间充足，且防火墙禁止从公网访问管理端口。'
df -h /
printf '输入 YES 继续，其他输入取消安装：'
read -r confirm
[ "$confirm" = YES ] || { echo '已取消'; exit 0; }
"$manager" update
case "$manager" in
    apk) apk add luci-ssl ;;
    opkg) opkg install luci-ssl ;;
esac
/etc/init.d/uhttpd enable
/etc/init.d/uhttpd restart
echo '安装完成。请通过可信局域网或 VPN 访问路由器的 HTTPS 管理地址。'
