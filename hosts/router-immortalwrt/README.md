# Router ImmortalWrt `192.168.10.1`

Router làm **routing peer** NetBird cho LAN homelab `192.168.10.0/24`. IP NetBird: `172.21.10.200`.

* Phần cứng: mediatek/filogic, aarch64 (cortex-a53).
* Firmware: ImmortalWrt snapshot, `apk-tools` 3 (không có `opkg`), kernel 6.12.
* NetBird 0.78.1, kernel WireGuard, cổng `51820/udp`, state tại `/root/.config/netbird` (biến `NB_STATE_DIR` trong init script).

## Chạy

```sh
scp hosts/router-immortalwrt/setup.sh root@192.168.10.1:/tmp/
ssh root@192.168.10.1 'NB_SETUP_KEY=<key> sh /tmp/setup.sh'
```

Script làm các bước sau:

1. `apk add netbird kmod-wireguard`.
2. Symlink `ip6tables*` → `xtables-nft-multi`. Bản snapshot thường không còn `kmod-ip6tables` khớp kernel (`apk add ip6tables-nft` báo `kmod-ip6tables (no such package)`). Thiếu lệnh này thì `netbird up` báo `init ip6tables: executable file not found` và treo `DeadlineExceeded`.
3. Thêm state NetBird và các symlink vào `/etc/sysupgrade.conf`.
4. Bật service và join bằng setup key.
5. Tạo zone fw4 `netbird` cho device `wt0`:

| Thuộc tính | Giá trị | Lý do |
|---|---|---|
| input / forward | REJECT | Chỉ mở đúng các forwarding bên dưới |
| `masq` | 1 | Peer bên kia (VPS) chỉ nhận nguồn `172.21.10.200` từ router |
| `mtu_fix` | 1 | Kẹp MSS theo MTU của `wt0` (1280) |
| forwarding | `lan → netbird`, `netbird → lan` | Hai chiều multi-cluster |

## Triệu chứng khi thiếu zone

Từ LAN ping `172.21.10.10` nhận về `From 192.168.10.1 ... Destination Port Unreachable`, dù `netbird status -d` vẫn báo peer `Connected` và route `172.21.10.0/24 dev wt0` vẫn có.

## Kiểm tra

```sh
netbird status -d | grep -E 'Management|Peers count|172.21.10.10' 
ping -c2 172.21.10.10
nft list ruleset | grep -c wt0
```

Từ một pod trong homelab:

```sh
kubectl run nettest --rm -i --restart=Never --image=nicolaka/netshoot -- \
  sh -c 'for p in 6443 31008; do nc -zvw3 172.21.10.10 $p; done'
```

## Lưu ý

Bản snapshot dễ lệch kmod sau mỗi lần cập nhật. Nên chuyển sang bản stable khi có thể.
