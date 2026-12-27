# VPS `duynch-gateway` (edge)

AlmaLinux 9, k3s một node. IP public: `<VPS_PUBLIC_IP>` (không ghi vào Git). IP NetBird `172.21.10.10`.

## File

| File trong repo | Đường dẫn trên host | Vai trò |
|---|---|---|
| [`k3s/config.yaml`](k3s/config.yaml) | `/etc/rancher/k3s/config.yaml` | k3s bind vào IP NetBird; NodePort chỉ nghe trên loopback và overlay; CoreDNS dùng resolver cố định |
| — (do `setup.sh` tạo) | `/etc/rancher/k3s/resolv.conf` | Upstream DNS của CoreDNS: `1.1.1.1`, `8.8.8.8` |
| [`systemd/k3s-after-netbird.conf`](systemd/k3s-after-netbird.conf) | `/etc/systemd/system/k3s.service.d/10-after-netbird.conf` | k3s chỉ khởi động sau khi `wt0` có IP |
| [`haproxy/haproxy.cfg`](haproxy/haproxy.cfg) | `/etc/haproxy/haproxy.cfg` | `:80/:443` → `127.0.0.1:30080/30443`, `send-proxy-v2` |
| [`ssh/10-hardening.conf`](ssh/10-hardening.conf) | `/etc/ssh/sshd_config.d/10-hardening.conf` | Tắt X11, giới hạn số lần thử, timeout |
| [`setup.sh`](setup.sh) | — | Áp toàn bộ cấu hình trên, kèm firewalld và tắt dịch vụ |

## Trạng thái mong muốn

**firewalld**

| Zone | Thành phần | Mở |
|---|---|---|
| `public` | `eth0` | `http`, `https`, `51820/udp` (NetBird) |
| `internal` | source `10.42.0.0/16`, `10.43.0.0/16` | `6443/tcp`, `10250/tcp`, masquerade |
| `trusted` | `wt0` (NetBird tự thêm mỗi lần khởi động) | ACL do NetBird áp trong `table ip netbird` |

Không cố chuyển `wt0` sang zone khác: NetBird đưa nó lại về `trusted` khi restart.

**sshd:** chỉ đăng nhập bằng key, `PermitRootLogin no`, chỉ truy cập qua NetBird (`ssh duy@172.21.10.10`).

**Dịch vụ đã tắt:** docker, iscsid, iscsi-*, cockpit.

## Chạy

```sh
scp -r hosts/vps-gateway duy@172.21.10.10:~/
ssh duy@172.21.10.10 'cd vps-gateway && sudo NB_SETUP_KEY=<key> ./setup.sh'
```

Với máy mới chưa có NetBird, lần đầu SSH qua IP public (trước khi script đóng cổng 22 ở zone `public`).

## Kiểm tra

```sh
sudo firewall-cmd --list-all --zone=public       # chỉ http https 51820/udp
sudo ss -ltnp | grep -E ':(6443|30080|30443|31008)'  # 6443 trên 172.21.10.10, NodePort trên 127.0.0.1 và 172.21.10.10
curl -sI https://duynch.com | head -1
```

Từ ngoài Internet, chỉ cổng 80 và 443 được mở.

## Lỗi DNS trong cluster

Triệu chứng: Flux báo `dial tcp: lookup github.com on 10.43.0.10:53: server misbehaving`, log CoreDNS có `read udp ...->172.21.10.10:53: i/o timeout`. CoreDNS đang forward tới resolver cũ trong resolv.conf mà kubelet chép vào pod lúc tạo (thường là resolver của NetBird khi DNS management còn bật cho VPS).

```sh
kubectl -n kube-system rollout restart deploy/coredns   # sửa ngay
```

Sửa lâu dài: `resolv-conf: /etc/rancher/k3s/resolv.conf` trong `k3s/config.yaml` (đã có), rồi `systemctl restart k3s` và restart CoreDNS một lần.
