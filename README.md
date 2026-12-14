# 🌌 The Ultimate GitOps Kubernetes Homelab

[![FluxCD](https://img.shields.io/badge/GitOps-FluxCD-blueviolet?style=for-the-badge&logo=flux)](https://fluxcd.io/)
[![Cilium](https://img.shields.io/badge/CNI-Cilium%20(eBPF)-blue?style=for-the-badge&logo=cilium)](https://cilium.io/)
[![Istio](https://img.shields.io/badge/Service%20Mesh-Istio%20Ambient-blue?style=for-the-badge&logo=istio)](https://istio.io/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-Bare--Metal%20%2B%20k3s-blue?style=for-the-badge&logo=kubernetes)](https://kubernetes.io/)
[![Observability](https://img.shields.io/badge/Observability-VictoriaMetrics%20%7C%20Loki%20%7C%20Tempo-teal?style=for-the-badge&logo=grafana)](https://grafana.com/)
[![SOPS](https://img.shields.io/badge/Security-SOPS%20%2B%20Age-green?style=for-the-badge)](https://github.com/getsops/sops)

**k8s-homelab** là hạ tầng Kubernetes gồm hai cụm, vận hành hoàn toàn bằng **GitOps (FluxCD)**:

* **`homelab`**: cụm bare-metal tại nhà, chạy toàn bộ dịch vụ nội bộ, lưu trữ và dữ liệu.
* **`edge-vps`**: cụm k3s một node trên VPS có IP public, là cửa ngõ duy nhất từ Internet.

Hai cụm hợp thành **một Istio Ambient mesh multi-network** (`duynch-mesh`). Service ở cụm này gọi service ở cụm kia qua East-West Gateway bằng HBONE/mTLS. Toàn bộ **metrics, logs và traces** của cả hai cụm được gom về stack observability ở homelab. Bên dưới, hai site được nối bằng một underlay WireGuard (NetBird).

Repo này vừa là nơi lưu cấu hình, vừa là **cẩm nang thực tế** cho ai muốn tìm hiểu thiết kế Cloud-Native: mạng eBPF, service mesh không sidecar, zero-trust networking và lưu trữ phân tán.

---

## 🛠️ Tech Stack

| Phân nhóm | Logo | Công nghệ | Mục đích |
| :--- | :--- | :--- | :--- |
| **GitOps** | <img src="https://cdn.simpleicons.org/flux" width="24" height="24" alt="FluxCD"/> | **FluxCD v2** | Đồng bộ trạng thái từ Git vào cả hai cluster. |
| **CNI (homelab)** | <img src="https://cdn.simpleicons.org/cilium" width="24" height="24" alt="Cilium"/> | **Cilium (eBPF)** | Thay thế kube-proxy, cấp IP LoadBalancer bằng L2 Announcement (`192.168.10.240/28`). |
| **Edge runtime** | <img src="https://cdn.simpleicons.org/k3s" width="24" height="24" alt="k3s"/> | **k3s + HAProxy** | Cụm một node trên VPS. HAProxy trên host nhận traffic 80/443 và chuyển vào Istio ingress. |
| **Service Mesh** | <img src="https://cdn.simpleicons.org/istio" width="24" height="24" alt="Istio"/> | **Istio Ambient (multi-network)** | mTLS không sidecar (ztunnel), East-West Gateway dùng HBONE, AuthorizationPolicy. |
| **Storage** | <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/longhorn/icon/color/longhorn-icon-color.svg" width="24" height="24" alt="Longhorn"/> <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/openebs/icon/color/openebs-icon-color.svg" width="24" height="24" alt="OpenEBS"/> | **Longhorn / OpenEBS** | Block storage phân tán có replication. |
| **Object Storage** | <img src="https://garagehq.deuxfleurs.fr/images/garage-logo.svg" width="24" height="24" alt="Garage S3"/> | **Garage S3** | S3-compatible nhẹ, nơi nhận backup của PostgreSQL, Tempo... |
| **Database** | <img src="https://cloudnative-pg.io/logo/large_logo.svg" width="24" height="24" alt="CloudNative-PG"/> | **CloudNative-PG** | PostgreSQL HA, tự failover, backup sang Garage. |
| **Identity** | <img src="https://cdn.simpleicons.org/keycloak" width="24" height="24" alt="Keycloak"/> | **Keycloak** | SSO/OIDC nội bộ (`iam.duynch.lab`), kể cả đăng nhập `kubectl`. |
| **Secrets** | <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/sops/icon/color/sops-icon-color.svg" width="24" height="24" alt="SOPS"/> | **SOPS & AGE** | Mã hóa secret ngay trong Git. |
| **Observability** | <img src="https://cdn.simpleicons.org/victoriametrics" width="24" height="24" alt="VictoriaMetrics"/> <img src="https://cdn.simpleicons.org/grafana" width="24" height="24" alt="Grafana"/> | **VictoriaMetrics · Loki · Tempo · Grafana** | Backend tập trung tại homelab cho cả hai cluster. |
| **Telemetry collectors** | <img src="https://cdn.simpleicons.org/opentelemetry" width="24" height="24" alt="OpenTelemetry"/> | **Grafana Alloy (k8s-monitoring) · OpenTelemetry Collector** | Thu thập metric, log, trace tại mỗi cluster, đẩy về backend qua mesh. |
| **Underlay network** | <img src="https://github.com/netbirdio.png" width="24" height="24" alt="NetBird"/> | **NetBird** | Mạng WireGuard P2P `172.21.10.0/24` nối VPS, router nhà và thiết bị quản trị. ACL mặc định chặn hết, đăng nhập SSO + MFA. |

---

## 🌐 Kiến Trúc Multi-Cluster

![Multi-cluster mesh & observability](docs/images/network-topology.svg)

> Sơ đồ được viết tay bằng SVG ([`docs/images/network-topology.svg`](docs/images/network-topology.svg)). Khi topology thay đổi, sửa trực tiếp file này.

### 1. Mesh `duynch-mesh`: Istio Ambient multi-network

| | `edge-vps` | `homelab` |
| :--- | :--- | :--- |
| Network | `network-edge` | `network-homelab` |
| Vai trò | Cửa ngõ Internet, workload public | Dịch vụ nội bộ, dữ liệu, observability |
| East-West Gateway (HBONE) | `172.21.10.10:31008` (NodePort) | `192.168.10.254:15008` (Cilium L2 LB) |
| Khai báo gateway của network kia | `remote-network-homelab` (`istio-remote`) | `remote-network-edge` (`istio-remote`) |
| kube-apiserver | `172.21.10.10:6443` | `192.168.10.50:6443` |
| Remote secret | `istio-remote-secret-homelab` → API homelab | `istio-remote-secret-edge-vps` → API edge-vps (`172.21.10.10:6443`) |

* **Trust:** hai cụm dùng chung root CA (`edge-vps-cacerts.yaml`, `homelab-cacerts.yaml`, mã hóa SOPS), nên workload hai bên xác thực mTLS được với nhau.
* **Control plane:** mỗi istiod đọc kube-apiserver của cụm kia qua remote secret, để biết endpoint của service ở network còn lại (`AMBIENT_ENABLE_MULTI_NETWORK=true`).
* **Khai báo gateway (thay cho `MeshNetworks`):** ở ambient mode, istiod **không đọc** `meshNetworks`. Gateway của network khác được lấy từ hai nguồn:
  * Gateway class `istio-east-west` có nhãn `topology.istio.io/network`, đọc từ cụm remote qua remote secret. Địa chỉ lấy từ `status.addresses`.
  * Gateway class `istio-remote` khai báo tại cụm local. Địa chỉ và cổng lấy từ `spec.addresses` và listener HBONE.

  Repo dùng cách thứ hai: `stacks/edge/networking/remote-gateways.yaml` và `stacks/production/networking/remote-gateways.yaml`. East-West Gateway của edge cố ý **không** gắn nhãn network, vì `status.addresses` của nó chỉ là ClusterIP, homelab không route tới được. Nhờ vậy không cần `spec.externalIPs` (đã deprecated).
* **Data plane:**
  * ztunnel nguồn bọc traffic trong **HBONE** (HTTP/2 CONNECT + mTLS) và gửi tới **East-West Gateway của network đích, cổng `15008`**.
  * Gateway đích chuyển tiếp tới ztunnel của pod đích, cũng bằng mTLS.
  * Cổng `15443` chỉ dùng cho chế độ sidecar, không dùng ở đây.
* **Service xuyên cụm:** service gắn nhãn `istio.io/global: "true"` được gộp endpoint từ cả hai cụm.
  * Cụm nào không chạy backend thì tạo một **stub service** cùng tên, không có endpoint.
  * Ví dụ: `infrastructure/monitoring-stub-services` trên edge.
  * ztunnel sẽ tự đưa request sang network có endpoint.

### 2. Observability tập trung

| | `edge-vps` | `homelab` |
| :--- | :--- | :--- |
| Metrics | `alloy-metrics` (cluster + host, kube-state-metrics, node-exporter) | `alloy-metrics`, Kepler |
| Logs | `alloy-logs` (pod logs) | `alloy-logs` |
| Traces | `otel-collector` (OTLP → spanmetrics) | `otel-collector` |
| Backend | **không có**: stub service `victoria-metrics-…-server:8428`, `loki-gateway:80`, `tempo:4317` | **VictoriaMetrics**, **Loki**, **Tempo** (lưu trên Garage S3), **Grafana** (`monitoring.duynch.lab`) |

Luồng telemetry từ edge:

```
alloy / otel-collector (edge)
  → <service>.observability-stack.svc.cluster.local   (stub, istio.io/global)
  → ztunnel edge ──HBONE :15008──► East-West GW homelab ──► ztunnel homelab
  → VictoriaMetrics / Loki / Tempo (homelab) ──► Grafana
```

Collector ở cả hai cụm dùng **cùng một cấu hình** (`infrastructure/monitoring-collector`). Chỉ có nhãn `cluster.name` là khác, do patch `clusters/*/infrastructure/patches/observability.yaml` đặt. Nhờ vậy trên Grafana có thể lọc theo cluster mà không cần cấu hình endpoint riêng cho từng cụm.

### 3. Ingress public

1. Client gọi `:443` trên IP public của VPS.
2. HAProxy trên host chuyển tới `127.0.0.1:30080/30443` kèm PROXY protocol v2.
3. `external-gateway` (Istio ingress) nhận request.
4. Workload ở edge xử lý; nếu cần, gọi sang service ở homelab qua mesh.

### 4. Underlay: NetBird

Đây là lớp vận chuyển bên dưới mesh, không phải thành phần chính của kiến trúc. Lớp này cung cấp đường IP riêng giữa hai site, để East-West Gateway và kube-apiserver của hai cụm gọi được nhau.

| Peer | IP overlay | Ghi chú |
| :--- | :--- | :--- |
| `duynch-gateway` (VPS) | `172.21.10.10` | `node-ip` của k3s |
| Router ImmortalWrt (`192.168.10.1`) | `172.21.10.200` | Routing peer, quảng bá `192.168.10.0/24` (có masquerade) |
| Laptop / Mobile | `172.21.10.102` / `172.21.10.101` | Thiết bị quản trị (group `admin`) |

Access policy (mặc định chặn hết; policy `Default` đã xóa). Chi tiết dựng lại: [`hosts/netbird/`](hosts/netbird/README.md).

| Nguồn | Đích | Cổng |
| :--- | :--- | :--- |
| `edge` | resource `homelab-lan` | TCP 6443, 15008, 443; TCP/UDP 53 |
| `homelab-router` | group `edge` | ICMP, 6443, 31008, 9100 |
| `admin` | group `edge` / network `homelab` | ICMP, 22, 6443, 9100 / theo nhu cầu |

---

## 🔐 Mô Hình Bảo Mật

Bảo mật được xếp nhiều lớp, mỗi lớp không phụ thuộc vào lớp khác:

1. **Không có VPN server tự vận hành.** NetBird Cloud chỉ là control plane: nó phân phối public key, policy và thông tin ICE. Private key không rời thiết bị, và traffic được mã hóa đầu-cuối giữa các peer.
2. **Mặc định chặn hết trên overlay.** NetBird tự đưa `wt0` vào zone `trusted` của firewalld, nhưng tự áp ACL bằng bảng nftables riêng (`table ip netbird`). Mọi nguồn không có trong policy đều bị drop.
3. **Bề mặt public tối thiểu trên VPS.**
   * firewalld zone `public` chỉ mở `http`, `https` và `51820/udp`.
   * SSH chỉ vào được qua NetBird.
   * NodePort của k3s chỉ nghe trên `127.0.0.0/8` và `172.21.10.0/24`.
   * sshd: chỉ đăng nhập bằng key, tắt root, tắt X11, `MaxAuthTries 3`.
4. **mTLS trong mesh.** HBONE dùng `ISTIO_MUTUAL` với root CA chung (`*-cacerts`, mã hóa bằng SOPS). Một thiết bị vào được NetBird nhưng không có chứng chỉ mesh thì không dùng được East-West Gateway.
5. **NetworkPolicy và AuthorizationPolicy** trong từng namespace ứng dụng (`default-deny-all` + allow theo nhãn).
6. **Secret trong Git** đều được mã hóa bằng SOPS + AGE.

---

## 🧩 Cấu Hình Ngoài Git (Host-level)

Một số cấu hình nằm trên host, không do Flux quản lý. Toàn bộ được lưu trong [`hosts/`](hosts/), kèm script dựng lại:

| | Tài liệu | Script |
|---|---|---|
| NetBird dashboard (range, IP peer, Networks, policy) | [`hosts/netbird/`](hosts/netbird/README.md) | — |
| VPS `duynch-gateway` (k3s, HAProxy, firewalld, sshd) | [`hosts/vps-gateway/`](hosts/vps-gateway/README.md) | [`setup.sh`](hosts/vps-gateway/setup.sh) |
| Router ImmortalWrt `192.168.10.1` (NetBird, `ip6tables`, fw4) | [`hosts/router-immortalwrt/`](hosts/router-immortalwrt/README.md) | [`setup.sh`](hosts/router-immortalwrt/setup.sh) |

---

## 📁 Tổ Chức Thư Mục

```bash
├── clusters/                    # Điểm vào Flux cho từng cluster
│   ├── homelab/                 # Cụm bare-metal
│   │   ├── flux-system/
│   │   ├── infrastructure/      # Chọn module hạ tầng + patch (istio network, cacerts...)
│   │   ├── stacks/              # staging / production
│   │   └── application/
│   └── edge-vps/                # Cụm k3s trên VPS
│       ├── infrastructure/      # istio, cert-manager, monitoring-collector
│       └── stacks/edge.yaml     # East-West GW 172.21.10.10, external-gateway
│
├── infrastructure/              # Module hạ tầng dùng chung (Kustomize + HelmRelease)
│   ├── cilium/  istio/  gateway-api/  cert-manager/
│   ├── longhorn/  openebs/  garage/  cloudnative-pg/  dbgate/
│   ├── monitoring-backends/     # VictoriaMetrics, Loki, Tempo, Grafana
│   ├── monitoring-collector/    # k8s-monitoring, OpenTelemetry collector
│   └── kepler/
│
├── stacks/                      # Lớp nền tảng theo môi trường
│   ├── base/                    # gateways (eastwest, external, internal), authen, postgresql
│   ├── edge/                    # NodePort cho HAProxy + East-West
│   ├── staging/  production/
│
├── modules/infrastructure/      # Template tái sử dụng: authen (Keycloak), monitor, logging
├── sources/                     # HelmRepository / OCIRepository
├── init/                        # Thành phần cài trước bootstrap (CRD Gateway API, RBAC, ECK)
├── hosts/                       # Cấu hình ngoài Flux: NetBird, VPS, router + script dựng lại
├── application/                 # Workload: duynch, khoanguyen, notification (ntfy)
└── docs/images/                 # Sơ đồ kiến trúc
```

---

## 🚀 Bootstrap

### 1. Công cụ
`kubectl`, `flux`, `sops`, `age`, `netbird`.

### 2. Mạng
Làm theo [`hosts/README.md`](hosts/README.md): cấu hình NetBird dashboard, chạy `setup.sh` trên router và VPS. Mỗi máy phải join NetBird và có đúng IP như trong [bảng underlay](#4-underlay-netbird) **trước** khi cài k3s trên VPS.

### 3. Khóa giải mã SOPS
```bash
cat key.txt | kubectl create secret generic sops-age \
  --namespace=flux-system \
  --from-file=keys.txt=/dev/stdin
```

### 4. Bootstrap Flux
Chạy cho từng cluster, đổi `--path` thành `./clusters/homelab` hoặc `./clusters/edge-vps`:
```bash
flux bootstrap github \
  --owner=duyaccel \
  --repository=k8s-homelab \
  --branch=main \
  --path=./clusters/homelab \
  --personal
```

### 5. Nối mesh
Tạo remote secret chéo giữa hai cluster bằng `istioctl create-remote-secret`. Kiểm tra bằng `istioctl remote-clusters`.

---

## ⚠️ Vấn Đề Đã Biết

* **Traffic homelab → East-West Gateway của edge (`172.21.10.10:31008`) bị drop trên VPS.**
  * Nguyên nhân: kube-proxy DNAT gói vào pod. Sau đó NetworkPolicy controller của k3s (kube-router) OR thêm các bit `0x10000`/`0x20000` vào packet mark. Chain `netbird-acl-forward-filter` lại so khớp chính xác mark `0x1bd20`, nên gói bị drop.
  * Chiều edge → homelab không bị ảnh hưởng.
  * Hướng xử lý: cho East-West Gateway của edge chạy `hostNetwork`, để traffic đi đường INPUT thay vì FORWARD, hoặc chờ NetBird so mark có mask.
* **Router chạy bản ImmortalWrt snapshot.** Kmod mới thường không còn khớp kernel. Nên chuyển sang bản stable.

---

## 💡 Điểm Nhấn Thiết Kế

* **Ambient Mesh multi-network:** không có sidecar. Hai cụm ở hai site khác nhau chung root CA. Traffic xuyên cụm đi qua East-West Gateway bằng HBONE `15008`, nên service gọi nhau bằng tên DNS nội bộ như trong cùng một cluster.
* **Observability không phụ thuộc vị trí:** collector ở mọi cụm dùng cùng cấu hình và cùng endpoint `*.svc.cluster.local`. Stub service `istio.io/global` cùng mesh định tuyến telemetry về backend ở homelab, mà không phải mở cổng hay cấu hình endpoint riêng cho từng cụm.
* **Edge tối giản:** k3s một node. Thành phần duy nhất lộ ra Internet là HAProxy, hỗ trợ PROXY protocol để giữ nguyên IP client.
* **Bare-metal LoadBalancer bằng Cilium L2 Announcement:** gateway nội bộ có IP cố định trong `192.168.10.240/28`, không cần MetalLB.
* **Underlay zero-trust:** NetBird thay cho VPN server tự dựng. Không có cổng quản trị nào mở ra Internet, và quyền truy cập được khai báo theo group.
* **Declarative DBaaS:** PostgreSQL khai báo bằng CloudNative-PG, tự phục hồi và backup sang Garage S3.

---
*Mọi đóng góp hoặc câu hỏi vui lòng mở một Issue.*
