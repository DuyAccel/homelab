#!/bin/sh
# Router ImmortalWrt (aarch64, apk-tools 3) làm routing peer NetBird cho LAN homelab.
#   NB_SETUP_KEY=<key> sh setup.sh
# Idempotent: chạy lại nhiều lần không sao.
set -eu

NB_HOSTNAME="homelab-router"
LAN_ZONE="lan"        # zone fw4 chứa LAN homelab 192.168.10.0/24

: "${NB_SETUP_KEY:?Đặt NB_SETUP_KEY (tạo trên NetBird dashboard)}"

echo "==> 1. Cài NetBird"
apk update
apk add netbird kmod-wireguard

echo "==> 2. Vá ip6tables"
# NetBird cần lệnh ip6tables để khởi tạo firewall IPv6. Feed snapshot thường thiếu
# kmod-ip6tables khớp kernel, nên dùng bản nft-multi sẵn có.
if ! command -v ip6tables >/dev/null; then
  for b in ip6tables ip6tables-save ip6tables-restore \
           ip6tables-nft ip6tables-nft-save ip6tables-nft-restore; do
    ln -sf xtables-nft-multi "/usr/sbin/$b"
  done
fi

echo "==> 3. Giữ lại khi sysupgrade"
for p in /root/.config/netbird/ /etc/netbird/ \
         /usr/sbin/ip6tables /usr/sbin/ip6tables-save /usr/sbin/ip6tables-restore \
         /usr/sbin/ip6tables-nft /usr/sbin/ip6tables-nft-save /usr/sbin/ip6tables-nft-restore; do
  grep -qxF "$p" /etc/sysupgrade.conf || echo "$p" >> /etc/sysupgrade.conf
done

echo "==> 4. Join NetBird"
/etc/init.d/netbird enable
/etc/init.d/netbird start || true
sleep 3
netbird status 2>/dev/null | grep -q "Management: Connected" \
  || netbird up --setup-key "$NB_SETUP_KEY" --hostname "$NB_HOSTNAME" --disable-dns

echo "==> 5. Zone fw4 cho wt0"
# wt0 không thuộc zone nào thì fw4 REJECT mọi gói LAN -> wt0 (ICMP port unreachable).
# masq=1: gói LAN ra wt0 mang nguồn 172.21.10.200, vì peer bên kia chỉ nhận IP NetBird của router.
uci -q delete firewall.netbird || true
uci set firewall.netbird=zone
uci set firewall.netbird.name='netbird'
uci add_list firewall.netbird.device='wt0'
uci set firewall.netbird.input='REJECT'
uci set firewall.netbird.output='ACCEPT'
uci set firewall.netbird.forward='REJECT'
uci set firewall.netbird.masq='1'
uci set firewall.netbird.mtu_fix='1'

# LAN -> overlay: homelab gọi API edge (6443), HBONE (31008), node-exporter (9100)
uci -q delete firewall.lan_netbird || true
uci set firewall.lan_netbird=forwarding
uci set firewall.lan_netbird.src="$LAN_ZONE"
uci set firewall.lan_netbird.dest='netbird'

# overlay -> LAN: edge gọi 192.168.10.50:6443 và 192.168.10.254:15008.
# NetBird vẫn lọc theo policy trong bảng nft riêng; rule này chỉ để fw4 không chặn trước.
uci -q delete firewall.netbird_lan || true
uci set firewall.netbird_lan=forwarding
uci set firewall.netbird_lan.src='netbird'
uci set firewall.netbird_lan.dest="$LAN_ZONE"

uci commit firewall
/etc/init.d/firewall reload

echo "Xong. Gán IP 172.21.10.200 và routing peer cho network 'homelab' trên dashboard."
echo "Kiểm tra: netbird status -d ; ping -c2 172.21.10.10"
