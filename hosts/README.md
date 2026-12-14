# Cấu hình host (ngoài Flux)

Các thành phần dưới đây nằm **trên máy**, không do Flux quản lý. Thư mục này là nguồn sự thật để dựng lại hoặc tái sử dụng repo.

![Host-level topology](topology.svg)

| Thư mục | Máy | Nội dung |
|---|---|---|
| [`netbird/`](netbird/) | NetBird Cloud (dashboard) | Network range, group, peer IP, Networks (route), policy |
| [`vps-gateway/`](vps-gateway/) | VPS `duynch-gateway` (AlmaLinux 9) | NetBird, k3s, HAProxy, firewalld, sshd, dịch vụ đã tắt |
| [`router-immortalwrt/`](router-immortalwrt/) | Router `192.168.10.1` (ImmortalWrt, aarch64) | NetBird, vá `ip6tables`, zone fw4, sysupgrade |

## Thứ tự dựng lại

1. **NetBird dashboard** → tạo group, network range, setup key ([`netbird/README.md`](netbird/README.md)).
2. **Router** → join NetBird, cấu hình fw4 ([`router-immortalwrt/setup.sh`](router-immortalwrt/setup.sh)).
3. **VPS** → join NetBird **trước**, rồi mới cài k3s vì k3s bind vào IP `172.21.10.10` ([`vps-gateway/setup.sh`](vps-gateway/setup.sh)).
4. **Dashboard** → gán IP cố định cho từng peer, gán routing peer cho network `homelab`, bật policy.
5. **Kubernetes** → làm theo phần Bootstrap trong [README gốc](../README.md#-bootstrap).

## Không lưu trong Git

* **Setup key NetBird.** Tạo mới trên dashboard (một lần dùng, có hạn), truyền qua biến môi trường `NB_SETUP_KEY`.
* **k3s token**, `/etc/rancher/k3s/k3s.yaml`.
* **Khóa SSH**, khóa AGE.

## Tái sử dụng cho môi trường khác

Các giá trị riêng của homelab này được gom ở đầu mỗi script (`NB_IP`, `LAN_ZONE`, `NETBIRD_CIDR`...). Đổi chúng trước khi chạy.
