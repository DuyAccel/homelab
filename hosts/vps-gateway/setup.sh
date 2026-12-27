#!/usr/bin/env bash
# Dựng lại VPS edge (AlmaLinux 9) từ đầu. Chạy với quyền root, từ thư mục chứa script:
#   sudo NB_SETUP_KEY=<key> ./setup.sh
# Script idempotent: chạy lại nhiều lần không sao.
set -euo pipefail
cd "$(dirname "$0")"

NB_IP="172.21.10.10"              # IP NetBird gán cố định trên dashboard
NETBIRD_WG_PORT="51820"
POD_CIDR="10.42.0.0/16"
SVC_CIDR="10.43.0.0/16"

: "${NB_SETUP_KEY:?Đặt NB_SETUP_KEY (tạo trên NetBird dashboard)}"

echo "==> 1. NetBird"
if ! command -v netbird >/dev/null; then
  curl -fsSL https://pkgs.netbird.io/install.sh | sh
fi
systemctl enable --now netbird
netbird status 2>/dev/null | grep -q "Management: Connected" \
  || netbird up --setup-key "$NB_SETUP_KEY" --disable-dns
echo "    Gán IP $NB_IP cho peer này trên dashboard, rồi đợi wt0 nhận IP..."
until ip -4 addr show dev wt0 2>/dev/null | grep -q "inet $NB_IP/"; do sleep 5; done

echo "==> 2. firewalld"
systemctl enable --now firewalld
fw() { firewall-cmd --permanent "$@" >/dev/null; }
# public: chỉ web + WireGuard của NetBird. SSH chỉ vào qua NetBird.
for s in ssh cockpit dhcpv6-client; do fw --zone=public --remove-service="$s" || true; done
for s in http https; do fw --zone=public --add-service="$s"; done
fw --zone=public --add-port="${NETBIRD_WG_PORT}/udp"
# internal: traffic từ pod/service của k3s
fw --zone=internal --add-source="$POD_CIDR"
fw --zone=internal --add-source="$SVC_CIDR"
fw --zone=internal --add-port=6443/tcp
fw --zone=internal --add-port=10250/tcp
fw --zone=internal --add-masquerade
# wt0 do NetBird tự đưa vào zone trusted; ACL nằm trong bảng nft riêng của NetBird.
firewall-cmd --reload

echo "==> 3. sshd"
install -m 0600 ssh/10-hardening.conf /etc/ssh/sshd_config.d/10-hardening.conf
sshd -t && systemctl reload sshd

echo "==> 4. Tắt dịch vụ không dùng"
for u in docker.service docker.socket iscsid.service iscsiuio.socket iscsi-onboot.service \
         iscsi-starter.service cockpit.socket; do
  systemctl disable --now "$u" 2>/dev/null || true
done

echo "==> 5. HAProxy (80/443 -> NodePort 30080/30443 trên loopback)"
dnf install -y haproxy >/dev/null
install -m 0644 haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg
setsebool -P haproxy_connect_any 1 2>/dev/null || true
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable --now haproxy && systemctl reload haproxy

echo "==> 6. k3s"
install -d /etc/rancher/k3s /etc/systemd/system/k3s.service.d
install -m 0600 k3s/config.yaml /etc/rancher/k3s/config.yaml
# Upstream DNS cho CoreDNS, độc lập với /etc/resolv.conf của host (NetBird có thể ghi đè file đó).
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/rancher/k3s/resolv.conf
install -m 0644 systemd/k3s-after-netbird.conf /etc/systemd/system/k3s.service.d/10-after-netbird.conf
systemctl daemon-reload
if ! command -v k3s >/dev/null; then
  curl -sfL https://get.k3s.io | sh -
fi
systemctl enable --now k3s

echo "Xong. Tiếp theo: bootstrap Flux với --path=./clusters/edge-vps (xem README gốc)."
