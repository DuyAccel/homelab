# NetBird (underlay overlay)

NetBird Cloud (`api.netbird.io`) chỉ là control plane. Không có VPN server tự vận hành. Cấu hình dưới đây được làm bằng tay trên dashboard: đây là trạng thái mong muốn.

## Settings → Networks

| Mục | Giá trị | Ghi chú |
|---|---|---|
| Network range | `172.21.10.0/24` | Giữ nguyên dải của WireGuard cũ. Đổi range sẽ cấp lại IP cho **mọi** peer. |
| DNS | tắt trên các host (`--disable-dns`) | Tránh NetBird ghi đè resolver của VPS/router. |

## Peers và IP cố định

IP chỉ sửa được trên dashboard (Peers → peer → IP) và phải nằm trong network range.

| Peer (hostname) | IP | Group | Ghi chú |
|---|---|---|---|
| `duynch-gateway` | `172.21.10.10` | `edge` | VPS, k3s bind vào IP này |
| `homelab-router` | `172.21.10.200` | `homelab-router` | Routing peer cho LAN homelab |
| `duy-arch` | `172.21.10.102` | `admin` | Laptop |
| mobile | `172.21.10.101` | `admin` | Điện thoại |

## Networks (route vào LAN homelab)

| Network | Resource | Group resource | Routing peer | Masquerade |
|---|---|---|---|---|
| `homelab` | `192.168.10.0/24` | `homelab-lan` | `homelab-router` | bật |

> Policy tới một resource **không** cấp quyền tới bản thân routing peer. Muốn vào router qua IP `172.21.10.200` phải có policy peer-to-peer riêng.
>
> Kiểm tra: trên VPS, `sudo netbird status -d` phải hiện `Networks: 192.168.10.0/24` ở peer `homelab-router`, và `ip route get 192.168.10.50` phải đi qua `wt0`.

## Policies

Không có policy thì hai peer không thấy nhau. Mọi policy đều là **one-way** trừ khi ghi rõ.

| Tên | Nguồn | Đích | Giao thức / cổng | Mục đích |
|---|---|---|---|---|
| `admin-to-edge` | `admin` | `edge` | ICMP, TCP 22, 6443, 9100 | SSH, kubectl, node-exporter |
| `admin-to-homelab` | `admin` | network `homelab` | ALL | Quản trị LAN homelab |
| `edge-to-homelab` | `edge` | resource `homelab-lan` (`192.168.10.0/24`) | TCP 6443, 15008, 443; TCP/UDP 53 | istiod edge đọc API homelab (`192.168.10.50:6443`), HBONE tới East-West GW (`192.168.10.254:15008`), HTTPS tới gateway nội bộ (`.240`, `.241`), DNS router (`192.168.10.1:53`) |
| `homelab-to-edge` | `homelab-router` | `edge` | ICMP, TCP 6443, 31008, 9100 | istiod homelab đọc API edge, HBONE tới East-West GW edge (NodePort `31008`) |

Traffic từ pod/node homelab ra NetBird được router masquerade thành `172.21.10.200`, nên policy `homelab-to-edge` dùng group của router làm nguồn.

## Join peer

```sh
# Linux (VPS)
curl -fsSL https://pkgs.netbird.io/install.sh | sh
sudo netbird up --setup-key "$NB_SETUP_KEY" --disable-dns

# ImmortalWrt: xem ../router-immortalwrt/setup.sh
```
