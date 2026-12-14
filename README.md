# 🌌 The Ultimate GitOps Kubernetes Homelab

[![FluxCD](https://img.shields.io/badge/GitOps-FluxCD-blueviolet?style=for-the-badge&logo=flux)](https://fluxcd.io/)
[![Cilium](https://img.shields.io/badge/CNI-Cilium%20(eBPF)-blue?style=for-the-badge&logo=cilium)](https://cilium.io/)
[![Istio](https://img.shields.io/badge/Service%20Mesh-Istio%20Ambient-blue?style=for-the-badge&logo=istio)](https://istio.io/)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-Bare--Metal%20%2B%20k3s-blue?style=for-the-badge&logo=kubernetes)](https://kubernetes.io/)
[![Observability](https://img.shields.io/badge/Observability-VictoriaMetrics%20%7C%20Loki%20%7C%20Tempo-teal?style=for-the-badge&logo=grafana)](https://grafana.com/)
[![SOPS](https://img.shields.io/badge/Security-SOPS%20%2B%20Age-green?style=for-the-badge)](https://github.com/getsops/sops)

Hạ tầng Kubernetes hai cụm, vận hành hoàn toàn bằng **GitOps (FluxCD)**:

* **`homelab`**: cụm bare-metal (Talos) tại nhà, chạy dịch vụ nội bộ, lưu trữ, dữ liệu và observability.
* **`edge-vps`**: cụm k3s một node trên VPS, cửa ngõ duy nhất từ Internet.

Hai cụm hợp thành **một Istio Ambient mesh multi-network** (`duynch-mesh`). Service gọi nhau xuyên cụm qua East-West Gateway bằng HBONE/mTLS. Metrics, logs và traces của cả hai cụm được gom về homelab. Hai site nối với nhau bằng overlay WireGuard **NetBird**.

---

## 🛠️ Tech Stack

| Phân nhóm | Logo | Công nghệ | Mục đích |
| :--- | :--- | :--- | :--- |
| **GitOps** | <img src="https://cdn.simpleicons.org/flux" width="24" height="24" alt="FluxCD"/> | **FluxCD v2** | Đồng bộ trạng thái từ Git vào cả hai cluster. |
| **CNI (homelab)** | <img src="https://cdn.simpleicons.org/cilium" width="24" height="24" alt="Cilium"/> | **Cilium (eBPF)** | Thay kube-proxy, cấp IP LoadBalancer bằng L2 Announcement (`192.168.10.240/28`). |
| **Edge runtime** | <img src="https://cdn.simpleicons.org/k3s" width="24" height="24" alt="k3s"/> | **k3s + HAProxy** | Cụm một node trên VPS. HAProxy nhận 80/443 và chuyển vào Istio ingress. |
| **Service Mesh** | <img src="https://cdn.simpleicons.org/istio" width="24" height="24" alt="Istio"/> | **Istio Ambient 1.30 (multi-network)** | mTLS không sidecar (ztunnel), East-West Gateway HBONE. Chart lấy từ OCI `gcr.io/istio-release/charts`. |
| **Storage** | <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/longhorn/icon/color/longhorn-icon-color.svg" width="24" height="24" alt="Longhorn"/> <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/openebs/icon/color/openebs-icon-color.svg" width="24" height="24" alt="OpenEBS"/> | **Longhorn / OpenEBS** | Block storage phân tán có replication. |
| **Object Storage** | <img src="https://garagehq.deuxfleurs.fr/images/garage-logo.svg" width="24" height="24" alt="Garage S3"/> | **Garage S3** | S3-compatible, nhận backup PostgreSQL và dữ liệu Tempo. |
| **Database** | <img src="https://cloudnative-pg.io/logo/large_logo.svg" width="24" height="24" alt="CloudNative-PG"/> | **CloudNative-PG** | PostgreSQL HA, tự failover, backup sang Garage. |
| **Identity** | <img src="https://cdn.simpleicons.org/keycloak" width="24" height="24" alt="Keycloak"/> | **Keycloak** | SSO/OIDC nội bộ (`iam.duynch.lab`), kể cả đăng nhập `kubectl`. |
| **Secrets** | <img src="https://raw.githubusercontent.com/cncf/artwork/main/projects/sops/icon/color/sops-icon-color.svg" width="24" height="24" alt="SOPS"/> | **SOPS & AGE** | Mã hóa secret ngay trong Git. |
| **Observability** | <img src="https://cdn.simpleicons.org/victoriametrics" width="24" height="24" alt="VictoriaMetrics"/> <img src="https://cdn.simpleicons.org/grafana" width="24" height="24" alt="Grafana"/> | **VictoriaMetrics · Loki · Tempo · Grafana** | Backend tập trung tại homelab cho cả hai cluster. |
| **Telemetry collectors** | <img src="https://cdn.simpleicons.org/opentelemetry" width="24" height="24" alt="OpenTelemetry"/> | **Grafana Alloy · OpenTelemetry Collector** | Thu thập metric, log, trace tại mỗi cluster, đẩy về backend qua mesh. |
| **Overlay network** | <img src="https://github.com/netbirdio.png" width="24" height="24" alt="NetBird"/> | **NetBird** | WireGuard P2P `172.21.10.0/24` nối VPS, router nhà và thiết bị quản trị. ACL mặc định chặn hết. |

---

## 🌐 Kiến Trúc Multi-Cluster

![Multi-cluster mesh & observability](docs/images/network-topology.svg)

### 1. Mesh `duynch-mesh`

| | `edge-vps` | `homelab` |
| :--- | :--- | :--- |
| Network | `network-edge` | `network-homelab` |
| Vai trò | Cửa ngõ Internet, workload public | Dịch vụ nội bộ, dữ liệu, observability |
| East-West Gateway (HBONE) | `172.21.10.10:31008` (NodePort → 15008) | `192.168.10.254:15008` (Cilium L2 LB) |
| Gateway của network kia | `remote-network-homelab` | `remote-network-edge` |
| kube-apiserver | `172.21.10.10:6443` | `192.168.10.50:6443` |
| Remote secret | `istio-remote-secret-homelab` | `istio-remote-secret-edge-vps` |

* **Trust:** hai cụm dùng chung root CA (`*-cacerts.yaml`, mã hóa SOPS).
* **Control plane:** mỗi istiod đọc kube-apiserver của cụm kia qua remote secret (`AMBIENT_ENABLE_MULTI_NETWORK=true`).
* **Khai báo gateway:** ambient istiod không đọc `meshNetworks`. Mỗi cụm khai báo East-West Gateway của network kia bằng một Gateway class `istio-remote`:
  * `stacks/edge/networking/remote-gateways.yaml`
  * `stacks/production/networking/remote-gateways.yaml`

  Mỗi Gateway có nhãn `topology.istio.io/network`, `spec.addresses` là IP đích, listener HBONE là cổng đích, và annotation `gateway.istio.io/service-account: eastwest-gateway` để ztunnel xác thực đúng SAN.
* **Data plane:** ztunnel nguồn bọc traffic trong HBONE (HTTP/2 CONNECT + mTLS), gửi tới East-West Gateway của network đích, gateway chuyển tiếp tới ztunnel của pod đích.
* **Service xuyên cụm:** service gắn nhãn `istio.io/global: "true"` được gộp endpoint từ cả hai cụm. Cụm không chạy backend thì có một stub service cùng tên (`infrastructure/monitoring-stub-services` trên edge).

### 2. Observability tập trung

| | `edge-vps` | `homelab` |
| :--- | :--- | :--- |
| Metrics | `alloy-metrics`, kube-state-metrics, node-exporter | `alloy-metrics`, Kepler |
| Logs | `alloy-logs` | `alloy-logs` |
| Traces | `otel-collector` (OTLP, spanmetrics) | `otel-collector` |
| Backend | stub service `victoria-metrics-…-server:8428`, `loki-gateway:80`, `tempo:4317` | **VictoriaMetrics**, **Loki**, **Tempo**, **Grafana** (`monitoring.duynch.lab`) |

```
alloy / otel-collector (edge)
  → <service>.observability-stack.svc.cluster.local   (stub, istio.io/global)
  → ztunnel edge ──HBONE──► East-West GW homelab :15008 ──► ztunnel homelab
  → VictoriaMetrics / Loki / Tempo ──► Grafana
```

Collector ở hai cụm dùng chung cấu hình `infrastructure/monitoring-collector`, chỉ khác nhãn `cluster.name` (`clusters/*/infrastructure/patches/observability.yaml`).

### 3. Ingress public

```
Client :443 → firewalld (VPS) → HAProxy → 127.0.0.1:30443 (PROXY v2) → external-gateway → workload
```

Workload ở edge gọi sang homelab qua mesh khi cần.

### 4. Mạng và host

![Network zones & host connectivity](hosts/topology.svg)

| Peer NetBird | IP | Group |
| :--- | :--- | :--- |
| VPS `duynch-gateway` | `172.21.10.10` | `edge` |
| Router ImmortalWrt `192.168.10.1` | `172.21.10.200` | `homelab-router` (routing peer `192.168.10.0/24`, masquerade) |
| Laptop / Mobile | `172.21.10.102` / `172.21.10.101` | `admin` |

| Policy | Nguồn → Đích | Cổng |
| :--- | :--- | :--- |
| `edge-to-homelab` | `edge` → resource `homelab-lan` | TCP 6443, 15008, 443 · TCP/UDP 53 |
| `homelab-to-edge` | `homelab-router` → `edge` | ICMP · TCP 6443, 31008, 9100 |
| `admin-to-edge` | `admin` → `edge` | ICMP · TCP 22, 6443, 9100 |
| `admin-to-homelab` | `admin` → network `homelab` | ALL |

Cấu hình host (VPS, router, NetBird dashboard) và script dựng lại nằm trong [`hosts/`](hosts/README.md).

---

## 🔐 Mô Hình Bảo Mật

1. **Không có VPN server tự vận hành.** NetBird Cloud chỉ phân phối public key, policy và thông tin ICE. Private key không rời thiết bị.
2. **Overlay mặc định chặn hết.** ACL NetBird áp trong bảng nftables riêng trên mỗi peer, chỉ mở theo policy.
3. **Bề mặt public tối thiểu trên VPS.** firewalld chỉ mở `80`, `443`, `51820/udp`. SSH và kube-apiserver chỉ vào được qua overlay, NodePort chỉ nghe trên loopback và overlay. sshd chỉ nhận key.
4. **mTLS trong mesh.** Vào được overlay mà không có chứng chỉ mesh thì không dùng được East-West Gateway.
5. **NetworkPolicy và AuthorizationPolicy** theo namespace (`default-deny-all` + allow theo nhãn).
6. **Secret trong Git** mã hóa bằng SOPS + AGE.

---

## 📁 Tổ Chức Thư Mục

```bash
├── clusters/
│   ├── homelab/                 # infrastructure, stacks (staging / production), application
│   └── edge-vps/                # infrastructure, stacks/edge.yaml
├── infrastructure/              # Module hạ tầng (Kustomize + HelmRelease)
│   ├── cilium/  istio/  gateway-api/  cert-manager/
│   ├── longhorn/  openebs/  garage/  cloudnative-pg/  dbgate/
│   ├── monitoring-backends/     # VictoriaMetrics, Loki, Tempo, Grafana
│   ├── monitoring-collector/    # Alloy (k8s-monitoring), OpenTelemetry Collector
│   ├── monitoring-stub-services/
│   └── kepler/
├── stacks/
│   ├── base/                    # Gateway eastwest / external / internal, authen, postgresql
│   ├── edge/                    # NodePort cho HAProxy + East-West, remote gateway homelab
│   ├── staging/                 # Gateway nội bộ, HTTPRoute, Keycloak, postgresql
│   └── production/              # East-West Gateway homelab, remote gateway edge, postgresql
├── modules/infrastructure/      # Template: authen (Keycloak), monitor, logging
├── sources/                     # HelmRepository (helm/) và OCIRepository (oci/)
├── init/                        # CRD Gateway API, RBAC, ECK
├── hosts/                       # Cấu hình ngoài Flux: NetBird, VPS, router
├── application/                 # Workload
└── docs/images/
```

---

## 🚀 Bootstrap

1. **Công cụ:** `kubectl`, `flux`, `sops`, `age`, `istioctl`, `netbird`.
2. **Mạng:** làm theo [`hosts/README.md`](hosts/README.md). VPS phải có IP NetBird `172.21.10.10` trước khi cài k3s.
3. **Khóa SOPS** trên mỗi cluster:
   ```bash
   cat key.txt | kubectl create secret generic sops-age \
     --namespace=flux-system --from-file=keys.txt=/dev/stdin
   ```
4. **Flux**, với `--path` là `./clusters/homelab` hoặc `./clusters/edge-vps`:
   ```bash
   flux bootstrap github --owner=duyaccel --repository=homelab \
     --branch=main --path=./clusters/homelab --personal
   ```
5. **Nối mesh:** tạo remote secret chéo bằng `istioctl create-remote-secret`, kiểm tra bằng `istioctl remote-clusters`.

---

## 💡 Điểm Nhấn Thiết Kế

* **Ambient mesh multi-network:** không sidecar, hai site chung root CA, service gọi nhau bằng tên DNS nội bộ như trong một cluster.
* **Observability không phụ thuộc vị trí:** collector mọi cụm dùng cùng endpoint `*.svc.cluster.local`, mesh tự đưa telemetry về homelab.
* **Edge tối giản:** k3s một node, chỉ HAProxy lộ ra Internet, PROXY protocol giữ IP client.
* **Bare-metal LoadBalancer bằng Cilium L2 Announcement**, không cần MetalLB.
* **Overlay zero-trust:** không cổng quản trị nào mở ra Internet, quyền truy cập khai báo theo group.
* **Declarative DBaaS:** PostgreSQL khai báo bằng CloudNative-PG, backup sang Garage S3.
